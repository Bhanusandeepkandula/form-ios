"""Recipe nutrition math, raw vs cooked yields, FDC parsing with recorded fixtures, cache and fallback."""
import json

import pytest

from app.services.fdc import parse_food
from app.services.nutrition import load_seed
from conftest import FIXTURES


def _post(h, a, ingredients, **kw):
    return h.client.post("/v1/recipes/nutrition", json={"ingredients": ingredients, **kw}, headers=a)


def test_seed_foods_are_4_4_9_consistent(h):
    seed = load_seed(h.settings.foods_seed_path)
    assert seed["foods"] and seed["verified"] is False  # mixed file, per-food flags are authoritative
    for f in seed["foods"]:
        p = f["per_100g"]
        assert f["source"].startswith("USDA FoodData Central") and f["fdc_id"]
        if not f["verified"]:
            assert f["fetched_at"] is None
        macros = 4 * p["protein_g"] + 4 * p["carbs_g"] + 9 * p["fat_g"]
        # Atwater specific factors and fibre (inside carbs by difference) make FDC energy differ from 4/4/9.
        # Plain 4/4/9 must be within 12 %, or within 12 % once fibre is counted at 2 kcal/g (leafy vegetables).
        fibre = p.get("fiber_g") or 0
        adjusted = macros - 2 * fibre
        assert min(abs(macros - p["energy_kcal"]), abs(adjusted - p["energy_kcal"])) / p["energy_kcal"] < 0.12, f["key"]


def test_recipe_totals_and_per_serving(h):
    a = h.login("cook")
    r = _post(h, a, [{"name": "chicken", "grams": 500, "state": "raw", "food_key": "chicken_breast_raw"},
                     {"name": "rice", "grams": 300, "state": "raw", "food_key": "rice_white_raw"},
                     {"name": "oil", "grams": 20, "state": "raw", "food_key": "peanut_oil"},
                     {"name": "onion", "grams": 150, "state": "raw", "food_key": "onion_raw"}],
              servings=4, cooked_total_grams=1500)
    assert r.status_code == 200, r.text
    b = r.json()
    # 500 g x 120 + 300 g x 365 + 20 g x 884 + 150 g x 40 per 100 g
    assert b["totals"]["energy_kcal"] == pytest.approx(600 + 1095 + 176.8 + 60, abs=0.1)
    assert b["totals"]["protein_g"] == pytest.approx(5 * 22.5 + 3 * 7.13 + 0 + 1.5 * 1.1, abs=0.1)
    assert b["per_serving"]["energy_kcal"] == pytest.approx(b["totals"]["energy_kcal"] / 4, abs=0.1)
    assert b["per_100g_cooked"]["energy_kcal"] == pytest.approx(b["totals"]["energy_kcal"] / 15, abs=0.1)
    assert b["energy_consistent"] is True and b["energy_macro_difference"] < 0.05
    expected = 4 * b["totals"]["protein_g"] + 4 * b["totals"]["carbs_g"] + 9 * b["totals"]["fat_g"]
    assert b["energy_kcal_from_macros"] == pytest.approx(expected, abs=0.5)
    assert b["provenance"] == "calculated"


def test_raw_vs_cooked_with_yield(h):
    a = h.login("yield")
    cooked_direct = _post(h, a, [{"name": "rice", "grams": 300, "state": "cooked", "food_key": "rice_white_cooked"}]).json()
    # 300 g cooked rice from raw data needs a yield factor
    missing = _post(h, a, [{"name": "rice", "grams": 300, "state": "cooked", "food_key": "rice_white_raw"}])
    assert missing.status_code == 422 and missing.json()["error"]["code"] == "yield_factor_required"
    via_raw = _post(h, a, [{"name": "rice", "grams": 300, "state": "cooked", "food_key": "rice_white_raw", "yield_factor": 2.8}]).json()
    ing = via_raw["ingredients"][0]
    assert ing["grams_as_food_basis"] == pytest.approx(300 / 2.8, abs=0.1)
    assert via_raw["totals"]["energy_kcal"] == pytest.approx(300 / 2.8 * 3.65, abs=0.2)
    assert "yield factor 2.8" in via_raw["assumptions"][0]
    # raw rice weighed, cooked data: multiply by yield
    raw_to_cooked = _post(h, a, [{"name": "rice", "grams": 100, "state": "raw", "food_key": "rice_white_cooked", "yield_factor": 2.8}]).json()
    assert raw_to_cooked["ingredients"][0]["grams_as_food_basis"] == pytest.approx(280, abs=0.1)
    # same food, same state: no conversion, matches FDC per 100 g exactly
    assert cooked_direct["totals"]["energy_kcal"] == pytest.approx(390.0)
    # raw and cooked chicken differ per 100 g, so the state matters
    raw = _post(h, a, [{"name": "c", "grams": 100, "state": "raw", "food_key": "chicken_breast_raw"}]).json()["totals"]["energy_kcal"]
    cooked = _post(h, a, [{"name": "c", "grams": 100, "state": "cooked", "food_key": "chicken_breast_roasted"}]).json()["totals"]["energy_kcal"]
    assert (raw, cooked) == (120.0, 165.0)


def test_missing_nutrients_stay_missing(h):
    a = h.login("missing")
    b = _post(h, a, [{"name": "toor dal", "grams": 100, "state": "raw", "food_key": "toor_dal_raw"}]).json()
    assert b["totals"]["sugars_g"] is None and b["missing_nutrients"]["sugars_g"] == ["toor dal"]
    unverified = _post(h, a, [{"name": "milk", "grams": 200, "state": "raw", "food_key": "milk_whole"}]).json()
    assert any("verified false" in x for x in unverified["assumptions"])
    bad = _post(h, a, [{"name": "x", "grams": 10, "state": "raw"}])
    assert bad.status_code == 422 and bad.json()["error"]["code"] == "food_reference_required"


def test_parse_recorded_search_fixture():
    data = json.loads((FIXTURES / "fdc_search_sr_legacy.json").read_text())
    foods = {f["fdcId"]: parse_food(f) for f in data["foods"]}
    egg = foods[171287]
    assert egg.description == "Egg, whole, raw, fresh" and egg.basis == "raw" and egg.energy_basis == "kcal_1008"
    assert egg.per_100g["energy_kcal"] == 143.0 and egg.per_100g["protein_g"] == 12.6 and egg.per_100g["sodium_mg"] == 142.0
    assert egg.per_100g["saturated_fat_g"] is not None
    oil = foods[171410]
    assert oil.per_100g["fat_g"] == 100.0 and oil.per_100g["energy_kcal"] == 884.0
    assert foods[172436].per_100g["sugars_g"] is None  # not reported for pigeon peas


def test_atwater_fallback_and_kj_ignored():
    food = json.loads((FIXTURES / "fdc_food_foundation_synthetic.json").read_text())
    rec = parse_food(food)
    assert rec.per_100g["energy_kcal"] == 341.0 and rec.energy_basis == "atwater_specific"
    assert rec.per_100g["sugars_g"] == 2.0  # from 1063
    food["foodNutrients"] = [n for n in food["foodNutrients"] if n["nutrient"]["id"] != 2048]
    rec2 = parse_food(food)
    assert rec2.per_100g["energy_kcal"] == 352.0 and rec2.energy_basis == "atwater_general"
    food["foodNutrients"] = [n for n in food["foodNutrients"] if n["nutrient"]["id"] != 2047]
    assert parse_food(food).per_100g["energy_kcal"] is None  # the 1480 kJ row is never used as kcal


def test_search_proxy_cache_and_key_in_header(h):
    a = h.login("searcher")
    r1 = h.client.get("/v1/foods/search?q=egg", headers=a)
    assert r1.status_code == 200 and r1.json()["source"] == "fdc" and len(r1.json()["items"]) == 4
    r2 = h.client.get("/v1/foods/search?q=EGG ", headers=a)
    assert r2.json()["source"] == "fdc_cache" and len(h.fdc_calls) == 1
    call = h.fdc_calls[0]
    assert call.headers["X-Api-Key"] == "test-fdc-key" and "api_key" not in str(call.url)
    body = json.loads(call.content)
    assert body["dataType"] == ["Foundation", "SR Legacy"] and body["query"] == "egg"
    detail = h.client.get("/v1/foods/9990001", headers=a).json()
    assert detail["energy_basis"] == "atwater_specific"
    via_fdc = h.client.post("/v1/recipes/nutrition", json={"ingredients": [{"name": "lentils", "grams": 50, "state": "raw", "fdc_id": 9990001}]},
                            headers=a).json()
    assert via_fdc["totals"]["energy_kcal"] == pytest.approx(170.5)
    assert h.client.get("/v1/foods/123", headers=a).json()["error"]["code"] == "food_not_found"


def test_search_falls_back_to_seed_when_fdc_limited(h):
    a = h.login("limited")
    h.fdc_status = 429
    r = h.client.get("/v1/foods/search?q=chicken breast", headers=a)
    assert r.status_code == 200 and r.json()["source"] == "seed_fallback"
    assert {i["fdc_id"] for i in r.json()["items"]} == {171077, 171477}
