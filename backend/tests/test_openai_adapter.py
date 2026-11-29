"""The real OpenAI adapter against the official SDK, with a mock HTTP transport (no network)."""
import json

import httpx2
import pytest

from app.ai.client import AIError, AIRequest, OpenAIResponsesClient, TextDelta

USAGE = {"input_tokens": 120, "input_tokens_details": {"cached_tokens": 20, "cache_write_tokens": 0},
         "output_tokens": 30, "output_tokens_details": {"reasoning_tokens": 0}, "total_tokens": 150}


def _response(output, status="completed"):
    return {"id": "resp_1", "object": "response", "created_at": 1764380000, "model": "gpt-6.2-sol", "status": status,
            "output": output, "usage": USAGE, "parallel_tool_calls": True, "tool_choice": "auto", "tools": [],
            "temperature": 1.0, "top_p": 1.0, "metadata": {}, "error": None, "incomplete_details": None, "instructions": None}


def _client(handler):
    return OpenAIResponsesClient(api_key="sk-test-not-real", base_url="https://openai.test/v1",
                                 http_client=httpx2.Client(transport=httpx2.MockTransport(handler)))


def test_create_sends_structured_output_and_parses():
    seen = []

    def handler(request):
        seen.append(request)
        msg = {"type": "message", "id": "msg_1", "status": "completed", "role": "assistant",
               "content": [{"type": "output_text", "text": '{"ok": true}', "annotations": []}]}
        return httpx2.Response(200, json=_response([msg]))

    fmt = {"type": "json_schema", "name": "x", "strict": True, "schema": {"type": "object", "properties": {"ok": {"type": "boolean"}},
                                                                         "required": ["ok"], "additionalProperties": False}}
    done = _client(handler).create(AIRequest(model="gpt-6.2-sol", instructions="sys", input=[{"role": "user", "content": "hi"}],
                                             text_format=fmt, safety_identifier="abc"))
    body = json.loads(seen[0].content)
    assert seen[0].url.path == "/v1/responses" and seen[0].headers["authorization"] == "Bearer sk-test-not-real"
    assert body["text"] == {"format": fmt} and body["store"] is False and body["safety_identifier"] == "abc"
    assert body["include"] == ["reasoning.encrypted_content"]
    assert done.output_text == '{"ok": true}' and done.usage.input_tokens == 120 and done.usage.cached_input_tokens == 20
    assert done.output_items == [{"type": "message", "role": "assistant", "content": '{"ok": true}'}]


def test_stream_parses_deltas_and_function_calls():
    def handler(request):
        body = json.loads(request.content)
        assert body["stream"] is True and body["tools"][0]["strict"] is True and body["tool_choice"] == "none"
        call = {"type": "function_call", "id": "fc_1", "call_id": "call_9", "name": "get_nutrition_targets", "arguments": "{}",
                "status": "completed"}
        events = [
            {"type": "response.output_text.delta", "item_id": "msg_1", "output_index": 0, "content_index": 0, "delta": "Hel",
             "logprobs": [], "sequence_number": 1},
            {"type": "response.output_text.delta", "item_id": "msg_1", "output_index": 0, "content_index": 0, "delta": "lo",
             "logprobs": [], "sequence_number": 2},
            {"type": "response.completed", "response": _response([call]), "sequence_number": 3},
        ]
        sse = "".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events)
        return httpx2.Response(200, content=sse.encode(), headers={"content-type": "text/event-stream"})

    tool = {"type": "function", "name": "get_nutrition_targets", "description": "t", "strict": True,
            "parameters": {"type": "object", "properties": {}, "required": [], "additionalProperties": False}}
    evs = list(_client(handler).stream(AIRequest(model="gpt-6.2-sol", input=[], tools=[tool], tool_choice="none")))
    assert [e.text for e in evs if isinstance(e, TextDelta)] == ["Hel", "lo"]
    done = evs[-1]
    assert done.function_calls == [{"type": "function_call", "call_id": "call_9", "name": "get_nutrition_targets", "arguments": "{}"}]


@pytest.mark.parametrize("status,code,retryable", [(429, "ai_rate_limited", True), (500, "ai_upstream_error", True),
                                                    (401, "ai_auth_failed", False), (400, "ai_bad_request", False)])
def test_errors_are_mapped(status, code, retryable):
    def handler(request):
        return httpx2.Response(status, json={"error": {"message": "nope", "type": "x", "code": None, "param": None}})

    with pytest.raises(AIError) as e:
        _client(handler).create(AIRequest(model="m", input=[]))
    assert e.value.code == code and e.value.retryable is retryable
    assert "sk-test" not in str(e.value)


def test_timeout_is_retryable():
    def handler(request):
        raise httpx2.ReadTimeout("slow", request=request)

    with pytest.raises(AIError) as e:
        _client(handler).create(AIRequest(model="m", input=[]))
    assert e.value.retryable and e.value.code == "ai_timeout"


def test_image_generation_decodes_b64():
    import base64

    def handler(request):
        body = json.loads(request.content)
        assert body["model"] == "gpt-image-2.6-sunburst" and body["size"] == "1024x1024"
        return httpx2.Response(200, json={"created": 1, "data": [{"b64_json": base64.b64encode(b"RIFFxxxxWEBP").decode()}]})

    img = _client(handler).generate_image(model="gpt-image-2.6-sunburst", prompt="p", size="1024x1024", quality="low")
    assert img.data == b"RIFFxxxxWEBP" and img.usage.images == 1


def test_secrets_never_in_settings_repr(tmp_path):
    from conftest import make_settings

    s = make_settings(tmp_path, OPENAI_API_KEY="sk-live-very-secret-value")
    assert "sk-live" not in repr(s) and "sk-live" not in str(s.model_dump())
    from app.logging_setup import redact

    assert "sk-live" not in redact("calling with sk-live-very-secret-value and Bearer abc.def.ghi")
