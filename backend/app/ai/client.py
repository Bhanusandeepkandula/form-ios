"""Provider-neutral AI client interface plus the OpenAI implementation (official SDK, Responses API).

The rest of the app only sees AIRequest, TextDelta, ResponseDone and ImageResult, so tests can inject a
scripted fake and no request in the test suite ever touches the network.
"""
from __future__ import annotations

import base64
import logging
import random
import time
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field
from typing import Any, Protocol, TypeVar

log = logging.getLogger("form.ai")


@dataclass
class Usage:
    input_tokens: int = 0
    cached_input_tokens: int = 0
    output_tokens: int = 0
    images: int = 0


@dataclass
class AIRequest:
    model: str
    input: list[dict[str, Any]]
    instructions: str | None = None
    tools: list[dict[str, Any]] | None = None
    tool_choice: str | None = None  # "auto" (default) or "none" to force a text answer
    text_format: dict[str, Any] | None = None  # {"type": "json_schema", "name", "schema", "strict": True}
    max_output_tokens: int = 1200
    safety_identifier: str | None = None
    metadata: dict[str, str] = field(default_factory=dict)


@dataclass
class TextDelta:
    text: str


@dataclass
class ResponseDone:
    output_items: list[dict[str, Any]]
    output_text: str
    usage: Usage
    model: str
    response_id: str | None = None

    @property
    def function_calls(self) -> list[dict[str, Any]]:
        return [i for i in self.output_items if i.get("type") == "function_call"]


@dataclass
class ImageResult:
    data: bytes
    mime_type: str
    usage: Usage


class AIError(Exception):
    def __init__(self, message: str, *, retryable: bool, code: str = "ai_error"):
        super().__init__(message)
        self.retryable = retryable
        self.code = code


class AIClient(Protocol):
    def stream(self, request: AIRequest) -> Iterator[TextDelta | ResponseDone]: ...
    def create(self, request: AIRequest) -> ResponseDone: ...
    def generate_image(self, *, model: str, prompt: str, size: str, quality: str) -> ImageResult: ...


T = TypeVar("T")


def with_retries(fn: Callable[[], T], *, attempts: int, base_delay: float, sleep: Callable[[float], None] = time.sleep) -> T:
    """Exponential backoff with full jitter for retryable AI errors."""
    last: AIError | None = None
    for attempt in range(max(1, attempts)):
        try:
            return fn()
        except AIError as exc:
            last = exc
            if not exc.retryable or attempt == attempts - 1:
                raise
            delay = random.uniform(0, base_delay * (2 ** attempt))
            log.warning("ai call failed, retrying", extra={"code": exc.code, "event": f"retry_{attempt + 1}"})
            sleep(delay)
    assert last is not None
    raise last


def _normalize_output_item(item: dict[str, Any]) -> dict[str, Any]:
    """Shape output items so they can be replayed as input in the next stateless (store=false) turn."""
    kind = item.get("type")
    if kind == "function_call":
        return {"type": "function_call", "call_id": item["call_id"], "name": item["name"], "arguments": item.get("arguments", "{}")}
    if kind == "message":
        text = "".join(c.get("text", "") for c in item.get("content", []) if c.get("type") == "output_text")
        return {"type": "message", "role": "assistant", "content": text}
    return item  # reasoning items keep id + encrypted_content


class OpenAIResponsesClient:
    def __init__(self, *, api_key: str, base_url: str = "", timeout_seconds: float = 60.0,
                 include_encrypted_reasoning: bool = True, http_client: Any = None):
        import openai

        self._openai = openai
        kwargs: dict[str, Any] = {"api_key": api_key, "timeout": timeout_seconds, "max_retries": 0}
        if base_url:
            kwargs["base_url"] = base_url
        if http_client is not None:  # tests pass a mock transport; production uses the SDK default
            kwargs["http_client"] = http_client
        # max_retries=0: one retry policy (with_retries) for every call, so it is testable and not doubled.
        self._client = openai.OpenAI(**kwargs)
        self._include_reasoning = include_encrypted_reasoning

    def _map_error(self, exc: Exception) -> AIError:
        o = self._openai
        if isinstance(exc, (o.APITimeoutError, o.APIConnectionError)):
            return AIError("The AI service did not respond in time.", retryable=True, code="ai_timeout")
        if isinstance(exc, o.RateLimitError):
            return AIError("The AI service is busy.", retryable=True, code="ai_rate_limited")
        if isinstance(exc, o.InternalServerError):
            return AIError("The AI service had an error.", retryable=True, code="ai_upstream_error")
        if isinstance(exc, o.AuthenticationError):
            return AIError("The AI service rejected the server credentials.", retryable=False, code="ai_auth_failed")
        if isinstance(exc, o.APIStatusError):
            return AIError("The AI service refused the request.", retryable=False, code="ai_bad_request")
        return AIError("The AI service failed.", retryable=False, code="ai_error")

    def _kwargs(self, req: AIRequest) -> dict[str, Any]:
        kw: dict[str, Any] = {"model": req.model, "input": req.input, "max_output_tokens": req.max_output_tokens, "store": False}
        if req.instructions:
            kw["instructions"] = req.instructions
        if req.tools:
            kw["tools"] = req.tools
            kw["parallel_tool_calls"] = True
            if req.tool_choice:
                kw["tool_choice"] = req.tool_choice
        if req.text_format:
            kw["text"] = {"format": req.text_format}
        if req.safety_identifier:
            kw["safety_identifier"] = req.safety_identifier
        if req.metadata:
            kw["metadata"] = req.metadata
        if self._include_reasoning:
            kw["include"] = ["reasoning.encrypted_content"]
        return kw

    @staticmethod
    def _done(resp: Any) -> ResponseDone:
        u = getattr(resp, "usage", None)
        usage = Usage()
        if u is not None:
            details = getattr(u, "input_tokens_details", None)
            usage = Usage(input_tokens=u.input_tokens, output_tokens=u.output_tokens,
                          cached_input_tokens=getattr(details, "cached_tokens", 0) if details else 0)
        items = [_normalize_output_item(i.model_dump(mode="json", exclude_none=True, by_alias=True)) for i in resp.output]
        return ResponseDone(output_items=items, output_text=resp.output_text, usage=usage, model=resp.model, response_id=resp.id)

    def create(self, request: AIRequest) -> ResponseDone:
        try:
            resp = self._client.responses.create(**self._kwargs(request))
        except self._openai.OpenAIError as exc:
            raise self._map_error(exc) from exc
        if getattr(resp, "status", "completed") not in ("completed", None):
            raise AIError("The AI response was incomplete.", retryable=False, code="ai_incomplete")
        return self._done(resp)

    def stream(self, request: AIRequest) -> Iterator[TextDelta | ResponseDone]:
        try:
            events = self._client.responses.create(**self._kwargs(request), stream=True)
        except self._openai.OpenAIError as exc:
            raise self._map_error(exc) from exc
        try:
            with events:
                for event in events:
                    etype = getattr(event, "type", "")
                    if etype == "response.output_text.delta":
                        yield TextDelta(event.delta)
                    elif etype == "response.completed":
                        yield self._done(event.response)
                        return
                    elif etype in ("response.failed", "response.incomplete", "error"):
                        raise AIError("The AI response failed.", retryable=False, code="ai_incomplete")
        except self._openai.OpenAIError as exc:
            raise self._map_error(exc) from exc
        raise AIError("The AI stream ended early.", retryable=True, code="ai_stream_ended")

    def generate_image(self, *, model: str, prompt: str, size: str, quality: str) -> ImageResult:
        try:
            resp = self._client.images.generate(model=model, prompt=prompt, size=size, quality=quality, n=1,
                                                output_format="webp", output_compression=85)
        except self._openai.OpenAIError as exc:
            raise self._map_error(exc) from exc
        if not resp.data or not resp.data[0].b64_json:
            raise AIError("The image service returned no image.", retryable=True, code="ai_empty_image")
        u = getattr(resp, "usage", None)
        usage = Usage(images=1, input_tokens=getattr(u, "input_tokens", 0) or 0, output_tokens=getattr(u, "output_tokens", 0) or 0)
        return ImageResult(base64.b64decode(resp.data[0].b64_json), "image/webp", usage)
