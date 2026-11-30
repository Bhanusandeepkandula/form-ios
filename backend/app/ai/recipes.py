"""Create with AI: complete recipes from a short request, and an optional photo for each.

Recipes come from one Responses API call with the strict recipe_batch JSON schema
(prompts/recipe_batch.schema.json) and prompts/recipe_create.md. Each recipe is validated on its own
(RecipeDraft in app/ai/blocks.py); invalid ones are dropped. Invalid JSON, or nothing usable, is retried
once with a correction note, then fails with ai_invalid_output. Nothing is saved here: the phone shows a
preview and keeps the recipes the person adds. Nutrition is per serving and always an estimate.

The photo route returns one illustrative image for a recipe the phone holds (no server recipe needed).
It is synchronous and never stored server side; the phone saves it next to the recipe.
"""
from __future__ import annotations

import base64
import json
import logging
import uuid
from functools import lru_cache
from pathlib import Path
from typing import Any

from pydantic import ValidationError
from sqlalchemy.orm import Session

from app.ai import budget
from app.ai.blocks import RecipeDraft
from app.ai.client import AIClient, AIError, AIRequest, Usage, with_retries
from app.ai.prompts import load_prompt
from app.ai.untrusted import wrap_untrusted
from app.config import Settings
from app.deps import safety_identifier
from app.errors import AIInvalidOutput, AIUnavailable
from app.services.audit import audit

log = logging.getLogger("form.ai.recipes")

MAX_COUNT = 5
DIET_TITLES = {"nonVegetarian": "non-vegetarian", "eggetarian": "eggs, no meat", "vegetarian": "vegetarian", "vegan": "vegan",
               "pescatarian": "pescatarian", "jain": "jain"}
ALLERGEN_TITLES = {"milk": "milk", "egg": "egg", "fish": "fish", "shellfish": "shellfish", "treeNut": "tree nuts",
                   "peanut": "peanut", "wheat": "wheat or gluten", "soy": "soy", "sesame": "sesame", "mustard": "mustard",
                   "celery": "celery", "lupin": "lupin", "mollusc": "molluscs", "sulphite": "sulphites", "lactose": "lactose"}


@lru_cache(maxsize=4)
def load_batch_schema(prompts_dir: str) -> dict[str, Any]:
    return json.loads((Path(prompts_dir) / "recipe_batch.schema.json").read_text(encoding="utf-8"))


def text_format(prompts_dir: str) -> dict[str, Any]:
    s = load_batch_schema(prompts_dir)
    return {"type": "json_schema", "name": s["name"], "strict": True, "schema": s["schema"]}


def user_message(request: str, count: int, diet: str, allergies: list[str], preferences: list[str] | None = None,
                 avoid: list[str] | None = None, dislikes: list[str] | None = None) -> str:
    """Matches FormCore RecipeDrafting.userMessage, so both routes ask the same way.

    `preferences` are the phone's constraint lines (fixed vocabulary from the person's recipe settings);
    angle brackets are removed so they cannot open or close a data block. The person's own words
    (`avoid`, `dislikes`) are wrapped as untrusted data."""
    n = max(1, min(count, MAX_COUNT))
    order = list(ALLERGEN_TITLES)
    names = [ALLERGEN_TITLES[a] for a in sorted(set(allergies), key=order.index)]
    lines = [f"Write {n} {'recipe' if n == 1 else 'recipes'}.",
             f"Diet: {DIET_TITLES.get(diet, 'non-vegetarian')}",
             f"Allergies: {', '.join(names) if names else 'none given'}"]
    lines += [p.replace("<", "").replace(">", "").strip() for p in (preferences or []) if p.strip()]
    if avoid:
        lines += ["Also never use these, in the person's words:", wrap_untrusted(", ".join(_tag(a) for a in avoid), source="recipe_avoid")]
    if dislikes:
        lines += ["Ingredients they dislike, leave out when you can:",
                  wrap_untrusted(", ".join(_tag(d) for d in dislikes), source="recipe_dislikes")]
    lines += ["Request:", wrap_untrusted(request.strip()[:300], source="recipe_request")]
    return "\n".join(lines)


def _tag(text: str) -> str:
    return text.strip()[:40].replace("<", "(").replace(">", ")")


def parse_batch(text: str, count: int) -> tuple[list[dict[str, Any]], str | None, int]:
    """Valid recipes (capped at count), the model's note, and how many were dropped. Raises on bad JSON."""
    raw = json.loads(text)
    if not isinstance(raw, dict) or not isinstance(raw.get("recipes"), list):
        raise ValueError("recipes missing")
    out, dropped = [], 0
    for item in raw["recipes"]:
        try:
            out.append(RecipeDraft.model_validate(item).model_dump(mode="json"))
        except ValidationError:
            dropped += 1
    note = raw.get("note")
    note = note.strip()[:300] or None if isinstance(note, str) else None
    return out[:count], note, dropped


def generate_recipes(db: Session, settings: Settings, ai: AIClient, user_id: uuid.UUID, *, request: str, count: int,
                     diet: str, allergies: list[str], lite: bool, request_id: str | None = None,
                     preferences: list[str] | None = None, avoid: list[str] | None = None,
                     dislikes: list[str] | None = None) -> dict[str, Any]:
    prompt = load_prompt(settings.prompts_dir, "recipe_create")
    count = max(1, min(count, MAX_COUNT))
    model = settings.openai_cheap_model if lite else settings.openai_coach_model
    if budget.status(db, settings, user_id).fraction_used >= settings.ai_cheap_model_threshold:
        model = settings.openai_cheap_model  # degrade gracefully near the cap
    max_out = min(900 * count + 400, 5000)
    budget.ensure_within_budget(db, settings, user_id, 2 * budget.estimate_cost(
        db, model, input_chars=len(prompt.text) + 6000, max_output_tokens=max_out))
    base_input = [{"role": "user", "content": user_message(request, count, diet, allergies, preferences, avoid, dislikes)}]
    fmt = text_format(settings.prompts_dir)
    result: tuple[list[dict[str, Any]], str | None, int] | None = None
    last_error = ""
    for attempt in range(2):
        inp = base_input if attempt == 0 else base_input + [{"role": "developer", "content":
              "Your previous output was not usable (" + last_error[:200] + "). Return only valid JSON that matches the schema, "
              "with complete recipes whose kcal agree with their macros."}]
        req = AIRequest(model=model, instructions=prompt.text, input=inp, text_format=fmt, max_output_tokens=max_out,
                        safety_identifier=safety_identifier(user_id),
                        metadata={"feature": "recipe_create", "prompt_version": prompt.version})
        try:
            done = with_retries(lambda: ai.create(req), attempts=settings.openai_max_attempts,
                                base_delay=settings.openai_backoff_base_seconds)
        except AIError as exc:
            raise AIUnavailable("Recipe ideas are unavailable right now. Try again soon.",
                                code=exc.code if exc.code.startswith("ai_") else "ai_unavailable",
                                details={"retryable": exc.retryable}) from exc
        budget.record_usage(db, user_id=user_id, feature="recipe_create", model=model, usage=done.usage)
        try:
            recipes, note, dropped = parse_batch(done.output_text, count)
        except (ValueError, TypeError) as exc:  # json.JSONDecodeError is a ValueError
            last_error = type(exc).__name__
            log.warning("recipe output invalid", extra={"event": f"attempt_{attempt + 1}", "request_id": request_id})
            continue
        if recipes or note:  # an empty batch with a note is the model declining kindly
            result = (recipes, note, dropped)
            break
        last_error = "no valid recipes"
    if result is None:
        raise AIInvalidOutput("The recipes didn't come out right. Try again or reword your request.", code="ai_invalid_output")
    recipes, note, dropped = result
    audit(db, user_id, "recipes.generated", details={"count": len(recipes), "dropped": dropped,
                                                     "prompt_version": prompt.version}, request_id=request_id)
    db.commit()
    return {"recipes": recipes, "note": note, "dropped": dropped, "provenance": "estimated", "saved": False,
            "model": model, "prompt_version": prompt.version}


def image_prompt(template: str, name: str, cuisine: str, ingredients: list[str]) -> str:
    """Fills {name}, {cuisine} and {ingredients} in one pass (matches FormCore RecipeDrafting.imagePrompt)."""
    names = ", ".join(sorted({i.strip() for i in ingredients if i.strip()}))[:400] or "as named"
    values = {"{name}": name[:120], "{cuisine}": (cuisine or "Indian")[:60], "{ingredients}": names}

    def fill(text: str, keys: list[str]) -> str:
        if not keys:
            return text
        return values[keys[0]].join(fill(part, keys[1:]) for part in text.split(keys[0]))

    return fill(template, list(values))


def generate_image(db: Session, settings: Settings, ai: AIClient, user_id: uuid.UUID, *, name: str, cuisine: str,
                   ingredients: list[str], request_id: str | None = None) -> dict[str, Any]:
    prompt = load_prompt(settings.prompts_dir, "recipe_image")
    model = settings.openai_image_model
    price = budget.price_for(db, model)
    budget.ensure_within_budget(db, settings, user_id, price.cost(Usage(images=1, input_tokens=300)))
    text = image_prompt(prompt.text, name, cuisine, ingredients)
    try:
        img = with_retries(lambda: ai.generate_image(model=model, prompt=text, size="1024x1024", quality="low"),
                           attempts=settings.openai_max_attempts, base_delay=settings.openai_backoff_base_seconds)
    except AIError as exc:
        raise AIUnavailable("The photo couldn't be made right now. The recipe keeps its illustration.",
                            code=exc.code if exc.code.startswith("ai_") else "ai_unavailable",
                            details={"retryable": exc.retryable}) from exc
    budget.record_usage(db, user_id=user_id, feature="recipe_image", model=model, usage=img.usage)
    audit(db, user_id, "recipe_image.generated", details={"prompt_version": prompt.version}, request_id=request_id)
    db.commit()
    return {"image_base64": base64.b64encode(img.data).decode(), "mime_type": img.mime_type, "label": "AI image",
            "model": model, "prompt_version": prompt.version}
