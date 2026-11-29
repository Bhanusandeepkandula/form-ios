"""Export and account deletion cascade."""
from datetime import date, timedelta

from sqlalchemy import func, select

from app.models import USER_OWNED_MODELS, AiUsage, AuditEvent, User
from conftest import text_turn, tool_turn


def test_export_and_delete_cascade(h):
    a, b = h.login("leaving"), h.login("staying")
    h.grant(a, "ai_processing", "health_sync", "ai_health_sharing")
    h.client.patch("/v1/profile", json={"weight_kg": 150, "allergies": ["peanut"]}, headers=a)
    h.client.put(f"/v1/health/daily/{date.today().isoformat()}", json={"weight_kg": 150}, headers=a)
    h.client.post("/v1/coach/memory", json={"category": "goal", "value": "walk daily"}, headers=a)
    recipe = h.client.post("/v1/recipes", json={"name": "Moong dal", "ingredients": [{"name": "moong", "grams": 100, "state": "raw",
                                                                                    "food_key": "moong_dal_raw"}]},
                           headers={**a, "Idempotency-Key": "del-test-0001"}).json()
    meal = {"name": "Idli sambar", "items": [{"name": "idli", "grams": 150}], "notes": None}
    h.ai.stream_turns += [tool_turn(("propose_meal_replacement", {"date": (date.today() + timedelta(days=1)).isoformat(), "meal_slot": "breakfast",
                                                                  "new_meal": meal, "reason": "variety"})), text_turn("Proposed.")]
    h.client.post("/v1/coach/messages", json={"text": "breakfast idea"}, headers=a)
    h.client.post(f"/v1/recipes/{recipe['id']}/image", json={"variant": "thumbnail"}, headers=a)
    h.client.put("/v1/plans/pantry", json={"base_revision": 0, "data": {"items": {"rice": "2 kg"}}}, headers=a)
    h.client.post("/v1/coach/memory", json={"category": "goal", "value": "b's memory"}, headers=b)

    export = h.client.post("/v1/data/export", headers=a)
    assert export.status_code == 200 and "attachment" in export.headers["content-disposition"]
    data = export.json()
    assert data["profile"][0]["allergies"] == ["peanut"] and len(data["messages"]) == 2 and len(data["proposals"]) == 1
    assert data["memories"][0]["value"] == "walk daily" and data["image_jobs"] and data["daily_summaries"]

    uid = h.user_id(a)
    with h.db() as db:
        assert db.scalar(select(func.count()).select_from(AiUsage).where(AiUsage.user_id == uid)) >= 2
    assert h.client.delete("/v1/account", headers=a).status_code == 422  # needs confirm
    assert h.client.delete("/v1/account?confirm=true", headers=a).status_code == 204
    with h.db() as db:
        assert db.get(User, uid) is None
        for model in USER_OWNED_MODELS:
            assert db.scalar(select(func.count()).select_from(model).where(model.user_id == uid)) == 0, model.__name__
        # spend stays on the ledger without the user, so the global cap is still correct
        assert db.scalar(select(func.count()).select_from(AiUsage).where(AiUsage.user_id.is_(None))) >= 2
        assert db.query(AuditEvent).filter_by(action="account.deleted", user_id=None).count() == 1
    assert h.client.get("/v1/profile", headers=a).status_code == 401
    assert len(h.client.get("/v1/coach/memory", headers=b).json()["items"]) == 1
    assert not list((h.svc.storage.root / "images").rglob("*.webp"))  # unshared image removed
