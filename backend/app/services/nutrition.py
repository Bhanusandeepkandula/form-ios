"""Recipe nutrition from per-100 g food composition data, raw/cooked yield aware.

Rules
- Every ingredient resolves to a food record with per-100 g values and a basis (raw or cooked).
- If the quantity was weighed in a different state than the food record, a yield factor is required:
  yield_factor = cooked weight / raw weight. Raw grams = cooked grams / yield_factor and vice versa.
  We never guess a yield silently; the request is rejected with yield_factor_required.
- Missing nutrients stay missing (None) and are reported, they are never treated as zero.
- Energy is reported from the composition data, and separately from macros at 4/4/9 kcal per gram,
  with the relative difference so clients can flag inconsistent data.
"""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path
from typing import Any

from app.errors import NotFound, ValidationFailed
from app.services.fdc import NUTRIENT_FIELDS, FoodRecord

KCAL_PER_G = {"protein_g": 4.0, "carbs_g": 4.0, "fat_g": 9.0}


@lru_cache(maxsize=4)
def load_seed(path: str) -> dict[str, Any]:
    p = Path(path)
    if not p.exists():
        return {"foods": []}
    return json.loads(p.read_text(encoding="utf-8"))


def seed_food(path: str, key: str) -> FoodRecord:
    for f in load_seed(path).get("foods", []):
        if f["key"] == key:
            return FoodRecord(fdc_id=f["fdc_id"], description=f["description"], data_type=f.get("data_type"),
                              basis=f["basis"], per_100g={k: f["per_100g"].get(k) for k in NUTRIENT_FIELDS},
                              energy_basis=f.get("energy_basis"), source=f.get("source", "USDA FoodData Central"),
                              verified=bool(f.get("verified")), fetched_at=f.get("fetched_at"), notes=list(f.get("notes", [])))
    raise NotFound(f"Unknown food key {key}.", code="food_not_found")


def seed_keys(path: str) -> list[str]:
    return [f["key"] for f in load_seed(path).get("foods", [])]


@dataclass
class IngredientInput:
    name: str
    grams: float
    state: str  # raw | cooked, the state the grams were weighed in
    yield_factor: float | None = None


@dataclass
class IngredientResult:
    name: str
    grams: float
    state: str
    grams_as_food_basis: float
    food: FoodRecord
    nutrients: dict[str, float | None]
    assumptions: list[str] = field(default_factory=list)


def _round(v: float | None, nd: int = 1) -> float | None:
    return None if v is None else round(v, nd)


def ingredient_nutrients(ing: IngredientInput, food: FoodRecord) -> IngredientResult:
    if ing.grams <= 0:
        raise ValidationFailed("Ingredient grams must be greater than zero.", code="invalid_quantity",
                               details={"ingredient": ing.name})
    assumptions: list[str] = []
    grams = ing.grams
    if food.basis in ("raw", "cooked") and ing.state != food.basis:
        if not ing.yield_factor or ing.yield_factor <= 0:
            raise ValidationFailed(
                f"{ing.name} was weighed {ing.state} but the food data is {food.basis}. Send yield_factor "
                f"(cooked weight divided by raw weight) or pick a {ing.state} food.",
                code="yield_factor_required", details={"ingredient": ing.name, "food_basis": food.basis, "state": ing.state})
        grams = ing.grams / ing.yield_factor if ing.state == "cooked" else ing.grams * ing.yield_factor
        assumptions.append(f"Converted {ing.grams:g} g {ing.state} to {grams:.1f} g {food.basis} with yield factor {ing.yield_factor:g}.")
    elif food.basis not in ("raw", "cooked"):
        assumptions.append(f"Food data state is {food.basis}; grams used as given.")
    factor = grams / 100.0
    nutrients = {k: (None if v is None else v * factor) for k, v in food.per_100g.items()}
    if not food.verified:
        assumptions.append(f"{food.description} uses reference values that were not fetched live (verified false).")
    return IngredientResult(ing.name, ing.grams, ing.state, grams, food, nutrients, assumptions)


def totals(results: list[IngredientResult], *, servings: float, cooked_total_grams: float | None = None) -> dict[str, Any]:
    if servings <= 0:
        raise ValidationFailed("Servings must be greater than zero.", code="invalid_servings")
    total: dict[str, float | None] = {}
    missing: dict[str, list[str]] = {}
    for k in NUTRIENT_FIELDS:
        vals = [r.nutrients.get(k) for r in results]
        known = [v for v in vals if v is not None]
        gaps = [r.name for r in results if r.nutrients.get(k) is None]
        if gaps:
            missing[k] = gaps
        # A total with gaps is a lower bound; report it with the gap list rather than hide it.
        total[k] = sum(known) if known else None
    p, c, f = (total.get("protein_g") or 0.0), (total.get("carbs_g") or 0.0), (total.get("fat_g") or 0.0)
    from_macros = p * KCAL_PER_G["protein_g"] + c * KCAL_PER_G["carbs_g"] + f * KCAL_PER_G["fat_g"]
    energy = total.get("energy_kcal")
    diff = None if not energy else abs(energy - from_macros) / energy
    per_serving = {k: (None if v is None else v / servings) for k, v in total.items()}
    out: dict[str, Any] = {
        "totals": {k: _round(v) for k, v in total.items()},
        "per_serving": {k: _round(v) for k, v in per_serving.items()},
        "servings": servings,
        "energy_kcal_from_macros": round(from_macros, 1),
        "energy_macro_difference": None if diff is None else round(diff, 3),
        "energy_consistent": None if diff is None else diff <= 0.15,
        "missing_nutrients": missing,
        "raw_weight_g": round(sum(r.grams_as_food_basis if r.food.basis == "raw" else 0 for r in results), 1),
        "per_100g_cooked": None,
    }
    if cooked_total_grams:
        if cooked_total_grams <= 0:
            raise ValidationFailed("cooked_total_grams must be greater than zero.", code="invalid_quantity")
        out["per_100g_cooked"] = {k: _round(None if v is None else v * 100.0 / cooked_total_grams) for k, v in total.items()}
    return out
