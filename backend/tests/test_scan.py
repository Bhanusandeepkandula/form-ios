"""Meal scan: schema validation, retry once on invalid JSON, typed error, never saved."""
from app.ai.client import AIError
from app.ai.scan import OIL_QUESTION
from app.models import AuditEvent
from conftest import json_turn

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 400

GOOD = {
    "candidates": [
        {"name": "Chicken curry", "food_key": "chicken_breast_roasted", "grams_low": 120, "grams_high": 180,
         "preparation": "curry", "confidence": 0.6, "assumptions": ["assumed boneless"], "may_contain_hidden_fat": True},
        {"name": "White rice", "food_key": "rice_white_cooked", "grams_low": 150, "grams_high": 220,
         "preparation": "steamed", "confidence": 0.7, "assumptions": [], "may_contain_hidden_fat": False},
        {"name": "Pickle", "food_key": None, "grams_low": 5, "grams_high": 15, "preparation": "unknown", "confidence": 0.3,
         "assumptions": [], "may_contain_hidden_fat": True},
    ],
    "clarifying_questions": ["Was the plate a standard dinner plate?"],
    "overall_confidence": 0.55,
    "notes": "Portions are estimates.",
}


def _user(h):
    a = h.login("scanner")
    h.grant(a, "ai_processing")
    return a


def _scan(h, a, note=None, data=JPEG, key=None):
    headers = {**a, **({"Idempotency-Key": key} if key else {})}
    return h.client.post("/v1/meals/scan", files={"image": ("meal.jpg", data, "image/jpeg")},
                         data={"note": note} if note else None, headers=headers)


def test_valid_scan_returns_ranges_and_asks_about_oil(h):
    a = _user(h)
    h.ai.create_turns.append(json_turn(GOOD))
    r = _scan(h, a, note="lunch at work")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["saved"] is False and body["status"] == "needs_review" and body["provenance"] == "estimated"
    rice = body["candidates"][1]
    # 130 kcal per 100 g cooked rice (USDA FDC 168878) x 150-220 g
    assert rice["estimated_nutrition"]["energy_kcal"] == {"low": 195.0, "high": 286.0}
    assert rice["estimated_nutrition"]["source"] == "USDA FDC 168878"
    assert body["candidates"][2]["estimated_nutrition"] is None
    assert OIL_QUESTION in body["clarifying_questions"]
    req = h.ai.requests[0]
    assert req.text_format["strict"] is True and req.text_format["type"] == "json_schema"
    assert req.model == h.settings.openai_vision_model
    text_part = req.input[0]["content"][0]["text"]
    assert '<untrusted_data source="meal_note">' in text_part and "lunch at work" in text_part
    assert req.input[0]["content"][1]["image_url"].startswith("data:image/jpeg;base64,")
    with h.db() as db:  # only an audit line, no meal log, no photo
        ev = db.query(AuditEvent).filter_by(action="meal.scanned").one()
        assert ev.details == {"candidates": 3, "prompt_version": body["prompt_version"]}


def test_invalid_json_retried_once_then_succeeds(h):
    a = _user(h)
    h.ai.create_turns += [json_turn("{not json"), json_turn(GOOD)]
    r = _scan(h, a)
    assert r.status_code == 200 and len(h.ai.requests) == 2
    assert h.ai.requests[1].input[-1]["role"] == "developer"


def test_invalid_twice_is_typed_error(h):
    a = _user(h)
    bad_schema = dict(GOOD, candidates=[dict(GOOD["candidates"][0], grams_low=300, grams_high=100)])
    h.ai.create_turns += [json_turn("[]"), json_turn(bad_schema)]
    r = _scan(h, a)
    assert r.status_code == 502 and r.json()["error"]["code"] == "ai_invalid_output"
    assert len(h.ai.requests) == 2


def test_food_key_outside_allowed_list_is_invalid(h):
    a = _user(h)
    evil = dict(GOOD, candidates=[dict(GOOD["candidates"][0], food_key="users; drop table")])
    h.ai.create_turns += [json_turn(evil), json_turn(evil)]
    assert _scan(h, a).json()["error"]["code"] == "ai_invalid_output"


def test_upstream_failure_and_bad_image(h):
    a = _user(h)
    h.ai.create_turns += [AIError("down", retryable=True, code="ai_timeout")] * 3
    r = _scan(h, a)
    assert r.status_code == 503 and r.json()["error"]["code"] == "ai_timeout"
    assert len(h.ai.requests) == 3  # retried with backoff, then gave up
    gif = _scan(h, a, data=b"GIF89a" + b"\x00" * 400)
    assert gif.status_code == 415 and gif.json()["error"]["code"] == "unsupported_image"


def test_scan_needs_consent(h):
    a = h.login("noscan")
    assert _scan(h, a).json()["error"]["code"] == "consent_required"


def test_scan_idempotency_avoids_second_charge(h):
    a = _user(h)
    h.ai.create_turns.append(json_turn(GOOD))
    r1 = _scan(h, a, key="scan-key-00001")
    r2 = _scan(h, a, key="scan-key-00001")
    assert r1.json()["scan_id"] == r2.json()["scan_id"] and len(h.ai.requests) == 1
