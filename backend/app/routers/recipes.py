"""Recipes, recipe nutrition and recipe image jobs."""
from __future__ import annotations

import uuid

from fastapi import APIRouter, BackgroundTasks, Depends, Header, Query, Request
from fastapi.responses import JSONResponse, Response
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai import recipes as ai_recipes
from app.ai.client import AIClient
from app.deps import Services, ai_rate_limit, current_user, get_db, require_ai, services
from app.errors import NotFound, ValidationFailed
from app.models import ImageJob, Recipe, User
from app.routers.common import ERRORS, idempotent, rid
from app.schemas.api import (
    FoodOut, ImageJobIn, ImageJobOut, IngredientNutritionOut, Page, RecipeGenerateIn, RecipeGenerateOut, RecipeImageIn,
    RecipeImageOut, RecipeIn, RecipeNutritionIn, RecipeNutritionOut, RecipeOut,
)
from app.services import nutrition
from app.services.audit import audit
from app.services.consent import require_consent
from app.services.idempotency import fingerprint
from app.services.images import request_image, run_image_job
from app.services.pagination import paginate
from app.services.storage import LocalStorage

router = APIRouter(prefix="/v1", tags=["recipes"], responses=ERRORS)


def _resolve(svc: Services, db: Session, ing) -> nutrition.FoodRecord:
    if ing.food_key:
        return nutrition.seed_food(svc.settings.foods_seed_path, ing.food_key)
    if ing.fdc_id:
        return svc.fdc.food(db, ing.fdc_id)
    raise ValidationFailed(f"{ing.name} needs a food_key or an fdc_id.", code="food_reference_required",
                           details={"ingredient": ing.name})


@router.post("/recipes/nutrition", response_model=RecipeNutritionOut,
             summary="Totals from per-100 g food data. Grams can be raw or cooked; mismatches need yield_factor")
def recipe_nutrition(body: RecipeNutritionIn, user: User = Depends(current_user), svc: Services = Depends(services),
                     db: Session = Depends(get_db)) -> RecipeNutritionOut:
    results = []
    for ing in body.ingredients:
        food = _resolve(svc, db, ing)
        results.append(nutrition.ingredient_nutrients(
            nutrition.IngredientInput(ing.name, ing.grams, ing.state, ing.yield_factor), food))
    out = nutrition.totals(results, servings=body.servings, cooked_total_grams=body.cooked_total_grams)
    return RecipeNutritionOut(
        ingredients=[IngredientNutritionOut(name=r.name, grams=r.grams, state=r.state, grams_as_food_basis=round(r.grams_as_food_basis, 1),
                                            food=FoodOut(**r.food.to_dict()),
                                            nutrients={k: None if v is None else round(v, 2) for k, v in r.nutrients.items()},
                                            assumptions=r.assumptions) for r in results],
        assumptions=[a for r in results for a in r.assumptions], **out)


@router.post("/recipes/generate", response_model=RecipeGenerateOut, dependencies=[Depends(ai_rate_limit)],
             responses={502: ERRORS[503]},
             summary="Complete recipes from a short request, for the person to preview. Nothing is saved; nutrition is an estimate")
def generate_recipes(body: RecipeGenerateIn, request: Request,
                     idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
                     user: User = Depends(current_user), svc: Services = Depends(services), ai: AIClient = Depends(require_ai),
                     db: Session = Depends(get_db)):
    require_consent(db, user.id, "ai_processing")

    def compute():
        return 200, ai_recipes.generate_recipes(db, svc.settings, ai, user.id, request=body.prompt, count=body.count,
                                                diet=body.diet, allergies=list(body.allergies), lite=body.lite,
                                                request_id=rid(request), preferences=list(body.preferences),
                                                avoid=list(body.avoid), dislikes=list(body.dislikes))

    return idempotent(db, request, user, idempotency_key, fingerprint(body.model_dump(mode="json")), compute,
                      svc.settings.idempotency_ttl_hours)


@router.post("/recipes/generate-image", response_model=RecipeImageOut, dependencies=[Depends(ai_rate_limit)],
             summary="One illustrative photo for a recipe kept on the phone. Returned inline, never stored by the server")
def generate_recipe_image(body: RecipeImageIn, request: Request, user: User = Depends(current_user),
                          svc: Services = Depends(services), ai: AIClient = Depends(require_ai),
                          db: Session = Depends(get_db)) -> dict:
    # No idempotency record: it would keep a copy of the image on the server.
    require_consent(db, user.id, "ai_processing")
    return ai_recipes.generate_image(db, svc.settings, ai, user.id, name=body.name, cuisine=body.cuisine,
                                     ingredients=list(body.ingredients), request_id=rid(request))


@router.get("/recipes", response_model=Page[RecipeOut])
def list_recipes(limit: int = Query(20, ge=1, le=100), cursor: str | None = None, user: User = Depends(current_user),
                 db: Session = Depends(get_db)) -> Page[RecipeOut]:
    rows, nxt = paginate(db, select(Recipe).where(Recipe.user_id == user.id), Recipe, limit=limit, cursor=cursor)
    return Page(items=[RecipeOut.model_validate(r) for r in rows], next_cursor=nxt)


@router.post("/recipes", response_model=RecipeOut, status_code=201, summary="Create a recipe (send Idempotency-Key)")
def create_recipe(body: RecipeIn, request: Request, idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
                  user: User = Depends(current_user), svc: Services = Depends(services), db: Session = Depends(get_db)):
    def compute():
        r = Recipe(user_id=user.id, name=body.name, cuisine=body.cuisine, description=body.description, servings=body.servings,
                   ingredients=[i.model_dump(mode="json") for i in body.ingredients], instructions=body.instructions)
        db.add(r)
        audit(db, user.id, "recipe.created", target_type="recipe", request_id=rid(request))
        db.commit()
        return 201, RecipeOut.model_validate(r).model_dump(mode="json")

    return idempotent(db, request, user, idempotency_key, fingerprint(body.model_dump(mode="json")), compute,
                      svc.settings.idempotency_ttl_hours)


def _recipe(db: Session, user: User, recipe_id: uuid.UUID) -> Recipe:
    r = db.execute(select(Recipe).where(Recipe.id == recipe_id, Recipe.user_id == user.id)).scalar_one_or_none()
    if r is None:
        raise NotFound("Recipe not found.", code="recipe_not_found")
    return r


@router.get("/recipes/{recipe_id}", response_model=RecipeOut)
def get_recipe(recipe_id: uuid.UUID, user: User = Depends(current_user), db: Session = Depends(get_db)) -> Recipe:
    return _recipe(db, user, recipe_id)


@router.delete("/recipes/{recipe_id}", status_code=204)
def delete_recipe(recipe_id: uuid.UUID, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> None:
    db.delete(_recipe(db, user, recipe_id))
    audit(db, user.id, "recipe.deleted", target_type="recipe", target_id=recipe_id, request_id=rid(request))
    db.commit()


def job_out(svc: Services, job: ImageJob) -> dict:
    url = svc.storage.signed_url(job.storage_key, svc.settings.signed_url_ttl_seconds) if job.status == "succeeded" and job.storage_key else None
    return ImageJobOut(id=job.id, recipe_id=job.recipe_id, status=job.status, variant=job.variant, cached=job.cached,
                       image_url=url, url_expires_in=svc.settings.signed_url_ttl_seconds if url else None,
                       error_code=job.error_code, content_hash=job.content_hash, created_at=job.created_at).model_dump(mode="json")


@router.post("/recipes/{recipe_id}/image", response_model=ImageJobOut, status_code=202, dependencies=[Depends(ai_rate_limit)],
             summary="Start an illustrative photo job. 200 with the image when cached, 202 while generating")
def recipe_image(recipe_id: uuid.UUID, request: Request, background: BackgroundTasks, body: ImageJobIn | None = None,
                 idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
                 user: User = Depends(current_user), svc: Services = Depends(services), db: Session = Depends(get_db)):
    variant = (body or ImageJobIn()).variant
    require_consent(db, user.id, "ai_processing")
    _recipe(db, user, recipe_id)
    if svc.ai is None:
        from app.errors import AIUnavailable

        raise AIUnavailable("Image generation is not configured. The app shows a placeholder.", code="ai_not_configured")
    run_after: list[uuid.UUID] = []

    def compute():
        job, needs_run = request_image(db, svc, user.id, recipe_id, variant, rid(request))
        if needs_run:
            run_after.append(job.id)
        return (200 if job.status == "succeeded" else 202), job_out(svc, job)

    resp = idempotent(db, request, user, idempotency_key, fingerprint(str(recipe_id), variant), compute,
                      svc.settings.idempotency_ttl_hours)
    for job_id in run_after:
        background.add_task(run_image_job, svc, job_id)
    resp.background = background
    return resp


@router.get("/images/jobs/{job_id}", response_model=ImageJobOut, summary="Poll an image job. image_url is a short-lived signed URL")
def image_job(job_id: uuid.UUID, user: User = Depends(current_user), svc: Services = Depends(services), db: Session = Depends(get_db)):
    job = db.execute(select(ImageJob).where(ImageJob.id == job_id, ImageJob.user_id == user.id)).scalar_one_or_none()
    if job is None:
        raise NotFound("Image job not found.", code="image_job_not_found")
    return JSONResponse(job_out(svc, job))


@router.get("/media/{key:path}", include_in_schema=False)
def media(key: str, expires: int, sig: str, svc: Services = Depends(services)) -> Response:
    """Serves local-storage objects for development. Production uses S3 presigned URLs instead."""
    st = svc.storage
    if not isinstance(st, LocalStorage) or not st.verify(key, expires, sig):
        raise NotFound("Not found.", code="not_found")
    data = st.get(key)
    if data is None:
        raise NotFound("Not found.", code="not_found")
    return Response(data, media_type="image/webp", headers={"Cache-Control": "private, max-age=300"})
