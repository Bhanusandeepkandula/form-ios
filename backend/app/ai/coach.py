"""Coach orchestrator: one model with function tools, streamed to the app as server-sent events.

Flow per message
1. prepare(): consent and budget checks, then persist the user message and an assistant placeholder.
   Failures here become normal HTTP errors before any stream starts.
2. run(): up to COACH_MAX_TOOL_ROUNDS model calls. Text deltas stream out as they arrive. Tool calls run
   server side for this user only, their outputs go back to the model, proposals stream to the app.
   The last round sets tool_choice=none so the model must answer in text.
   `show_blocks` is display-only: its validated blocks stream as `block` events, and a round whose only
   calls are show_blocks ends the turn (nothing to feed back).
3. Usage and cost are recorded after every model call. AI failures end the stream with an error event;
   nothing else in the app depends on the coach.
"""
from __future__ import annotations

import json
import logging
import random
import time
import uuid
from collections.abc import Iterator
from dataclasses import dataclass, field
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai import blocks as reply_blocks
from app.ai import budget
from app.ai.client import AIClient, AIError, AIRequest, ResponseDone, TextDelta
from app.ai.prompts import load_prompt
from app.ai.tools import ToolContext, execute_tool, openai_tools, today_for
from app.ai.untrusted import wrap_json, wrap_untrusted
from app.db import utcnow
from app.deps import Services, safety_identifier
from app.errors import ApiError, NotFound
from app.models import AgentConversation, AgentMemory, AgentMessage, User, UserProfile
from app.schemas.api import CoachMessageIn, ProposalOut
from app.services import consent as consent_svc
from app.services import nutrition

log = logging.getLogger("form.ai.coach")


@dataclass
class CoachEvent:
    name: str
    data: dict[str, Any]


def sse(event: CoachEvent, seq: int) -> bytes:
    return f"event: {event.name}\nid: {seq}\ndata: {json.dumps(event.data, default=str, ensure_ascii=False)}\n\n".encode()


@dataclass
class Prepared:
    conversation_id: uuid.UUID
    user_message_id: uuid.UUID
    assistant_message_id: uuid.UUID
    model: str
    prompt_version: str
    consents: dict[str, bool]


@dataclass
class CoachResult:
    text: str = ""
    proposals: list[dict[str, Any]] = field(default_factory=list)
    blocks: list[dict[str, Any]] = field(default_factory=list)
    suggested_actions: list[dict[str, Any]] = field(default_factory=list)
    usage: dict[str, Any] = field(default_factory=lambda: {"input_tokens": 0, "output_tokens": 0, "cost_usd": 0.0, "model_calls": 0})
    error: dict[str, Any] | None = None


class Coach:
    def __init__(self, svc: Services, ai: AIClient, user_id: uuid.UUID, body: CoachMessageIn, request_id: str | None):
        self.svc = svc
        self.ai = ai
        self.settings = svc.settings
        self.user_id = user_id
        self.body = body
        self.request_id = request_id
        self.prompt = load_prompt(self.settings.prompts_dir, "coach_system")
        self.prepared: Prepared | None = None
        self.result = CoachResult()

    def reply(self) -> dict[str, Any]:
        """The whole reply in the shared schema: the streamed text first, then the cards."""
        text = [{"type": "text", "markdown": self.result.text}] if self.result.text.strip() else []
        return reply_blocks.CoachReply.model_validate({"blocks": text + self.result.blocks}).model_dump(mode="json")

    # 1. Synchronous checks before streaming

    def prepare(self, db: Session) -> Prepared:
        consent_svc.require_consent(db, self.user_id, "ai_processing")
        consents = consent_svc.consents(db, self.user_id)
        st = budget.status(db, self.settings, self.user_id)
        if self.body.deep:
            model = self.settings.openai_reasoning_model
        elif self.body.lite:
            model = self.settings.openai_cheap_model
        else:
            model = self.settings.openai_coach_model
        if st.fraction_used >= self.settings.ai_cheap_model_threshold:
            model = self.settings.openai_cheap_model  # degrade gracefully near the cap
        est = budget.estimate_cost(db, model, input_chars=len(self.body.text) + 12000,
                                   max_output_tokens=self.settings.coach_max_output_tokens)
        budget.ensure_within_budget(db, self.settings, self.user_id, est)

        if self.body.conversation_id:
            conv = db.execute(select(AgentConversation).where(AgentConversation.id == self.body.conversation_id,
                                                              AgentConversation.user_id == self.user_id)).scalar_one_or_none()
            if conv is None:
                raise NotFound("Conversation not found.", code="conversation_not_found")
        else:
            conv = AgentConversation(user_id=self.user_id, title=self.body.text.strip()[:60])
            db.add(conv)
            db.flush()
        um = AgentMessage(conversation_id=conv.id, user_id=self.user_id, role="user", content=self.body.text)
        db.add(um)
        db.flush()
        am = AgentMessage(conversation_id=conv.id, user_id=self.user_id, role="assistant", content="", status="streaming",
                          model=model, prompt_version=self.prompt.version, created_at=utcnow())
        db.add(am)
        conv.updated_at = utcnow()
        db.commit()
        self.prepared = Prepared(conv.id, um.id, am.id, model, self.prompt.version, consents)
        return self.prepared

    # 2. Model input

    def _input(self, db: Session, user: User, profile: UserProfile | None) -> list[dict[str, Any]]:
        p = self.prepared
        assert p is not None
        today = today_for(profile.timezone if profile else None)
        context: dict[str, Any] = {
            "today": today.isoformat(),
            "health_sharing": p.consents.get("ai_health_sharing", False),
            "memory_enabled": user.memory_enabled,
            "seed_food_keys": nutrition.seed_keys(self.settings.foods_seed_path),
        }
        dev = [f"Server context: {json.dumps(context)}"]
        if user.memory_enabled:
            mems = db.execute(select(AgentMemory).where(AgentMemory.user_id == user.id).order_by(AgentMemory.updated_at.desc())
                              .limit(40)).scalars()
            now = utcnow()
            rows = [{"category": m.category, "value": m.value, "kind": "confirmed fact" if m.confirmed else "unconfirmed inference"}
                    for m in mems if m.expires_at is None or m.expires_at > now]
            if rows:
                dev.append("Saved memory about the person:\n" + wrap_json(rows, source="stored_memory"))
        items: list[dict[str, Any]] = [{"role": "developer", "content": "\n\n".join(dev)}]
        history = list(db.execute(select(AgentMessage).where(AgentMessage.conversation_id == p.conversation_id,
                                                             AgentMessage.id.not_in([p.user_message_id, p.assistant_message_id]),
                                                             AgentMessage.status == "complete")
                                  .order_by(AgentMessage.created_at.desc()).limit(self.settings.coach_history_messages)).scalars())
        for m in reversed(history):
            if m.role == "user":
                items.append({"role": "user", "content": wrap_untrusted(m.content, source="user_message")})
            elif m.content or m.blocks:
                echo = reply_blocks.transcript(m.blocks or [])
                items.append({"role": "assistant", "content": "\n\n".join(x for x in (m.content, echo) if x)})
        items.append({"role": "user", "content": wrap_untrusted(self.body.text, source="user_message")})
        return items

    def _stream_once(self, req: AIRequest) -> Iterator[TextDelta | ResponseDone]:
        """Retry with backoff only while nothing has been streamed yet."""
        attempts = max(1, self.settings.openai_max_attempts)
        for attempt in range(attempts):
            emitted = False
            try:
                for ev in self.ai.stream(req):
                    emitted = True
                    yield ev
                return
            except AIError as exc:
                if emitted or not exc.retryable or attempt == attempts - 1:
                    raise
                time.sleep(random.uniform(0, self.settings.openai_backoff_base_seconds * (2 ** attempt)))

    # 3. Streaming loop

    def run(self) -> Iterator[CoachEvent]:
        p = self.prepared
        assert p is not None
        db = self.svc.db.session()
        status = "error"
        text_parts: list[str] = []
        try:
            user = db.get(User, self.user_id)
            assert user is not None
            profile = db.execute(select(UserProfile).where(UserProfile.user_id == user.id)).scalar_one_or_none()
            yield CoachEvent("conversation", {"conversation_id": str(p.conversation_id), "user_message_id": str(p.user_message_id),
                                              "assistant_message_id": str(p.assistant_message_id), "model": p.model,
                                              "prompt_version": p.prompt_version})
            inputs = self._input(db, user, profile)
            ctx = ToolContext(db=db, settings=self.settings, user=user, consents=p.consents, fdc=self.svc.fdc,
                              today=today_for(profile.timezone if profile else None), conversation_id=p.conversation_id,
                              message_id=p.assistant_message_id)
            tools = openai_tools() + [reply_blocks.openai_tool(self.settings.prompts_dir)]
            rounds = max(1, self.settings.coach_max_tool_rounds)
            for rnd in range(rounds):
                last = rnd == rounds - 1
                req = AIRequest(model=p.model, instructions=self.prompt.text, input=inputs, tools=tools,
                                max_output_tokens=self.settings.coach_max_output_tokens,
                                safety_identifier=safety_identifier(self.user_id),
                                metadata={"feature": "coach", "prompt_version": p.prompt_version})
                if last:
                    req.tool_choice = "none"
                budget.ensure_within_budget(db, self.settings, self.user_id,
                                            budget.estimate_cost(db, p.model, input_chars=len(json.dumps(inputs)),
                                                                 max_output_tokens=req.max_output_tokens))
                done: ResponseDone | None = None
                for ev in self._stream_once(req):
                    if isinstance(ev, TextDelta):
                        text_parts.append(ev.text)
                        yield CoachEvent("text.delta", {"text": ev.text})
                    else:
                        done = ev
                if done is None:
                    raise AIError("The AI stream ended without a result.", retryable=False, code="ai_stream_ended")
                cost = budget.record_usage(db, user_id=self.user_id, feature="coach", model=p.model, usage=done.usage)
                u = self.result.usage
                u["input_tokens"] += done.usage.input_tokens
                u["output_tokens"] += done.usage.output_tokens
                u["cost_usd"] = round(u["cost_usd"] + cost, 6)
                u["model_calls"] += 1
                calls = done.function_calls
                shown = [c for c in calls if c["name"] == reply_blocks.TOOL_NAME]
                for call in shown:
                    parsed, dropped = reply_blocks.parse_blocks(call.get("arguments", "{}"))
                    if dropped:
                        log.info("coach blocks dropped", extra={"event": "blocks_dropped", "request_id": self.request_id})
                    for block in parsed[: max(0, 16 - len(self.result.blocks))]:
                        self.result.blocks.append(block)
                        yield CoachEvent("block", {"block": block})
                if not calls or last or len(shown) == len(calls):
                    break
                inputs = inputs + done.output_items
                for call in shown:
                    inputs.append({"type": "function_call_output", "call_id": call["call_id"],
                                   "output": json.dumps({"shown": True, "note": "The person sees these cards."})})
                for call in (c for c in calls if c["name"] != reply_blocks.TOOL_NAME):
                    yield CoachEvent("tool.started", {"call_id": call["call_id"], "name": call["name"]})
                    before_p, before_a = len(ctx.proposals), len(ctx.suggested_actions)
                    output, ok, code = execute_tool(ctx, call["name"], call["call_id"], call.get("arguments", "{}"))
                    inputs.append({"type": "function_call_output", "call_id": call["call_id"], "output": output})
                    yield CoachEvent("tool.completed", {"call_id": call["call_id"], "name": call["name"], "ok": ok, "error_code": code})
                    for prop in ctx.proposals[before_p:]:
                        db.refresh(prop)
                        data = ProposalOut.model_validate(prop).model_dump(mode="json")
                        self.result.proposals.append(data)
                        self.result.blocks.append({"type": "proposal", "proposal_id": data["id"]})
                        yield CoachEvent("proposal.created", {"proposal": data})
                    for action in ctx.suggested_actions[before_a:]:
                        self.result.suggested_actions.append(action)
                        yield CoachEvent("action.suggested", action)
            self.result.text = "".join(text_parts)
            if not self.result.text.strip() and not self.result.blocks:
                fallback = "I could not finish that answer. Try asking again in a simpler way."
                self.result.text = fallback
                yield CoachEvent("text.delta", {"text": fallback})
            status = "complete"
            yield CoachEvent("message.completed", {"assistant_message_id": str(p.assistant_message_id),
                                                   "conversation_id": str(p.conversation_id), "text": self.result.text,
                                                   "proposal_ids": [x["id"] for x in self.result.proposals],
                                                   "reply": self.reply(), "usage": self.result.usage})
        except GeneratorExit:
            status = "cancelled"
            raise
        except AIError as exc:
            self.result.error = {"code": exc.code if exc.code.startswith("ai_") else "ai_unavailable",
                                 "message": "The coach is unavailable right now. Logging and your plan still work.",
                                 "retryable": exc.retryable}
            log.warning("coach ai failure", extra={"code": exc.code, "request_id": self.request_id})
            yield CoachEvent("error", self.result.error)
        except ApiError as exc:
            self.result.error = {"code": exc.code, "message": exc.message, "retryable": exc.status_code in (429, 503)}
            yield CoachEvent("error", self.result.error)
        except Exception:  # noqa: BLE001
            log.exception("coach failure", extra={"request_id": self.request_id})
            self.result.error = {"code": "internal_error", "message": "Something went wrong. Try again.", "retryable": True}
            yield CoachEvent("error", self.result.error)
        finally:
            try:
                db.rollback()
                msg = db.get(AgentMessage, p.assistant_message_id)
                if msg is not None:
                    msg.content = self.result.text or "".join(text_parts)
                    msg.status = status
                    msg.blocks = self.result.blocks
                    msg.input_tokens = self.result.usage["input_tokens"]
                    msg.output_tokens = self.result.usage["output_tokens"]
                    msg.cost_usd = self.result.usage["cost_usd"]
                    db.commit()
            finally:
                db.close()
