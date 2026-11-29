"""Coach streaming, tools, proposals over SSE, failures and routing."""
from datetime import date, timedelta

from app.ai.client import AIError, Usage
from conftest import parse_sse, text_turn, tool_turn

TOMORROW = (date.today() + timedelta(days=1)).isoformat()


def _setup(h, handle="ana", *consents):
    headers = h.login(handle)
    h.grant(headers, "ai_processing", *consents)
    return headers


def test_requires_ai_consent(h):
    headers = h.login("noconsent")
    r = h.client.post("/v1/coach/messages", json={"text": "hi"}, headers=headers)
    assert r.status_code == 403 and r.json()["error"]["code"] == "consent_required"
    assert h.ai.requests == []


def test_ai_not_configured_is_clean_503(make_harness):
    hh = make_harness()
    hh.svc.ai = None
    headers = _setup(hh)
    r = hh.client.post("/v1/coach/messages", json={"text": "hi"}, headers=headers)
    assert r.status_code == 503 and r.json()["error"]["code"] == "ai_not_configured"
    # logging and calculations keep working without AI
    n = hh.client.post("/v1/recipes/nutrition", json={"ingredients": [{"name": "egg", "grams": 100, "state": "raw", "food_key": "egg_whole_raw"}]},
                       headers=headers)
    assert n.status_code == 200


def test_stream_event_sequence_and_persistence(h):
    headers = _setup(h)
    h.ai.stream_turns.append(text_turn("Protein first, then rice."))
    r = h.client.post("/v1/coach/messages", json={"text": "What should I eat?"}, headers=headers)
    assert r.status_code == 200 and r.headers["content-type"].startswith("text/event-stream")
    events = parse_sse(r.text)
    names = [n for n, _ in events]
    assert names[0] == "conversation" and names[-1] == "message.completed"
    assert "".join(d["text"] for n, d in events if n == "text.delta") == "Protein first, then rice."
    done = events[-1][1]
    assert done["usage"]["model_calls"] == 1 and done["usage"]["cost_usd"] > 0
    conv = events[0][1]["conversation_id"]
    msgs = h.client.get(f"/v1/coach/conversations/{conv}/messages", headers=headers).json()["items"]
    assert [m["role"] for m in msgs] == ["user", "assistant"]
    assert msgs[1]["content"] == "Protein first, then rice." and msgs[1]["status"] == "complete"
    assert msgs[1]["prompt_version"].startswith("coach-")
    req = h.ai.requests[0]
    assert req.model == h.settings.openai_coach_model and "You are FORM" in req.instructions
    assert any(t["name"] == "propose_meal_replacement" and t["strict"] for t in req.tools)


def test_tool_round_creates_proposal_not_mutation(h):
    headers = _setup(h)
    meal = {"name": "Egg bhurji with roti", "items": [{"name": "eggs", "grams": 150}, {"name": "roti", "grams": 80}], "notes": None}
    h.ai.stream_turns += [
        tool_turn(("get_nutrition_targets", {}), ("propose_meal_replacement",
                  {"date": TOMORROW, "meal_slot": "dinner", "new_meal": meal, "reason": "More protein after a light lunch."})),
        text_turn("I proposed egg bhurji for dinner. Accept it if it suits you."),
    ]
    r = h.client.post("/v1/coach/messages", json={"text": "Swap dinner tomorrow"}, headers=headers)
    events = parse_sse(r.text)
    names = [n for n, _ in events]
    assert names.count("tool.started") == 2 and names.count("tool.completed") == 2
    prop = next(d for n, d in events if n == "proposal.created")["proposal"]
    assert prop["status"] == "pending" and prop["kind"] == "meal_replacement" and prop["base_revision"] == 0
    assert prop["changes"][0] == {"path": f"days.{TOMORROW}.dinner", "previous": None, "new": {**meal, "provenance": "planned"}}
    # the plan is untouched until accepted
    untouched = h.client.get("/v1/plans/meal_plan", headers=headers).json()
    assert untouched["revision"] == 0 and untouched["data"] == {}
    # second model call got the tool outputs back
    second = h.ai.requests[1].input
    outputs = [i for i in second if i.get("type") == "function_call_output"]
    assert len(outputs) == 2 and "pending_user_approval" in outputs[1]["output"]
    acc = h.client.post(f"/v1/proposals/{prop['id']}/accept", headers=headers)
    assert acc.status_code == 200
    plan = h.client.get("/v1/plans/meal_plan", headers=headers).json()
    assert plan["revision"] == 1 and plan["data"]["days"][TOMORROW]["dinner"]["name"] == "Egg bhurji with roti"


def test_allergy_conflict_blocks_proposal(h):
    headers = _setup(h)
    h.client.patch("/v1/profile", json={"allergies": ["peanut"]}, headers=headers)
    meal = {"name": "Peanut chikki snack", "items": [{"name": "peanut chikki", "grams": 40}], "notes": None}
    h.ai.stream_turns += [tool_turn(("propose_meal_replacement", {"date": TOMORROW, "meal_slot": "snack", "new_meal": meal, "reason": "snack"})),
                          text_turn("That conflicts with your allergy.")]
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "snack idea"}, headers=headers).text)
    done = next(d for n, d in events if n == "tool.completed")
    assert done["ok"] is False and done["error_code"] == "allergy_conflict"
    assert not any(n == "proposal.created" for n, _ in events)


def test_missed_workout_is_never_doubled(h):
    headers = _setup(h)
    h.client.put("/v1/plans/workout_plan", json={"base_revision": 0, "data": {"days": {TOMORROW: {"title": "Upper", "intensity": "light"}}}},
                 headers=headers)
    session = {"title": "Upper again", "duration_min": 40, "intensity": "light", "exercises": []}
    h.ai.stream_turns += [tool_turn(("propose_workout_adjustment", {"date": TOMORROW, "change": "reschedule", "session": session, "reason": "missed"})),
                          text_turn("Let us not stack sessions.")]
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "I missed today"}, headers=headers).text)
    assert next(d for n, d in events if n == "tool.completed")["error_code"] == "would_double_session"


def test_ai_failure_mid_stream_degrades(h):
    headers = _setup(h)
    h.ai.stream_turns.append(text_turn("Partial")[:1] + [AIError("boom", retryable=False, code="ai_upstream_error")])
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "hello"}, headers=headers).text)
    assert events[-1][0] == "error" and events[-1][1]["code"] == "ai_upstream_error"
    conv = events[0][1]["conversation_id"]
    msgs = h.client.get(f"/v1/coach/conversations/{conv}/messages", headers=headers).json()["items"]
    assert msgs[1]["status"] == "error" and msgs[1]["content"] == "Partial"


def test_transient_error_retried_before_streaming(h):
    headers = _setup(h)
    h.ai.stream_turns += [AIError("timeout", retryable=True, code="ai_timeout"), text_turn("Recovered.")]
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "hello"}, headers=headers).text)
    assert events[-1][0] == "message.completed" and len(h.ai.requests) == 2


def test_json_mode_and_tool_rounds_capped(h):
    headers = _setup(h)
    h.settings.coach_max_tool_rounds = 2
    h.ai.stream_turns += [tool_turn(("get_nutrition_targets", {})), tool_turn(("get_nutrition_targets", {}))]
    r = h.client.post("/v1/coach/messages", json={"text": "loop"}, headers={**headers, "Accept": "application/json"})
    assert r.status_code == 200
    body = r.json()
    assert body["text"].startswith("I could not finish")  # model never answered in text
    assert h.ai.requests[-1].tool_choice == "none"


def test_cheap_model_near_cap_and_deep_routing(h):
    headers = _setup(h)
    from app.ai.budget import record_usage
    with h.db() as db:
        record_usage(db, user_id=h.user_id(headers), feature="coach", model="gpt-6.2-sol", usage=Usage(output_tokens=550_000))
    h.ai.stream_turns.append(text_turn("ok"))
    h.client.post("/v1/coach/messages", json={"text": "hi"}, headers=headers)
    assert h.ai.requests[-1].model == h.settings.openai_cheap_model


def test_deep_uses_reasoning_model(h):
    headers = _setup(h)
    h.ai.stream_turns.append(text_turn("ok"))
    h.client.post("/v1/coach/messages", json={"text": "plan my month", "deep": True}, headers=headers)
    assert h.ai.requests[-1].model == h.settings.openai_reasoning_model
