"""Meal photo scan: vision call with a strict JSON schema, validated, never saved.

Invalid JSON or schema violations are retried once with a correction note, then fail with a typed
ai_invalid_output error. Nutrition ranges come from the food seed for matched keys, not from the model.
"""
from __future__ import annotations

import base64
import json
import logging
import uuid
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, ValidationError, model_validator
from sqlalchemy.orm import Session

from app.ai import budget
from app.ai.client import AIClient, AIError, AIRequest, with_retries
from app.ai.prompts import load_prompt
from app.ai.untrusted import wrap_untrusted
from app.config import Settings
from app.deps import safety_identifier
from app.errors import AIInvalidOutput, AIUnavailable, ValidationFailed
from app.services import nutrition
from app.services.audit import audit

log = logging.getLogger("form.ai.scan")

OIL_QUESTION = "Was this cooked with oil, ghee or butter, or served with a sauce? About how much?"
_FAT_WORDS = ("oil", "ghee", "butter", "sauce", "fat", "gravy", "dressing")


def detect_image_type(data: bytes) -> str | None:
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data[4:8] == b"ftyp" and data[8:12] in (b"heic", b"heix", b"mif1", b"msf1", b"heim", b"heis"):
        return "image/heic"
    return None


class _Candidate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    name: str = Field(min_length=1, max_length=80)
    food_key: str | None
    grams_low: float = Field(ge=0, le=3000)
    grams_high: float = Field(ge=0, le=3000)
    preparation: str = Field(max_length=200)
    confidence: float = Field(ge=0, le=1)
    assumptions: list[str] = Field(max_length=8)
    may_contain_hidden_fat: bool

    @model_validator(mode="after")
    def _order(self) -> "_Candidate":
        if self.grams_low > self.grams_high:
            raise ValueError("grams_low must be at most grams_high")
        return self


class ScanOutput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    candidates: list[_Candidate] = Field(max_length=12)
    clarifying_questions: list[str] = Field(max_length=6)
    overall_confidence: float = Field(ge=0, le=1)
    notes: str = Field(max_length=500)


def scan_schema(food_keys: list[str]) -> dict[str, Any]:
    cand = {
        "type": "object", "additionalProperties": False,
        "required": ["name", "food_key", "grams_low", "grams_high", "preparation", "confidence", "assumptions", "may_contain_hidden_fat"],
        "properties": {
            "name": {"type": "string"},
            "food_key": {"type": ["string", "null"], "enum": food_keys + [None]},
            "grams_low": {"type": "number"}, "grams_high": {"type": "number"},
            "preparation": {"type": "string"},
            "confidence": {"type": "number"},
            "assumptions": {"type": "array", "items": {"type": "string"}},
            "may_contain_hidden_fat": {"type": "boolean"},
        },
    }
    return {"type": "json_schema", "name": "meal_scan", "strict": True, "schema": {
        "type": "object", "additionalProperties": False,
        "required": ["candidates", "clarifying_questions", "overall_confidence", "notes"],
        "properties": {
            "candidates": {"type": "array", "items": cand},
            "clarifying_questions": {"type": "array", "items": {"type": "string"}},
            "overall_confidence": {"type": "number"},
            "notes": {"type": "string"},
        }}}


def parse_scan(text: str, allowed_keys: set[str]) -> ScanOutput:
    data = json.loads(text)
    out = ScanOutput.model_validate(data)
    for c in out.candidates:
        if c.food_key is not None and c.food_key not in allowed_keys:
            raise ValueError("food_key not in the allowed list")
    return out


def _range(per_100g: dict[str, float | None], key: str, lo_g: float, hi_g: float) -> dict[str, float] | None:
    v = per_100g.get(key)
    if v is None:
        return None
    return {"low": round(v * lo_g / 100, 1), "high": round(v * hi_g / 100, 1)}


def enrich(out: ScanOutput, seed_path: str) -> list[dict[str, Any]]:
    result = []
    for c in out.candidates:
        est = None
        assumptions = list(c.assumptions)
        if c.food_key:
            food = nutrition.seed_food(seed_path, c.food_key)
            if food.basis == "raw":
                assumptions.append(f"Matched food data is for raw {food.description}; the visible food may be cooked, so nutrition is not calculated.")
            else:
                est = {k: _range(food.per_100g, k, c.grams_low, c.grams_high)
                       for k in ("energy_kcal", "protein_g", "carbs_g", "fat_g", "fiber_g")}
                est.update(source=f"USDA FDC {food.fdc_id}", verified=food.verified)
        result.append({"name": c.name, "food_key": c.food_key, "grams": {"low": c.grams_low, "high": c.grams_high},
                       "preparation": c.preparation, "confidence": c.confidence, "assumptions": assumptions,
                       "may_contain_hidden_fat": c.may_contain_hidden_fat, "estimated_nutrition": est})
    return result


def scan_meal(db: Session, settings: Settings, ai: AIClient, user_id: uuid.UUID, image: bytes, note: str | None,
              request_id: str | None = None) -> dict[str, Any]:
    mime = detect_image_type(image)
    if mime is None:
        raise ValidationFailed("Send a JPEG, PNG, WebP or HEIC photo.", code="unsupported_image", status_code=415)
    if len(image) < 100:
        raise ValidationFailed("The photo is empty.", code="unsupported_image")
    prompt = load_prompt(settings.prompts_dir, "meal_scan")
    keys = nutrition.seed_keys(settings.foods_seed_path)
    model = settings.openai_vision_model
    max_out = 900
    budget.ensure_within_budget(db, settings, user_id, 2 * budget.estimate_cost(
        db, model, input_chars=6000, max_output_tokens=max_out, images=0))
    text = "Identify the foods in this photo for the person to review."
    if note:
        text += "\nNote from the person about this meal:\n" + wrap_untrusted(note[:500], source="meal_note")
    content = [{"type": "input_text", "text": text},
               {"type": "input_image", "image_url": f"data:{mime};base64,{base64.b64encode(image).decode()}", "detail": "auto"}]
    base_input = [{"role": "user", "content": content}]
    instructions = prompt.text + "\n\nAllowed food_key values: " + ", ".join(keys)
    fmt = scan_schema(keys)
    parsed: ScanOutput | None = None
    last_error = ""
    for attempt in range(2):
        inp = base_input if attempt == 0 else base_input + [{"role": "developer", "content":
              "Your previous output was not valid for the schema (" + last_error[:200] + "). Return only valid JSON that matches it."}]
        req = AIRequest(model=model, instructions=instructions, input=inp, text_format=fmt, max_output_tokens=max_out,
                        safety_identifier=safety_identifier(user_id), metadata={"feature": "meal_scan", "prompt_version": prompt.version})
        try:
            done = with_retries(lambda: ai.create(req), attempts=settings.openai_max_attempts,
                                base_delay=settings.openai_backoff_base_seconds)
        except AIError as exc:
            raise AIUnavailable("Photo scanning is unavailable right now. You can still log the meal by hand.",
                                code=exc.code if exc.code.startswith("ai_") else "ai_unavailable",
                                details={"retryable": exc.retryable}) from exc
        budget.record_usage(db, user_id=user_id, feature="meal_scan", model=model, usage=done.usage)
        try:
            parsed = parse_scan(done.output_text, set(keys))
            break
        except (ValueError, ValidationError) as exc:  # json.JSONDecodeError is a ValueError
            last_error = type(exc).__name__
            log.warning("meal scan output invalid", extra={"event": f"attempt_{attempt + 1}", "request_id": request_id})
    if parsed is None:
        raise AIInvalidOutput("The photo could not be read reliably. Try another photo or log the meal by hand.",
                              code="ai_invalid_output")
    questions = [q.strip() for q in parsed.clarifying_questions if q.strip()]
    if not any(w in q.lower() for q in questions for w in _FAT_WORDS):
        questions.append(OIL_QUESTION)
    audit(db, user_id, "meal.scanned", details={"candidates": len(parsed.candidates), "prompt_version": prompt.version},
          request_id=request_id)
    db.commit()
    return {"scan_id": uuid.uuid4().hex, "status": "needs_review", "saved": False, "provenance": "estimated",
            "candidates": enrich(parsed, settings.foods_seed_path), "clarifying_questions": questions,
            "overall_confidence": parsed.overall_confidence, "notes": parsed.notes, "model": model,
            "prompt_version": prompt.version}
