"""Structured coach replies (schema version 1), shared with the iOS app.

The model streams its text, then calls the display-only function `show_blocks` once. Its arguments are
validated here and stream to the app as `block` events; the app draws them as native cards. The tool's
JSON schema lives in prompts/coach_reply.schema.json (also bundled in FormCore, a test keeps them equal);
these Pydantic models are the server-side validation. `proposal` blocks are added by the server for
proposals it created, never by the model.
"""
from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path
from typing import Annotated, Any, Literal, Union

from pydantic import BaseModel, ConfigDict, Field, TypeAdapter, ValidationError

TOOL_NAME = "show_blocks"
SCHEMA_VERSION = 1

Provenance = Literal["measured", "estimated", "planned", "projected", "missing"]
Pastel = Literal["lemon", "pistachio", "mint", "blush", "lilac", "sky", "peach"]
Tracker = Literal["steps", "water", "food", "exercise", "sleep"]
Num = Annotated[float, Field(ge=-1e7, le=1e7, allow_inf_nan=False)]
Short = Annotated[str, Field(min_length=1, max_length=120)]


class _Block(BaseModel):
    model_config = ConfigDict(extra="forbid")


class TextBlock(_Block):
    type: Literal["text"]
    markdown: str = Field(min_length=1, max_length=8000)


class MetricBlock(_Block):
    type: Literal["metric"]
    title: Short
    value: Num | None
    unit: str | None = Field(max_length=24)
    goal: Num | None
    caption: str | None = Field(max_length=200)
    provenance: Provenance
    pastel: Pastel


class ChartPoint(_Block):
    label: str = Field(min_length=1, max_length=24)
    value: Num | None


class ChartBlock(_Block):
    type: Literal["chart"]
    title: Short
    kind: Literal["bar", "line"]
    unit: str = Field(max_length=24)
    points: list[ChartPoint] = Field(min_length=1, max_length=31)
    goal: Num | None
    caption: str | None = Field(max_length=200)
    provenance: Provenance


class MealItem(_Block):
    name: Short
    food_key: str | None = Field(max_length=32)
    grams_low: float = Field(ge=0, le=3000)
    grams_high: float = Field(ge=0, le=3000)
    kcal_low: float | None = Field(ge=0, le=10000)
    kcal_high: float | None = Field(ge=0, le=10000)


class MealBlock(_Block):
    type: Literal["meal"]
    title: Short
    items: list[MealItem] = Field(max_length=12)
    kcal_low: float = Field(ge=0, le=10000)
    kcal_high: float = Field(ge=0, le=10000)
    protein_g: float | None = Field(ge=0, le=1000)
    carbs_g: float | None = Field(ge=0, le=2000)
    fat_g: float | None = Field(ge=0, le=1000)
    confidence: float = Field(ge=0, le=1)
    questions: list[Annotated[str, Field(max_length=200)]] = Field(max_length=3)


class PlanStep(_Block):
    title: Short
    detail: str | None = Field(max_length=300)


class PlanBlock(_Block):
    type: Literal["plan"]
    title: Short
    steps: list[PlanStep] = Field(min_length=1, max_length=8)


class ChoiceOption(_Block):
    label: str = Field(min_length=1, max_length=40)
    reply: str = Field(min_length=1, max_length=300)


class ChoicesBlock(_Block):
    type: Literal["choices"]
    prompt: str | None = Field(max_length=200)
    options: list[ChoiceOption] = Field(min_length=1, max_length=4)


class ActionBlock(_Block):
    type: Literal["action"]
    kind: Literal["log_water", "log_meal", "start_walk", "open_tracker", "set_goal"]
    title: str = Field(min_length=1, max_length=60)
    tracker: Tracker | None
    amount: float | None = Field(ge=0, le=100000)


class WarningBlock(_Block):
    type: Literal["warning"]
    text: str = Field(min_length=1, max_length=400)
    urgent: bool


class FollowUpsBlock(_Block):
    type: Literal["follow_ups"]
    items: list[Annotated[str, Field(min_length=1, max_length=120)]] = Field(min_length=1, max_length=3)


class ProposalBlock(_Block):
    type: Literal["proposal"]
    proposal_id: str = Field(min_length=1, max_length=64)


ModelBlock = Annotated[Union[TextBlock, MetricBlock, ChartBlock, MealBlock, PlanBlock, ChoicesBlock, ActionBlock,
                             WarningBlock, FollowUpsBlock], Field(discriminator="type")]
Block = Annotated[Union[TextBlock, MetricBlock, ChartBlock, MealBlock, PlanBlock, ChoicesBlock, ActionBlock,
                        WarningBlock, FollowUpsBlock, ProposalBlock], Field(discriminator="type")]
MODEL_BLOCK_TYPES = ("text", "metric", "chart", "meal", "plan", "choices", "action", "warning", "follow_ups")


class CoachReply(BaseModel):
    """The whole reply as stored and returned: the streamed text first, then the cards."""
    version: Literal[1] = SCHEMA_VERSION
    blocks: list[Block] = Field(default_factory=list, max_length=24)


_model_block = TypeAdapter(ModelBlock)


@lru_cache(maxsize=4)
def load_schema(prompts_dir: str) -> dict[str, Any]:
    return json.loads((Path(prompts_dir) / "coach_reply.schema.json").read_text(encoding="utf-8"))


def openai_tool(prompts_dir: str) -> dict[str, Any]:
    s = load_schema(prompts_dir)
    return {"type": "function", "name": s["name"], "description": s["description"], "parameters": s["parameters"], "strict": True}


def parse_blocks(arguments_json: str) -> tuple[list[dict[str, Any]], int]:
    """Valid model blocks from show_blocks arguments, plus how many were dropped. Never raises."""
    try:
        raw = json.loads(arguments_json or "{}")
    except json.JSONDecodeError:
        return [], 1
    items = raw.get("blocks") if isinstance(raw, dict) else None
    if not isinstance(items, list):
        return [], 1
    out, dropped = [], 0
    for item in items[:8]:
        try:
            block = _model_block.validate_python(item)
        except ValidationError:
            dropped += 1
            continue
        if isinstance(block, MealBlock) and block.kcal_low > block.kcal_high:
            block.kcal_low, block.kcal_high = block.kcal_high, block.kcal_low
        out.append(block.model_dump(mode="json"))
    return out, dropped + max(0, len(items) - 8)


def transcript(items: list[dict[str, Any]]) -> str:
    """A short plain echo of stored cards for the next turn's history (matches FormCore CoachBlock.transcript)."""
    lines = []
    for b in items:
        t = b.get("type")
        if t == "metric":
            lines.append(f"[card] {b.get('title')}: {b.get('value') if b.get('value') is not None else '-'} {b.get('unit') or ''}".strip())
        elif t == "chart":
            lines.append(f"[chart] {b.get('title')}, {len(b.get('points') or [])} days")
        elif t == "meal":
            lines.append(f"[meal] {b.get('title')}, {b.get('kcal_low')}-{b.get('kcal_high')} kcal, not logged yet")
        elif t == "plan":
            lines.append(f"[plan] {b.get('title')}: " + "; ".join(s.get("title", "") for s in b.get("steps") or []))
        elif t == "choices":
            lines.append(f"[question] {b.get('prompt') or ''} options: " + " | ".join(o.get("label", "") for o in b.get("options") or []))
        elif t == "action":
            lines.append(f"[button] {b.get('title')}")
        elif t == "proposal":
            lines.append("[proposal card]")
        elif t == "warning":
            lines.append(f"[warning] {b.get('text')}")
    return "\n".join(lines)
