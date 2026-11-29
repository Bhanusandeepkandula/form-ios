"""USDA FoodData Central proxy with cache, plus the bundled seed."""
from __future__ import annotations

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.deps import Services, current_user, get_db, services
from app.errors import UpstreamUnavailable
from app.models import User
from app.routers.common import ERRORS
from app.schemas.api import FoodOut, FoodSearchOut
from app.services import nutrition

router = APIRouter(prefix="/v1/foods", tags=["foods"], responses=ERRORS)


def _seed_matches(path: str, query: str) -> list[dict]:
    words = [w for w in query.lower().split() if w]
    out = []
    for f in nutrition.load_seed(path).get("foods", []):
        hay = (f["description"] + " " + f["key"]).lower()
        if all(w in hay for w in words):
            out.append(nutrition.seed_food(path, f["key"]).to_dict())
    return out


@router.get("/search", response_model=FoodSearchOut, summary="Search Foundation and SR Legacy foods (per 100 g)")
def search(q: str = Query(min_length=2, max_length=100), page: int = Query(1, ge=1, le=50),
           page_size: int = Query(20, ge=1, le=50), user: User = Depends(current_user), svc: Services = Depends(services),
           db: Session = Depends(get_db)) -> FoodSearchOut:
    try:
        foods, total, cached = svc.fdc.search(db, q, page_size=page_size, page_number=page)
    except UpstreamUnavailable:
        items = _seed_matches(svc.settings.foods_seed_path, q)
        return FoodSearchOut(items=[FoodOut(**i) for i in items], total_hits=len(items), page=1, source="seed_fallback")
    return FoodSearchOut(items=[FoodOut(**f.to_dict()) for f in foods], total_hits=total, page=page,
                         source="fdc_cache" if cached else "fdc")


@router.get("/seed", response_model=list[FoodOut], summary="Bundled staple foods (contracts/foods_seed.json)")
def seed(user: User = Depends(current_user), svc: Services = Depends(services)) -> list[FoodOut]:
    return [FoodOut(**nutrition.seed_food(svc.settings.foods_seed_path, k).to_dict()) for k in nutrition.seed_keys(svc.settings.foods_seed_path)]


@router.get("/{fdc_id}", response_model=FoodOut, summary="One food by FDC id (cached)")
def food(fdc_id: int, user: User = Depends(current_user), svc: Services = Depends(services), db: Session = Depends(get_db)) -> FoodOut:
    return FoodOut(**svc.fdc.food(db, fdc_id).to_dict())
