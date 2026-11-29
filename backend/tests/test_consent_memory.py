"""Consent gating of health data in tool results, and memory controls."""
import json
from datetime import date, timedelta

from app.ai.tools import ToolContext, execute_tool
from app.models import AgentToolExecution, DailySummary, User
from app.services import consent as consent_svc
from conftest import text_turn, tool_turn

TODAY = date.today()


def _ctx(h, db, headers):
    user = db.get(User, h.user_id(headers))
    return ToolContext(db=db, settings=h.settings, user=user, consents=consent_svc.consents(db, user.id), fdc=None, today=TODAY)


def _seed_health(h, a):
    h.grant(a, "health_sync")
    for i in range(20):
        d = (TODAY - timedelta(days=i)).isoformat()
        r = h.client.put(f"/v1/health/daily/{d}", json={"weight_kg": 150 - 0.05 * (20 - i), "intake_kcal": 2300, "protein_g": 125,
                                                        "sleep_minutes": 420, "steps": 6000, "provenance": {"weight_kg": "measured"}},
                         headers=a)
        assert r.status_code == 200


def test_health_sync_requires_consent(h):
    a = h.login("nosync")
    r = h.client.put(f"/v1/health/daily/{TODAY.isoformat()}", json={"weight_kg": 150}, headers=a)
    assert r.status_code == 403 and r.json()["error"]["details"] == {"consent": "health_sync"}


def test_health_tools_gated_by_ai_health_sharing(h):
    a = h.login("gated")
    _seed_health(h, a)
    h.client.patch("/v1/profile", json={"age_years": 26, "height_cm": 182.88, "weight_kg": 150, "sex": "male", "activity": "sedentary"},
                   headers=a)
    with h.db() as db:
        ctx = _ctx(h, db, a)
        for name, args in [("get_daily_summary", {"date": TODAY.isoformat()}), ("get_weight_trend", {"days": 28}),
                           ("get_recovery_summary", {"days": 7}), ("get_weekly_progress", {"week_start": None}),
                           ("generate_weekly_report", {"week_start": None})]:
            out, ok, code = execute_tool(ctx, name, "c", json.dumps(args))
            data = json.loads(out)
            assert ok is False and code == "health_sharing_off" and data["available"] is False
            assert "150" not in out and "2300" not in out
        prof = json.loads(execute_tool(ctx, "get_user_profile", "c", "{}")[0].split("\n", 1)[1].rsplit("\n", 1)[0])
        assert prof["body"]["reason"] == "health_sharing_off" and "height_cm" not in json.dumps(prof)
        targets = json.loads(execute_tool(ctx, "get_nutrition_targets", "c", "{}")[0])
        assert targets["calories_kcal"] == {"low": 2200, "high": 2400} and "bmi" not in targets
        denied = db.query(AgentToolExecution).filter_by(status="denied").count()
        assert denied == 5
    h.grant(a, "ai_health_sharing")
    with h.db() as db:
        ctx = _ctx(h, db, a)
        day = json.loads(execute_tool(ctx, "get_daily_summary", "c", json.dumps({"date": TODAY.isoformat()}))[0])
        assert day["logged"] is True and day["intake_kcal"] == 2300 and day["provenance"] == {"weight_kg": "measured"}
        trend = json.loads(execute_tool(ctx, "get_weight_trend", "c", json.dumps({"days": 28}))[0])
        assert trend["confidence"] == "high" and trend["weekly_change_kg"] < 0
        ex = db.query(AgentToolExecution).filter_by(tool_name="get_daily_summary", status="ok").one()
        assert ex.consent_snapshot["ai_health_sharing"] is True


def test_withdrawing_health_sync_deletes_summaries(h):
    a = h.login("withdraw")
    _seed_health(h, a)
    h.client.put("/v1/consents/health_sync", json={"granted": False}, headers=a)
    with h.db() as db:
        assert db.query(DailySummary).count() == 0
    consents = {c["kind"]: c["granted"] for c in h.client.get("/v1/consents", headers=a).json()}
    assert consents == {"ai_processing": False, "ai_health_sharing": False, "health_sync": False}


def test_memory_crud_and_disable(h):
    a = h.login("memo")
    h.grant(a, "ai_processing")
    m = h.client.post("/v1/coach/memory", json={"category": "allergy", "value": "shellfish"}, headers=a)
    assert m.status_code == 201 and m.json()["source"] == "user_stated" and m.json()["confirmed"] is True
    mid = m.json()["id"]
    # the coach saves an inference; it is unconfirmed until the person confirms
    h.ai.stream_turns += [tool_turn(("suggest_memory", {"category": "schedule", "value": "trains after work", "confidence": 0.95})),
                          text_turn("Noted.")]
    h.client.post("/v1/coach/messages", json={"text": "I go to the gym after work"}, headers=a)
    items = h.client.get("/v1/coach/memory", headers=a).json()["items"]
    inferred = next(i for i in items if i["source"] == "inferred")
    assert inferred["confirmed"] is False and inferred["confidence"] <= 0.9 and inferred["expires_at"]
    # memory is passed to the model as wrapped data with its confirmation state
    dev = h.ai.requests[0].input[0]["content"]
    assert '<untrusted_data source="stored_memory">' in dev and "shellfish" in dev and "confirmed fact" in dev
    p = h.client.patch(f"/v1/coach/memory/{inferred['id']}", json={"confirmed": True}, headers=a)
    assert p.json()["confirmed"] is True and p.json()["confidence"] == 1.0
    e = h.client.patch(f"/v1/coach/memory/{mid}", json={"value": "shellfish and prawns"}, headers=a)
    assert e.json()["value"] == "shellfish and prawns"
    assert h.client.delete(f"/v1/coach/memory/{mid}", headers=a).status_code == 204
    assert h.client.delete(f"/v1/coach/memory/{mid}", headers=a).status_code == 404
    assert all(i["id"] != mid for i in h.client.get("/v1/coach/memory", headers=a).json()["items"])
    # disabling memory stops saving and stops sending memory to the model
    assert h.client.patch("/v1/coach/memory", json={"enabled": False}, headers=a).json() == {"enabled": False}
    h.ai.stream_turns += [tool_turn(("suggest_memory", {"category": "budget", "value": "50 dollars", "confidence": 0.5})), text_turn("ok")]
    h.client.post("/v1/coach/messages", json={"text": "budget"}, headers=a)
    assert len(h.client.get("/v1/coach/memory", headers=a).json()["items"]) == 1
    assert "stored_memory" not in h.ai.requests[-2].input[0]["content"]
