"""Recipe photo generation as async jobs with a content-hash cache.

The hash covers prompt version, model, variant and the recipe's name, cuisine and ingredient names, so
identical requests reuse one stored image (no second charge). Images are labelled illustrative and live in
private storage behind expiring signed URLs. Failures leave a failed job; the app shows a placeholder.
"""
from __future__ import annotations

import hashlib
import json
import logging
import uuid

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai import budget
from app.ai.client import AIError, Usage, with_retries
from app.ai.prompts import load_prompt
from app.deps import Services
from app.errors import NotFound
from app.models import ImageJob, Recipe
from app.services.audit import audit

log = logging.getLogger("form.images")

VARIANTS = {
    "thumbnail": ("1024x1024", "low"),
    "detail": ("1024x1024", "medium"),
    "card": ("1536x1024", "medium"),
    "prep": ("1536x1024", "medium"),
}


def recipe_prompt(template: str, recipe: Recipe) -> str:
    names = ", ".join(sorted({str(i.get("name", "")).strip() for i in recipe.ingredients if i.get("name")}))[:400] or "as named"
    # str.replace, not format: recipe text must never be interpreted as a template
    return (template.replace("{name}", recipe.name[:120]).replace("{cuisine}", (recipe.cuisine or "Indian")[:60])
            .replace("{ingredients}", names))


def content_hash(recipe: Recipe, variant: str, model: str, prompt_version: str) -> str:
    key = {"v": prompt_version, "m": model, "variant": variant, "name": recipe.name.strip().lower(),
           "cuisine": (recipe.cuisine or "").strip().lower(),
           "ingredients": sorted({str(i.get("name", "")).strip().lower() for i in recipe.ingredients})}
    return hashlib.sha256(json.dumps(key, sort_keys=True).encode()).hexdigest()


def request_image(db: Session, svc: Services, user_id: uuid.UUID, recipe_id: uuid.UUID, variant: str,
                  request_id: str | None = None) -> tuple[ImageJob, bool]:
    """Returns (job, needs_background_run)."""
    recipe = db.execute(select(Recipe).where(Recipe.id == recipe_id, Recipe.user_id == user_id)).scalar_one_or_none()
    if recipe is None:
        raise NotFound("Recipe not found.", code="recipe_not_found")
    s = svc.settings
    prompt = load_prompt(s.prompts_dir, "recipe_image")
    h = content_hash(recipe, variant, s.openai_image_model, prompt.version)
    pending = db.execute(select(ImageJob).where(ImageJob.user_id == user_id, ImageJob.content_hash == h,
                                                ImageJob.status.in_(["queued", "running"]))).scalars().first()
    if pending is not None:
        return pending, False
    if s.ai_image_cache_enabled:
        done = db.execute(select(ImageJob).where(ImageJob.content_hash == h, ImageJob.status == "succeeded")
                          .order_by(ImageJob.created_at.desc())).scalars().first()
        if done is not None and done.storage_key and svc.storage.exists(done.storage_key):
            if done.user_id == user_id and done.recipe_id == recipe_id:
                return done, False
            job = ImageJob(user_id=user_id, recipe_id=recipe_id, content_hash=h, variant=variant, status="succeeded",
                           storage_key=done.storage_key, cached=True, model=done.model, prompt_version=done.prompt_version)
            db.add(job)
            audit(db, user_id, "recipe_image.cached", target_type="recipe", target_id=recipe_id, request_id=request_id)
            db.commit()
            return job, False
    price = budget.price_for(db, s.openai_image_model)
    budget.ensure_within_budget(db, s, user_id, price.cost(Usage(images=1, input_tokens=300)))
    job = ImageJob(user_id=user_id, recipe_id=recipe_id, content_hash=h, variant=variant, status="queued",
                   model=s.openai_image_model, prompt_version=prompt.version)
    db.add(job)
    audit(db, user_id, "recipe_image.requested", target_type="recipe", target_id=recipe_id, request_id=request_id)
    db.commit()
    return job, True


def run_image_job(svc: Services, job_id: uuid.UUID) -> None:
    db = svc.db.session()
    try:
        job = db.get(ImageJob, job_id)
        if job is None or job.status not in ("queued",):
            return
        recipe = db.get(Recipe, job.recipe_id)
        if recipe is None or svc.ai is None:
            job.status, job.error_code = "failed", "ai_not_configured" if svc.ai is None else "recipe_not_found"
            db.commit()
            return
        job.status, job.attempts = "running", job.attempts + 1
        db.commit()
        s = svc.settings
        prompt = load_prompt(s.prompts_dir, "recipe_image")
        size, quality = VARIANTS.get(job.variant, VARIANTS["detail"])
        text = recipe_prompt(prompt.text, recipe)
        try:
            img = with_retries(lambda: svc.ai.generate_image(model=job.model, prompt=text, size=size, quality=quality),
                               attempts=s.openai_max_attempts, base_delay=s.openai_backoff_base_seconds)
        except AIError as exc:
            job.status, job.error_code = "failed", exc.code
            db.commit()
            log.warning("image job failed", extra={"code": exc.code})
            return
        key = f"images/{job.content_hash}/{job.variant}.webp"
        try:
            svc.storage.put(key, img.data, img.mime_type)
        except Exception:  # noqa: BLE001
            log.exception("image storage failed")
            job.status, job.error_code = "failed", "storage_failed"
            budget.record_usage(db, user_id=job.user_id, feature="recipe_image", model=job.model, usage=img.usage)
            return
        budget.record_usage(db, user_id=job.user_id, feature="recipe_image", model=job.model, usage=img.usage)
        job.status, job.storage_key = "succeeded", key
        db.commit()
    finally:
        db.close()
