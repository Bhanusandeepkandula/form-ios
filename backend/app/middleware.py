"""Pure ASGI middleware: request IDs, access logs (no bodies), request size limits."""
from __future__ import annotations

import json
import logging
import re
import time
import uuid

from app.errors import envelope

log = logging.getLogger("form.access")

_RID_OK = re.compile(r"^[A-Za-z0-9\-_.]{8,64}$")


class BodyTooLarge(Exception):
    pass


class RequestContextMiddleware:
    """Assigns X-Request-ID, enforces body size limits, logs one line per request."""

    def __init__(self, app, *, max_json_bytes: int, max_upload_bytes: int, upload_paths: tuple[str, ...]):
        self.app = app
        self.max_json = max_json_bytes
        self.max_upload = max_upload_bytes
        self.upload_paths = upload_paths

    def _limit_for(self, path: str) -> int:
        return self.max_upload if any(re.fullmatch(p, path) for p in self.upload_paths) else self.max_json

    async def _send_413(self, send, rid: str, limit: int) -> None:
        body = json.dumps(envelope("payload_too_large", f"The request body is larger than {limit} bytes.", rid)).encode()
        await send({"type": "http.response.start", "status": 413,
                    "headers": [(b"content-type", b"application/json"), (b"x-request-id", rid.encode())]})
        await send({"type": "http.response.body", "body": body})

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        headers = dict(scope.get("headers") or [])
        incoming = headers.get(b"x-request-id", b"").decode("latin-1")
        rid = incoming if _RID_OK.match(incoming or "") else uuid.uuid4().hex
        scope.setdefault("state", {})["request_id"] = rid
        path = scope.get("path", "")
        limit = self._limit_for(path)
        start = time.perf_counter()
        status_holder = {"status": 0}

        cl = headers.get(b"content-length")
        if cl is not None:
            try:
                if int(cl) > limit:
                    await self._send_413(send, rid, limit)
                    self._log(scope, rid, 413, start)
                    return
            except ValueError:
                pass

        received = 0

        async def limited_receive():
            nonlocal received
            message = await receive()
            if message["type"] == "http.request":
                received += len(message.get("body", b""))
                if received > limit:
                    raise BodyTooLarge()
            return message

        async def send_wrapper(message):
            if message["type"] == "http.response.start":
                status_holder["status"] = message["status"]
                message.setdefault("headers", [])
                message["headers"] = list(message["headers"]) + [(b"x-request-id", rid.encode())]
            await send(message)

        try:
            await self.app(scope, limited_receive, send_wrapper)
        except BodyTooLarge:
            if status_holder["status"] == 0:
                await self._send_413(send, rid, limit)
                status_holder["status"] = 413
        finally:
            self._log(scope, rid, status_holder["status"], start)

    @staticmethod
    def _log(scope, rid: str, status: int, start: float) -> None:
        state = scope.get("state") or {}
        log.info("request", extra={
            "request_id": rid,
            "method": scope.get("method"),
            "path": scope.get("path"),  # never the query string (FDC keys, cursors)
            "status": status,
            "duration_ms": round((time.perf_counter() - start) * 1000, 1),
            "user_id": state.get("user_id"),
        })
