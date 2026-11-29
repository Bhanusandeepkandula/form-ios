"""Spending caps, rate limits, idempotency and request size limits."""
from app.ai.budget import DEFAULT_PRICES, price_for, record_usage
from app.ai.client import Usage
from app.models import AiModelPrice, Recipe
from app.ratelimit import MemoryRateLimiter
from conftest import text_turn


def _user(h, handle):
    headers = h.login(handle)
    h.grant(headers, "ai_processing")
    return headers


def test_cost_from_price_table(h):
    with h.db() as db:
        p = price_for(db, "gpt-6.2-sol")
        i, c, o, _ = DEFAULT_PRICES["gpt-6.2-sol"]
        cost = p.cost(Usage(input_tokens=1_000_000, cached_input_tokens=200_000, output_tokens=100_000))
        assert abs(cost - (0.8 * i + 0.2 * c + 0.1 * o)) < 1e-9
        db.get(AiModelPrice, "gpt-6.2-sol").output_usd_per_mtok = 99.0
        db.commit()
        assert price_for(db, "gpt-6.2-sol").output == 99.0
        unknown = price_for(db, "some-new-model")
        assert unknown.output == 99.0  # unknown models pay the highest configured rate


def test_user_cap_blocks_before_any_ai_call(make_harness):
    hh = make_harness(AI_USER_MONTHLY_BUDGET_USD=1.0, AI_MONTHLY_BUDGET_USD=100)
    a = _user(hh, "spender")
    with hh.db() as db:
        record_usage(db, user_id=hh.user_id(a), feature="coach", model="gpt-6.2-sol", usage=Usage(output_tokens=66_700))  # just over 1.00
    r = hh.client.post("/v1/coach/messages", json={"text": "hi"}, headers=a)
    assert r.status_code == 429 and r.json()["error"]["code"] == "ai_budget_exceeded"
    assert r.json()["error"]["details"]["scope"] == "user"
    assert hh.ai.requests == []
    # another user still has allowance
    b = _user(hh, "saver")
    hh.ai.stream_turns.append(text_turn("ok"))
    assert hh.client.post("/v1/coach/messages", json={"text": "hi"}, headers=b).status_code == 200


def test_global_cap_blocks_everyone(make_harness):
    hh = make_harness(AI_MONTHLY_BUDGET_USD=2.0)
    a, b = _user(hh, "glob1"), _user(hh, "glob2")
    with hh.db() as db:
        record_usage(db, user_id=hh.user_id(a), feature="coach", model="gpt-6.2-sol", usage=Usage(output_tokens=134_000))  # 2.01, over the cap
    r = hh.client.post("/v1/coach/messages", json={"text": "hi"}, headers=b)
    assert r.status_code == 429 and r.json()["error"]["details"]["scope"] == "global"
    scan = hh.client.post("/v1/meals/scan", files={"image": ("m.jpg", b"\xff\xd8\xff" + b"0" * 500, "image/jpeg")}, headers=b)
    assert scan.status_code == 429


def test_ai_rate_limit(make_harness):
    hh = make_harness(RATE_LIMIT_AI_PER_MINUTE=2)
    a = _user(hh, "fast")
    hh.ai.stream_turns += [text_turn("one"), text_turn("two")]
    assert hh.client.post("/v1/coach/messages", json={"text": "1"}, headers=a).status_code == 200
    assert hh.client.post("/v1/coach/messages", json={"text": "2"}, headers=a).status_code == 200
    r = hh.client.post("/v1/coach/messages", json={"text": "3"}, headers=a)
    assert r.status_code == 429 and r.json()["error"]["code"] == "rate_limited" and int(r.headers["Retry-After"]) >= 1
    # non-AI routes still work for this user
    assert hh.client.get("/v1/profile", headers=a).status_code == 200


def test_memory_rate_limiter_window():
    now = [1000.0]
    rl = MemoryRateLimiter(clock=lambda: now[0])
    assert all(rl.hit("k", 3, 60).allowed for _ in range(3))
    assert not rl.hit("k", 3, 60).allowed
    assert rl.hit("other", 3, 60).allowed
    now[0] += 60
    assert rl.hit("k", 3, 60).allowed


def test_idempotent_recipe_create(h):
    a = h.login("idem")
    body = {"name": "Andhra chicken curry", "servings": 4}
    r1 = h.client.post("/v1/recipes", json=body, headers={**a, "Idempotency-Key": "recipe-key-0001"})
    r2 = h.client.post("/v1/recipes", json=body, headers={**a, "Idempotency-Key": "recipe-key-0001"})
    assert r1.status_code == r2.status_code == 201 and r1.json()["id"] == r2.json()["id"]
    assert r2.headers.get("Idempotent-Replayed") == "true"
    with h.db() as db:
        assert db.query(Recipe).count() == 1
    clash = h.client.post("/v1/recipes", json={"name": "Different"}, headers={**a, "Idempotency-Key": "recipe-key-0001"})
    assert clash.status_code == 422 and clash.json()["error"]["code"] == "idempotency_key_reused"
    # keys are per user
    b = h.login("idem2")
    other = h.client.post("/v1/recipes", json=body, headers={**b, "Idempotency-Key": "recipe-key-0001"})
    assert other.status_code == 201 and other.json()["id"] != r1.json()["id"]
    assert h.client.post("/v1/recipes", json=body, headers={**a, "Idempotency-Key": "x"}).status_code == 422


def test_idempotent_coach_message_replays_without_ai(h):
    a = _user(h, "idemcoach")
    h.ai.stream_turns.append(text_turn("Only once."))
    hdr = {**a, "Idempotency-Key": "coach-msg-0001"}
    h.client.post("/v1/coach/messages", json={"text": "hello"}, headers=hdr)
    second = h.client.post("/v1/coach/messages", json={"text": "hello"}, headers=hdr)
    assert len(h.ai.requests) == 1
    assert second.headers.get("Idempotent-Replayed") == "true" and "Only once." in second.text
    js = h.client.post("/v1/coach/messages", json={"text": "hello"}, headers={**hdr, "Accept": "application/json"})
    assert js.json()["text"] == "Only once."


def test_request_size_limits(make_harness):
    hh = make_harness(MAX_JSON_BODY_BYTES=2000, MAX_UPLOAD_BYTES=5000)
    a = _user(hh, "big")
    r = hh.client.post("/v1/recipes", content=b'{"name": "' + b"x" * 5000 + b'"}', headers={**a, "Content-Type": "application/json"})
    assert r.status_code == 413 and r.json()["error"]["code"] == "payload_too_large"
    img = hh.client.post("/v1/meals/scan", files={"image": ("m.jpg", b"\xff\xd8\xff" + b"0" * 6000, "image/jpeg")}, headers=a)
    assert img.status_code == 413


def test_validation_envelope(h):
    a = h.login("valid")
    r = h.client.patch("/v1/profile", json={"age_years": 5, "unknown_field": 1}, headers=a)
    assert r.status_code == 422
    err = r.json()["error"]
    assert err["code"] == "validation_error" and {tuple(d["loc"])[-1] for d in err["details"]} >= {"age_years", "unknown_field"}
    nf = h.client.get("/v1/nope", headers=a)
    assert nf.status_code == 404 and nf.json()["error"]["code"] == "not_found"
