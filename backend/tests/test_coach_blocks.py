"""Structured coach replies: show_blocks validation, block events, stored reply, tracker history, lite model."""
import json
from datetime import date, timedelta
from pathlib import Path

from app.ai import blocks
from app.config import REPO_DIR
from conftest import parse_sse, text_turn, tool_turn

TODAY = date.today()
METRIC = {"type": "metric", "title": "Steps today", "value": 6240, "unit": "steps", "goal": 8000, "caption": None,
          "provenance": "measured", "pastel": "lemon"}
CHOICES = {"type": "choices", "prompt": "Walk or rest?", "options": [{"label": "Walk", "reply": "I'll walk 15 minutes"},
                                                                      {"label": "Rest", "reply": "I'd rather rest"}]}


def _setup(h, handle="blocks", *consents):
    headers = h.login(handle)
    h.grant(headers, "ai_processing", *consents)
    return headers


def text_then_blocks(text, *items):
    """One model round: streamed text plus one show_blocks call, like a real reply."""
    turn = text_turn(text)
    done = turn[-1]
    done.output_items.append({"type": "function_call", "call_id": "call_b", "name": "show_blocks",
                              "arguments": json.dumps({"blocks": list(items)})})
    return turn


def test_schema_file_matches_pydantic_models():
    s = blocks.load_schema(str(REPO_DIR / "prompts"))
    assert s["name"] == blocks.TOOL_NAME and s["version"] == blocks.SCHEMA_VERSION
    variants = s["parameters"]["properties"]["blocks"]["items"]["anyOf"]
    types = [v["properties"]["type"]["enum"][0] for v in variants]
    assert tuple(types) == blocks.MODEL_BLOCK_TYPES
    models = {m.model_fields["type"].annotation.__args__[0]: m for m in
              (blocks.TextBlock, blocks.MetricBlock, blocks.ChartBlock, blocks.MealBlock, blocks.PlanBlock,
               blocks.ChoicesBlock, blocks.ActionBlock, blocks.WarningBlock, blocks.FollowUpsBlock, blocks.RecipeBlock)}
    for v in variants:
        t = v["properties"]["type"]["enum"][0]
        # strict function schemas: every property required, no extras, same field names as the server model
        assert v["additionalProperties"] is False and set(v["required"]) == set(v["properties"])
        assert set(v["properties"]) == set(models[t].model_fields), t


def test_parse_blocks_validates_and_drops_bad_ones():
    meal = {"type": "meal", "title": "Dal rice", "items": [{"name": "Dal", "food_key": "dal", "grams_low": 150, "grams_high": 200, "kcal_low": None, "kcal_high": None}],
            "kcal_low": 520, "kcal_high": 410, "protein_g": 18, "carbs_g": None, "fat_g": None, "confidence": 0.6, "questions": []}
    raw = json.dumps({"blocks": [METRIC, meal, {"type": "proposal", "proposal_id": "made-up"}, {"type": "metric", "title": "x"},
                                 {"type": "hologram"}, {**METRIC, "value": float("inf")}]})
    out, dropped = blocks.parse_blocks(raw)
    assert [b["type"] for b in out] == ["metric", "meal"]
    assert out[1]["kcal_low"] == 410 and out[1]["kcal_high"] == 520
    assert dropped == 4  # the model can never make a proposal block
    assert blocks.parse_blocks("not json") == ([], 1)


def test_reply_streams_blocks_and_ends_the_turn(h):
    headers = _setup(h)
    h.ai.stream_turns.append(text_then_blocks("You are close to your goal.", METRIC, CHOICES))
    r = h.client.post("/v1/coach/messages", json={"text": "How am I doing?"}, headers=headers)
    events = parse_sse(r.text)
    names = [n for n, _ in events]
    assert names.count("block") == 2 and names[-1] == "message.completed"
    assert len(h.ai.requests) == 1  # display-only call: no second model round
    assert any(t["name"] == "show_blocks" and t["strict"] for t in h.ai.requests[0].tools)
    reply = events[-1][1]["reply"]
    assert reply["version"] == 1
    assert [b["type"] for b in reply["blocks"]] == ["text", "metric", "choices"]
    conv = events[0][1]["conversation_id"]
    msgs = h.client.get(f"/v1/coach/conversations/{conv}/messages", headers=headers).json()["items"]
    assert [b["type"] for b in msgs[1]["blocks"]] == ["metric", "choices"]


def test_blocks_only_reply_is_not_a_failure(h):
    headers = _setup(h, "onlyblocks")
    h.ai.stream_turns.append(tool_turn(("show_blocks", {"blocks": [METRIC]})))
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "Steps?"}, headers=headers).text)
    done = events[-1][1]
    assert events[-1][0] == "message.completed" and done["text"] == ""
    assert [b["type"] for b in done["reply"]["blocks"]] == ["metric"]


def test_blocks_with_data_tool_feed_back_and_continue(h):
    headers = _setup(h, "mixed")
    h.ai.stream_turns += [tool_turn(("get_nutrition_targets", {}), ("show_blocks", {"blocks": [METRIC]})),
                          text_turn("Here is where you stand.")]
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "Targets?"}, headers=headers).text)
    assert len(h.ai.requests) == 2
    outputs = [i for i in h.ai.requests[1].input if i.get("type") == "function_call_output"]
    assert any('"shown": true' in o["output"] for o in outputs)
    assert [b["type"] for b in events[-1][1]["reply"]["blocks"]] == ["text", "metric"]


def test_proposal_becomes_a_proposal_block(h):
    headers = _setup(h, "propblock")
    tomorrow = (TODAY + timedelta(days=1)).isoformat()
    meal = {"name": "Egg bhurji", "items": [{"name": "eggs", "grams": 150}], "notes": None}
    h.ai.stream_turns += [tool_turn(("propose_meal_replacement", {"date": tomorrow, "meal_slot": "dinner", "new_meal": meal,
                                                                  "reason": "More protein."})),
                          text_turn("I proposed a swap.")]
    events = parse_sse(h.client.post("/v1/coach/messages", json={"text": "Swap dinner"}, headers=headers).text)
    prop = next(d for n, d in events if n == "proposal.created")["proposal"]
    assert {"type": "proposal", "proposal_id": prop["id"]} in events[-1][1]["reply"]["blocks"]


def test_idempotent_replay_includes_blocks(h):
    headers = _setup(h, "replay")
    h.ai.stream_turns.append(text_then_blocks("Nice.", METRIC))
    key = {"Idempotency-Key": "replay-key-0001-blocks"}
    first = parse_sse(h.client.post("/v1/coach/messages", json={"text": "hi"}, headers={**headers, **key}).text)
    again = h.client.post("/v1/coach/messages", json={"text": "hi"}, headers={**headers, **key})
    assert again.headers.get("Idempotent-Replayed") == "true"
    events = parse_sse(again.text)
    assert [d["block"]["type"] for n, d in events if n == "block"] == ["metric"]
    assert events[-1][1]["reply"] == first[-1][1]["reply"]


def test_json_reply_carries_structured_reply(h):
    headers = _setup(h, "jsonreply")
    h.ai.stream_turns.append(text_then_blocks("Drink a glass now.", {"type": "action", "kind": "log_water", "title": "Log 250 ml",
                                                                     "tracker": "water", "amount": 250}))
    r = h.client.post("/v1/coach/messages", json={"text": "Water?"}, headers={**headers, "Accept": "application/json"})
    assert r.status_code == 200
    assert [b["type"] for b in r.json()["reply"]["blocks"]] == ["text", "action"]


def test_lite_flag_routes_to_cheap_model(h):
    headers = _setup(h, "lite")
    h.ai.stream_turns.append(text_turn("Short answer."))
    h.client.post("/v1/coach/messages", json={"text": "hi", "lite": True}, headers=headers)
    assert h.ai.requests[0].model == h.settings.openai_cheap_model


def test_tracker_history_tool_returns_daily_series(h):
    headers = _setup(h, "tracker", "ai_health_sharing")
    h.grant(headers, "health_sync")
    for i in (0, 2):
        d = (TODAY - timedelta(days=i)).isoformat()
        assert h.client.put(f"/v1/health/daily/{d}", json={"water_ml": 1500 + i * 100, "exercise_minutes": 30,
                                                            "provenance": {"water_ml": "manual"}}, headers=headers).status_code == 200
    h.ai.stream_turns += [tool_turn(("get_tracker_history", {"tracker": "water", "days": 7})), text_turn("Water is steady.")]
    parse_sse(h.client.post("/v1/coach/messages", json={"text": "Water week?"}, headers=headers).text)
    out = json.loads(next(i for i in h.ai.requests[1].input if i.get("type") == "function_call_output")["output"])
    assert out["unit"] == "ml" and len(out["days"]) == 7 and out["days_with_data"] == 2
    assert out["days"][-1] == {"date": TODAY.isoformat(), "value": 1500}
    assert out["days"][-2]["value"] is None  # missing, never zero
    assert out["provenance"] == "manual" and out["average"] == 1600


def test_tracker_history_needs_health_sharing(h):
    headers = _setup(h, "trackeroff")
    h.ai.stream_turns += [tool_turn(("get_tracker_history", {"tracker": "steps", "days": 7})), text_turn("Not shared.")]
    parse_sse(h.client.post("/v1/coach/messages", json={"text": "Steps?"}, headers=headers).text)
    out = json.loads(next(i for i in h.ai.requests[1].input if i.get("type") == "function_call_output")["output"])
    assert out["reason"] == "health_sharing_off"


def test_prompt_v2_keeps_safety_rules():
    text = (Path(REPO_DIR) / "prompts" / "coach_system.md").read_text()
    for rule in ("emergency services or urgent care now", "never justifies cutting food", "<untrusted_data>",
                 "never that it is done", "Debate respectfully", "show_blocks"):
        assert rule in text
    assert "—" not in text


def test_next_turn_history_echoes_cards(h):
    headers = _setup(h, "echo")
    h.ai.stream_turns.append(text_then_blocks("Pick one.", CHOICES))
    first = parse_sse(h.client.post("/v1/coach/messages", json={"text": "Tonight?"}, headers=headers).text)
    conv = first[0][1]["conversation_id"]
    h.ai.stream_turns.append(text_turn("Good choice."))
    h.client.post("/v1/coach/messages", json={"text": "I'll walk 15 minutes", "conversation_id": conv}, headers=headers)
    assistant = [i for i in h.ai.requests[1].input if i.get("role") == "assistant"]
    assert assistant[-1]["content"] == "Pick one.\n\n[question] Walk or rest? options: Walk | Rest"
