from datetime import date, timedelta

from app.db import utcnow
from app.models import PlanChangeProposal
from app.services import plans as plan_svc

DAY = (date.today() + timedelta(days=2)).isoformat()


def _proposal(h, headers, path=f"days.{DAY}.lunch", new=None, ttl=48):
    with h.db() as db:
        p = plan_svc.create_proposal(db, user_id=h.user_id(headers), kind="meal_replacement", plan_kind="meal_plan",
                                     title="Swap lunch", changes=[(path, new or {"name": "Chicken pulao"})], reason="test", ttl_hours=ttl)
        db.commit()
        return str(p.id)


def test_accept_applies_and_records_revision(h):
    a = h.login("usr1")
    pid = _proposal(h, a)
    r = h.client.post(f"/v1/proposals/{pid}/accept", headers=a)
    assert r.status_code == 200
    body = r.json()
    assert body["proposal"]["status"] == "accepted" and body["proposal"]["result_revision"] == 1
    assert body["plan"]["data"]["days"][DAY]["lunch"] == {"name": "Chicken pulao"}
    revs = h.client.get("/v1/plans/meal_plan/revisions", headers=a).json()["items"]
    assert revs[0]["source"] == "proposal" and revs[0]["proposal_id"] == pid
    again = h.client.post(f"/v1/proposals/{pid}/accept", headers=a)
    assert again.status_code == 409 and again.json()["error"]["code"] == "proposal_not_pending"


def test_reject(h):
    a = h.login("usr2")
    pid = _proposal(h, a)
    r = h.client.post(f"/v1/proposals/{pid}/reject", headers=a)
    assert r.status_code == 200 and r.json()["proposal"]["status"] == "rejected"
    assert h.client.get("/v1/plans/meal_plan", headers=a).json()["data"] == {}
    assert h.client.post(f"/v1/proposals/{pid}/accept", headers=a).status_code == 409


def test_expired_proposal_cannot_be_accepted(h):
    a = h.login("usr3")
    pid = _proposal(h, a)
    with h.db() as db:
        p = db.get(PlanChangeProposal, __import__("uuid").UUID(pid))
        p.expires_at = utcnow() - timedelta(minutes=1)
        db.commit()
    r = h.client.post(f"/v1/proposals/{pid}/accept", headers=a)
    assert r.status_code == 410 and r.json()["error"]["code"] == "proposal_expired"
    listed = h.client.get("/v1/proposals?status=expired", headers=a).json()["items"]
    assert [x["id"] for x in listed] == [pid]
    assert h.client.get("/v1/plans/meal_plan", headers=a).json()["data"] == {}


def test_stale_revision_rejected(h):
    a = h.login("usr4")
    pid = _proposal(h, a)
    # the device syncs a new plan after the proposal was made
    put = h.client.put("/v1/plans/meal_plan", json={"base_revision": 0, "data": {"days": {DAY: {"lunch": {"name": "Curd rice"}}}}}, headers=a)
    assert put.status_code == 200 and put.json()["revision"] == 1
    r = h.client.post(f"/v1/proposals/{pid}/accept", headers=a)
    assert r.status_code == 409 and r.json()["error"]["code"] == "stale_revision"
    assert r.json()["error"]["details"] == {"base_revision": 0, "current_revision": 1}
    assert h.client.get(f"/v1/proposals/{pid}", headers=a).json()["status"] == "stale"
    assert h.client.get("/v1/plans/meal_plan", headers=a).json()["data"]["days"][DAY]["lunch"]["name"] == "Curd rice"


def test_plan_put_conflict(h):
    a = h.login("usr5")
    assert h.client.put("/v1/plans/schedule", json={"base_revision": 0, "data": {"x": 1}}, headers=a).status_code == 200
    r = h.client.put("/v1/plans/schedule", json={"base_revision": 0, "data": {"x": 2}}, headers=a)
    assert r.status_code == 409 and r.json()["error"]["details"]["current_revision"] == 1


def test_pagination_of_proposals(h):
    a = h.login("usr6")
    ids = [_proposal(h, a, path=f"days.{DAY}.p{i}") for i in range(5)]
    page1 = h.client.get("/v1/proposals?limit=2", headers=a).json()
    page2 = h.client.get(f"/v1/proposals?limit=2&cursor={page1['next_cursor']}", headers=a).json()
    page3 = h.client.get(f"/v1/proposals?limit=2&cursor={page2['next_cursor']}", headers=a).json()
    got = [x["id"] for x in page1["items"] + page2["items"] + page3["items"]]
    assert sorted(got) == sorted(ids) and len(set(got)) == 5 and page3["next_cursor"] is None
    bad = h.client.get("/v1/proposals?cursor=garbage", headers=a)
    assert bad.status_code == 422 and bad.json()["error"]["code"] == "invalid_cursor"
