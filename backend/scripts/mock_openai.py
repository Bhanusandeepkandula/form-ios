#!/usr/bin/env python3
"""A tiny stand-in for the OpenAI Responses and Images APIs, for local development without a key or cost.

Run:  python scripts/mock_openai.py --port 8799
Then: OPENAI_API_KEY=sk-mock OPENAI_BASE_URL=http://127.0.0.1:8799/v1 uvicorn app.main:create_app --factory

Behaviour: a message that mentions "targets" first calls get_nutrition_targets, then answers. Everything
else gets a short streamed text reply. Structured-output requests get an empty meal scan. Images are a
1x1 WebP. Never use this in production.
"""
from __future__ import annotations

import argparse
import base64
import json
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WEBP_1PX = base64.b64decode("UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")
USAGE = {"input_tokens": 400, "input_tokens_details": {"cached_tokens": 0, "cache_write_tokens": 0},
         "output_tokens": 40, "output_tokens_details": {"reasoning_tokens": 0}, "total_tokens": 440}


def response(model: str, output: list) -> dict:
    return {"id": f"resp_{int(time.time() * 1000)}", "object": "response", "created_at": int(time.time()), "model": model,
            "status": "completed", "output": output, "usage": USAGE, "parallel_tool_calls": True, "tool_choice": "auto",
            "tools": [], "metadata": {}, "error": None, "incomplete_details": None, "instructions": None}


def message(text: str) -> dict:
    return {"type": "message", "id": "msg_mock", "status": "completed", "role": "assistant",
            "content": [{"type": "output_text", "text": text, "annotations": []}]}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):  # quiet
        pass

    def _json(self, obj: dict, status: int = 200) -> None:
        data = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):  # noqa: N802
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        if self.path.endswith("/images/generations"):
            return self._json({"created": int(time.time()), "data": [{"b64_json": base64.b64encode(WEBP_1PX).decode()}]})
        if not self.path.endswith("/responses"):
            return self._json({"error": {"message": "not found", "type": "invalid_request_error"}}, 404)
        model = body.get("model", "mock")
        if body.get("text", {}).get("format", {}).get("type") == "json_schema":
            scan = {"candidates": [], "clarifying_questions": ["Mock server: no food detected."], "overall_confidence": 0, "notes": "mock"}
            return self._json(response(model, [message(json.dumps(scan))]))
        items = body.get("input", [])
        last_user = next((i.get("content", "") for i in reversed(items) if i.get("role") == "user"), "")
        had_tool = any(i.get("type") == "function_call_output" for i in items)
        if "targets" in str(last_user).lower() and not had_tool and body.get("tool_choice") != "none":
            output = [{"type": "function_call", "id": "fc_mock", "call_id": "call_mock", "name": "get_nutrition_targets",
                       "arguments": "{}", "status": "completed"}]
            text = ""
        else:
            text = "Mock coach reply. The real model is not connected." if not had_tool else "Mock coach read your targets."
            output = [message(text)]
        if not body.get("stream"):
            return self._json(response(model, output))
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        seq = 0
        for word in text.split(" ") if text else []:
            seq += 1
            ev = {"type": "response.output_text.delta", "item_id": "msg_mock", "output_index": 0, "content_index": 0,
                  "delta": word + " ", "logprobs": [], "sequence_number": seq}
            self.wfile.write(f"event: {ev['type']}\ndata: {json.dumps(ev)}\n\n".encode())
            self.wfile.flush()
        done = {"type": "response.completed", "response": response(model, output), "sequence_number": seq + 1}
        self.wfile.write(f"event: response.completed\ndata: {json.dumps(done)}\n\n".encode())


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8799)
    a = ap.parse_args()
    print(f"mock OpenAI on http://127.0.0.1:{a.port}/v1")
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
