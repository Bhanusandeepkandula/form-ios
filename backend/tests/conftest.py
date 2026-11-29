"""Shared fixtures. No test touches the network: OpenAI, Apple and FDC are all fakes or mock transports."""
from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any, Callable

import httpx
import pytest
from fastapi.testclient import TestClient

from app.ai.client import AIError, AIRequest, ImageResult, ResponseDone, TextDelta, Usage
from app.config import REPO_DIR, Settings
from app.db import Database
from app.main import build_services, create_app
from app.ratelimit import MemoryRateLimiter
from app.security.apple import AppleIdentity
from app.errors import Unauthorized
from app.services.fdc import FdcClient
from app.services.storage import LocalStorage

FIXTURES = Path(__file__).parent / "fixtures"


class FakeApple:
    """Accepts tokens shaped 'apple-ok-<sub>-padding-padding'."""

    def verify(self, identity_token: str, *, nonce: str | None = None) -> AppleIdentity:
        if not identity_token.startswith("apple-ok-"):
            raise Unauthorized("The Apple identity token is not valid.", code="invalid_apple_token")
        return AppleIdentity(sub=identity_token.split("-")[2], email=None, email_verified=False, is_private_email=True)


Turn = list[Any] | Callable[[AIRequest], list[Any]] | Exception


def text_turn(text: str, usage: Usage | None = None) -> list[Any]:
    words = text.split(" ")
    deltas = [TextDelta(w + (" " if i < len(words) - 1 else "")) for i, w in enumerate(words)]
    return deltas + [ResponseDone(output_items=[{"type": "message", "role": "assistant", "content": text}], output_text=text,
                                  usage=usage or Usage(input_tokens=1000, output_tokens=200), model="fake")]


def tool_turn(*calls: tuple[str, dict], usage: Usage | None = None) -> list[Any]:
    items = [{"type": "function_call", "call_id": f"call_{i}", "name": n, "arguments": json.dumps(a)} for i, (n, a) in enumerate(calls)]
    return [ResponseDone(output_items=items, output_text="", usage=usage or Usage(input_tokens=1200, output_tokens=80), model="fake")]


def json_turn(obj: Any | str, usage: Usage | None = None) -> ResponseDone:
    text = obj if isinstance(obj, str) else json.dumps(obj)
    return ResponseDone(output_items=[], output_text=text, usage=usage or Usage(input_tokens=2000, output_tokens=300), model="fake")


class FakeAI:
    """Scripted stand-in for OpenAIResponsesClient. Records every request."""

    def __init__(self):
        self.stream_turns: list[Turn] = []
        self.create_turns: list[ResponseDone | Exception] = []
        self.image_turns: list[ImageResult | Exception] = []
        self.requests: list[AIRequest] = []
        self.image_requests: list[dict] = []

    def stream(self, request: AIRequest):
        self.requests.append(request)
        if not self.stream_turns:
            raise AssertionError("FakeAI.stream called with no scripted turn")
        turn = self.stream_turns.pop(0)
        if isinstance(turn, Exception):
            raise turn
        events = turn(request) if callable(turn) else turn
        for ev in events:
            if isinstance(ev, Exception):
                raise ev
            yield ev

    def create(self, request: AIRequest) -> ResponseDone:
        self.requests.append(request)
        if not self.create_turns:
            raise AssertionError("FakeAI.create called with no scripted turn")
        t = self.create_turns.pop(0)
        if isinstance(t, Exception):
            raise t
        return t

    def generate_image(self, *, model: str, prompt: str, size: str, quality: str) -> ImageResult:
        self.image_requests.append({"model": model, "prompt": prompt, "size": size, "quality": quality})
        if not self.image_turns:
            return ImageResult(b"RIFF\x00\x00\x00\x00WEBPfakeimage", "image/webp", Usage(images=1))
        t = self.image_turns.pop(0)
        if isinstance(t, Exception):
            raise t
        return t


def fdc_transport(calls: list[httpx.Request], *, status: int = 200) -> httpx.MockTransport:
    search = json.loads((FIXTURES / "fdc_search_sr_legacy.json").read_text())
    food = json.loads((FIXTURES / "fdc_food_foundation_synthetic.json").read_text())

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        if status != 200:
            return httpx.Response(status, json={"error": "rate limited"})
        if request.url.path.endswith("/foods/search"):
            return httpx.Response(200, json=search)
        if request.url.path.endswith(f"/food/{food['fdcId']}"):
            return httpx.Response(200, json=food)
        return httpx.Response(404, json={})

    return httpx.MockTransport(handler)


def make_settings(tmp_path: Path, **overrides) -> Settings:
    base = {
        "ENV": "development",
        # FORM_TEST_DATABASE_URL runs the whole suite on PostgreSQL (tables are dropped and recreated per test).
        "DATABASE_URL": os.environ.get("FORM_TEST_DATABASE_URL") or f"sqlite:///{tmp_path / 'test.db'}",
        "JWT_SECRET": "test-secret-0123456789abcdef0123456789abcdef",
        "PROMPTS_DIR": str(REPO_DIR / "prompts"),
        "FOODS_SEED_PATH": str(REPO_DIR / "contracts" / "foods_seed.json"),
        "STORAGE_LOCAL_DIR": str(tmp_path / "media"),
        "RATE_LIMIT_DEFAULT_PER_MINUTE": 1000,
        "RATE_LIMIT_AI_PER_MINUTE": 1000,
        "RATE_LIMIT_AUTH_PER_MINUTE": 1000,
        "OPENAI_BACKOFF_BASE_SECONDS": 0.0,
        "AI_MONTHLY_BUDGET_USD": 10,
        "LOG_LEVEL": "WARNING",
    }
    base.update(overrides)
    return Settings(_env_file=None, **base)


class Harness:
    def __init__(self, tmp_path: Path, monkeypatch=None, **overrides):
        self.settings = make_settings(tmp_path, **overrides)
        self.ai = FakeAI()
        self.fdc_calls: list[httpx.Request] = []
        self.fdc_status = 200
        db = Database(self.settings.database_url)
        if not db.url.startswith("sqlite"):
            from app.db import Base

            Base.metadata.drop_all(db.engine)
        db.create_all()
        self._db = db
        self.svc = build_services(
            self.settings, db=db, apple=FakeApple(), ai=self.ai,
            fdc=FdcClient(base_url="https://fdc.test/fdc/v1", api_key="test-fdc-key",
                          transport=httpx.MockTransport(self._fdc)),
            limiter=MemoryRateLimiter(),
            storage=LocalStorage(str(tmp_path / "media"), base_url="http://testserver", secret=b"media-secret"),
        )
        self.app = create_app(self.settings, self.svc)
        self.client = TestClient(self.app)
        self.client.__enter__()

    def _fdc(self, request: httpx.Request) -> httpx.Response:
        return fdc_transport(self.fdc_calls, status=self.fdc_status).handler(request)

    def close(self):
        self.client.__exit__(None, None, None)
        self._db.engine.dispose()

    def login(self, handle: str) -> dict[str, str]:
        r = self.client.post("/v1/auth/dev", json={"handle": handle})
        assert r.status_code == 200, r.text
        return {"Authorization": f"Bearer {r.json()['access_token']}"}

    def user_id(self, headers: dict[str, str]) -> str:
        from app.security.tokens import decode_access_token

        return decode_access_token(self.settings, headers["Authorization"].split()[1])

    def grant(self, headers: dict[str, str], *kinds: str) -> None:
        for k in kinds:
            r = self.client.put(f"/v1/consents/{k}", json={"granted": True}, headers=headers)
            assert r.status_code == 200, r.text

    def db(self):
        return self.svc.db.session()


@pytest.fixture
def h(tmp_path, monkeypatch):
    harness = Harness(tmp_path, monkeypatch)
    yield harness
    harness.close()


@pytest.fixture
def make_harness(tmp_path):
    made = []

    def _make(**overrides):
        sub = tmp_path / f"h{len(made)}"
        sub.mkdir()
        hh = Harness(sub, **overrides)
        made.append(hh)
        return hh

    yield _make
    for hh in made:
        hh.close()


def parse_sse(body: str) -> list[tuple[str, dict]]:
    events = []
    for block in body.strip().split("\n\n"):
        name, data = None, None
        for line in block.splitlines():
            if line.startswith("event: "):
                name = line[7:]
            elif line.startswith("data: "):
                data = json.loads(line[6:])
        if name:
            events.append((name, data))
    return events


__all__ = ["FakeAI", "Harness", "text_turn", "tool_turn", "json_turn", "parse_sse", "AIError", "Usage", "ImageResult"]
