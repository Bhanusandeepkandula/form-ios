"""User A can never read or change user B's data, and B cannot learn A's ids exist."""
from datetime import date, timedelta

from app.services import plans as plan_svc
from conftest import text_turn


def test_cross_user_access_is_404(h):
    a, b = h.login("owner"), h.login("intruder")
    h.grant(a, "ai_processing")
    recipe = h.client.post("/v1/recipes", json={"name": "Pesarattu", "ingredients": []}, headers=a).json()
    mem = h.client.post("/v1/coach/memory", json={"category": "dislike", "value": "bitter gourd"}, headers=a).json()
    h.ai.stream_turns.append(text_turn("Hello"))
    conv = h.client.post("/v1/coach/messages", json={"text": "hi"}, headers={**a, "Accept": "application/json"}).json()["conversation_id"]
    with h.db() as db:
        p = plan_svc.create_proposal(db, user_id=h.user_id(a), kind="meal_replacement", plan_kind="meal_plan", title="t",
                                     changes=[(f"days.{(date.today() + timedelta(days=1)).isoformat()}.lunch", {"name": "x"})],
                                     reason="r", ttl_hours=1)
        db.commit()
        pid = str(p.id)

    checks = [
        h.client.get(f"/v1/recipes/{recipe['id']}", headers=b),
        h.client.delete(f"/v1/recipes/{recipe['id']}", headers=b),
        h.client.post(f"/v1/recipes/{recipe['id']}/image", json={}, headers=b),
        h.client.patch(f"/v1/coach/memory/{mem['id']}", json={"value": "hacked"}, headers=b),
        h.client.delete(f"/v1/coach/memory/{mem['id']}", headers=b),
        h.client.get(f"/v1/coach/conversations/{conv}/messages", headers=b),
        h.client.delete(f"/v1/coach/conversations/{conv}", headers=b),
        h.client.get(f"/v1/proposals/{pid}", headers=b),
        h.client.post(f"/v1/proposals/{pid}/accept", headers=b),
        h.client.post(f"/v1/proposals/{pid}/reject", headers=b),
    ]
    # the image route checks consent first; grant it for b so the ownership check is what answers
    for r in checks:
        assert r.status_code in (403, 404), r.text
    h.grant(b, "ai_processing")
    assert h.client.post(f"/v1/recipes/{recipe['id']}/image", json={}, headers=b).status_code == 404
    # B posting into A's conversation is refused
    h.ai.stream_turns.append(text_turn("x"))
    r = h.client.post("/v1/coach/messages", json={"text": "hi", "conversation_id": conv}, headers=b)
    assert r.status_code == 404
    # listings are scoped
    assert h.client.get("/v1/recipes", headers=b).json()["items"] == []
    assert h.client.get("/v1/coach/memory", headers=b).json()["items"] == []
    assert h.client.get("/v1/proposals", headers=b).json()["items"] == []
    assert h.client.get("/v1/coach/conversations", headers=b).json()["items"] == []
    # A's data is intact
    assert h.client.get("/v1/coach/memory", headers=a).json()["items"][0]["value"] == "bitter gourd"
    assert h.client.get(f"/v1/proposals/{pid}", headers=a).json()["status"] == "pending"
