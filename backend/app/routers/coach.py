"""Coach chat (SSE streaming), conversations and memory."""
from __future__ import annotations

import uuid
from collections.abc import Iterator

from fastapi import APIRouter, Depends, Header, Query, Request
from fastapi.responses import JSONResponse, StreamingResponse
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai.coach import Coach, CoachEvent, sse
from app.ai.client import AIClient
from app.deps import Services, ai_rate_limit, current_user, get_db, require_ai, services
from app.errors import NotFound
from app.models import AgentConversation, AgentMemory, AgentMessage, User
from app.routers.common import ERRORS, rid
from app.schemas.api import (
    CoachMessageIn, CoachReplyOut, ConversationOut, MemoryIn, MemoryOut, MemoryPatch, MemorySettingsOut,
    MemorySettingsPatch, MessageOut, Page,
)
from app.services import idempotency
from app.services.audit import audit
from app.services.pagination import paginate

router = APIRouter(prefix="/v1/coach", tags=["coach"], responses=ERRORS)

SSE_DOC = """Streams `text/event-stream` by default. Send `Accept: application/json` for one JSON reply instead.

Events, in order: `conversation`, then any of `text.delta`, `block`, `tool.started`, `tool.completed`, `proposal.created`,
`action.suggested`, then exactly one of `message.completed` (with the full structured `reply`) or `error`.
`block` carries one card of the coach reply schema v1. See docs/revamp/AI_COACH.md for the shapes."""


def _replay_events(body: dict) -> Iterator[bytes]:
    events = [CoachEvent("conversation", {"conversation_id": body["conversation_id"], "user_message_id": body["user_message_id"],
                                          "assistant_message_id": body["assistant_message_id"], "model": body["model"],
                                          "prompt_version": body["prompt_version"], "replayed": True})]
    events.append(CoachEvent("text.delta", {"text": body["text"]}))
    events += [CoachEvent("block", {"block": b}) for b in body.get("reply", {}).get("blocks", [])
               if b.get("type") not in ("text", "proposal")]
    events += [CoachEvent("proposal.created", {"proposal": p}) for p in body["proposals"]]
    events += [CoachEvent("action.suggested", a) for a in body["suggested_actions"]]
    events.append(CoachEvent("message.completed", {"assistant_message_id": body["assistant_message_id"],
                                                   "conversation_id": body["conversation_id"], "text": body["text"],
                                                   "proposal_ids": [p["id"] for p in body["proposals"]],
                                                   "reply": body.get("reply", {}), "usage": body["usage"]}))
    for i, e in enumerate(events, 1):
        yield sse(e, i)


@router.post("/messages", summary="Send a message to the coach (SSE stream)", description=SSE_DOC,
             response_model=CoachReplyOut, dependencies=[Depends(ai_rate_limit)],
             responses={200: {"content": {"text/event-stream": {"schema": {"type": "string"}}}}})
def post_message(body: CoachMessageIn, request: Request, accept: str | None = Header(default=None),
                 idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
                 user: User = Depends(current_user), svc: Services = Depends(services), ai: AIClient = Depends(require_ai),
                 db: Session = Depends(get_db)):
    want_json = bool(accept) and "application/json" in accept and "text/event-stream" not in accept
    key = idempotency.check_key(idempotency_key)
    fp = idempotency.fingerprint(body.model_dump(mode="json"))
    prior = idempotency.lookup(db, user.id, key, "POST", request.url.path, fp, svc.settings.idempotency_ttl_hours)
    if prior is not None:
        if want_json:
            return JSONResponse(prior.response_body, status_code=prior.status_code, headers={"Idempotent-Replayed": "true"})
        return StreamingResponse(_replay_events(prior.response_body), media_type="text/event-stream",
                                 headers={"Idempotent-Replayed": "true", "Cache-Control": "no-cache"})

    coach = Coach(svc, ai, user.id, body, rid(request))
    prepared = coach.prepare(db)  # consent, budget and ownership errors surface as normal HTTP errors

    def finish() -> dict:
        r = coach.result
        out = {"conversation_id": str(prepared.conversation_id), "user_message_id": str(prepared.user_message_id),
               "assistant_message_id": str(prepared.assistant_message_id), "text": r.text, "proposals": r.proposals,
               "suggested_actions": r.suggested_actions, "usage": r.usage, "prompt_version": prepared.prompt_version,
               "model": prepared.model, "reply": coach.reply()}
        if r.error is None:
            store_db = svc.db.session()
            try:
                idempotency.store(store_db, user.id, key, "POST", request.url.path, fp, 200, out)
            finally:
                store_db.close()
        return out

    if want_json:
        for _ in coach.run():
            pass
        out = finish()
        if coach.result.error:
            status = 429 if coach.result.error["code"] == "ai_budget_exceeded" else 503
            return JSONResponse({"error": {**coach.result.error, "request_id": rid(request), "details": None}}, status_code=status)
        return JSONResponse(out)

    db.close()  # the stream uses its own session; do not hold a pooled connection for the whole stream

    def stream() -> Iterator[bytes]:
        seq = 0
        for event in coach.run():
            seq += 1
            yield sse(event, seq)
        finish()

    return StreamingResponse(stream(), media_type="text/event-stream",
                             headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


@router.get("/conversations", response_model=Page[ConversationOut])
def conversations(limit: int = Query(20, ge=1, le=100), cursor: str | None = None,
                  user: User = Depends(current_user), db: Session = Depends(get_db)) -> Page[ConversationOut]:
    rows, nxt = paginate(db, select(AgentConversation).where(AgentConversation.user_id == user.id), AgentConversation,
                         limit=limit, cursor=cursor)
    return Page(items=[ConversationOut.model_validate(r) for r in rows], next_cursor=nxt)


@router.get("/conversations/{conversation_id}/messages", response_model=Page[MessageOut], summary="Messages, oldest first")
def messages(conversation_id: uuid.UUID, limit: int = Query(50, ge=1, le=200), cursor: str | None = None,
             user: User = Depends(current_user), db: Session = Depends(get_db)) -> Page[MessageOut]:
    conv = db.execute(select(AgentConversation).where(AgentConversation.id == conversation_id,
                                                      AgentConversation.user_id == user.id)).scalar_one_or_none()
    if conv is None:
        raise NotFound("Conversation not found.", code="conversation_not_found")
    rows, nxt = paginate(db, select(AgentMessage).where(AgentMessage.conversation_id == conv.id, AgentMessage.user_id == user.id),
                         AgentMessage, limit=limit, cursor=cursor, ascending=True)
    return Page(items=[MessageOut.model_validate(r) for r in rows], next_cursor=nxt)


@router.delete("/conversations/{conversation_id}", status_code=204)
def delete_conversation(conversation_id: uuid.UUID, request: Request, user: User = Depends(current_user),
                        db: Session = Depends(get_db)) -> None:
    conv = db.execute(select(AgentConversation).where(AgentConversation.id == conversation_id,
                                                      AgentConversation.user_id == user.id)).scalar_one_or_none()
    if conv is None:
        raise NotFound("Conversation not found.", code="conversation_not_found")
    db.delete(conv)
    audit(db, user.id, "conversation.deleted", target_type="conversation", target_id=conversation_id, request_id=rid(request))
    db.commit()


# Memory

def _memory(db: Session, user: User, memory_id: uuid.UUID) -> AgentMemory:
    m = db.execute(select(AgentMemory).where(AgentMemory.id == memory_id, AgentMemory.user_id == user.id)).scalar_one_or_none()
    if m is None:
        raise NotFound("Memory not found.", code="memory_not_found")
    return m


@router.get("/memory", response_model=Page[MemoryOut], summary="Everything the coach remembers, newest first")
def list_memory(limit: int = Query(50, ge=1, le=200), cursor: str | None = None, user: User = Depends(current_user),
                db: Session = Depends(get_db)) -> Page[MemoryOut]:
    rows, nxt = paginate(db, select(AgentMemory).where(AgentMemory.user_id == user.id), AgentMemory, limit=limit, cursor=cursor)
    return Page(items=[MemoryOut.model_validate(r) for r in rows], next_cursor=nxt)


@router.patch("/memory", response_model=MemorySettingsOut, summary="Turn coach memory on or off")
def memory_settings(body: MemorySettingsPatch, request: Request, user: User = Depends(current_user),
                    db: Session = Depends(get_db)) -> MemorySettingsOut:
    user.memory_enabled = body.enabled
    audit(db, user.id, "memory.settings", details={"enabled": body.enabled}, request_id=rid(request))
    db.commit()
    return MemorySettingsOut(enabled=user.memory_enabled)


@router.post("/memory", response_model=MemoryOut, status_code=201, summary="Add a fact the person states (confirmed)")
def add_memory(body: MemoryIn, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> AgentMemory:
    m = AgentMemory(user_id=user.id, category=body.category, value=body.value, source="user_stated", confidence=1.0,
                    confirmed=True, expires_at=body.expires_at)
    db.add(m)
    audit(db, user.id, "memory.created", target_type="memory", request_id=rid(request))
    db.commit()
    return m


@router.patch("/memory/{memory_id}", response_model=MemoryOut, summary="Edit, confirm or set expiry on one memory")
def patch_memory(memory_id: uuid.UUID, body: MemoryPatch, request: Request, user: User = Depends(current_user),
                 db: Session = Depends(get_db)) -> AgentMemory:
    m = _memory(db, user, memory_id)
    changes = body.model_dump(exclude_unset=True)
    for k, v in changes.items():
        if k in ("value", "category") and v is None:
            continue
        setattr(m, k, v)
    if "value" in changes and changes["value"] is not None:
        m.source, m.confirmed, m.confidence = "user_stated", True, 1.0  # edited by the person, so it is a fact now
    if changes.get("confirmed") is True:
        m.confidence = 1.0
    audit(db, user.id, "memory.updated", target_type="memory", target_id=m.id, details={"fields": sorted(changes)},
          request_id=rid(request))
    db.commit()
    return m


@router.delete("/memory/{memory_id}", status_code=204)
def delete_memory(memory_id: uuid.UUID, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> None:
    m = _memory(db, user, memory_id)
    db.delete(m)
    audit(db, user.id, "memory.deleted", target_type="memory", target_id=memory_id, request_id=rid(request))
    db.commit()
