"""Standard error envelope: {"error": {"code", "message", "request_id", "details"}}."""
from __future__ import annotations

import logging
from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

log = logging.getLogger("form.errors")


class ApiError(Exception):
    status_code = 400
    code = "bad_request"

    def __init__(self, message: str, *, code: str | None = None, status_code: int | None = None,
                 details: dict[str, Any] | None = None, headers: dict[str, str] | None = None):
        super().__init__(message)
        self.message = message
        if code:
            self.code = code
        if status_code:
            self.status_code = status_code
        self.details = details
        self.headers = headers


class NotFound(ApiError):
    status_code = 404
    code = "not_found"


class Unauthorized(ApiError):
    status_code = 401
    code = "unauthorized"


class Forbidden(ApiError):
    status_code = 403
    code = "forbidden"


class Conflict(ApiError):
    status_code = 409
    code = "conflict"


class Gone(ApiError):
    status_code = 410
    code = "gone"


class TooManyRequests(ApiError):
    status_code = 429
    code = "rate_limited"


class ValidationFailed(ApiError):
    status_code = 422
    code = "validation_error"


class AIUnavailable(ApiError):
    """The AI provider failed or is not configured. Logging and calculations keep working."""

    status_code = 503
    code = "ai_unavailable"


class AIInvalidOutput(ApiError):
    status_code = 502
    code = "ai_invalid_output"


class BudgetExceeded(ApiError):
    status_code = 429
    code = "ai_budget_exceeded"


class UpstreamUnavailable(ApiError):
    status_code = 503
    code = "upstream_unavailable"


def envelope(code: str, message: str, request_id: str | None, details: Any = None) -> dict:
    return {"error": {"code": code, "message": message, "request_id": request_id, "details": details}}


def _rid(request: Request) -> str | None:
    return getattr(request.state, "request_id", None)


_HTTP_CODES = {400: "bad_request", 401: "unauthorized", 403: "forbidden", 404: "not_found", 405: "method_not_allowed",
               409: "conflict", 413: "payload_too_large", 415: "unsupported_media_type", 429: "rate_limited"}


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(ApiError)
    async def _api_error(request: Request, exc: ApiError):
        return JSONResponse(envelope(exc.code, exc.message, _rid(request), exc.details), status_code=exc.status_code,
                            headers=exc.headers)

    @app.exception_handler(RequestValidationError)
    async def _validation(request: Request, exc: RequestValidationError):
        details = [{"loc": list(e.get("loc", [])), "msg": e.get("msg"), "type": e.get("type")} for e in exc.errors()]
        return JSONResponse(envelope("validation_error", "The request is not valid.", _rid(request), details), status_code=422)

    @app.exception_handler(StarletteHTTPException)
    async def _http(request: Request, exc: StarletteHTTPException):
        code = _HTTP_CODES.get(exc.status_code, "http_error")
        message = exc.detail if isinstance(exc.detail, str) else "Request failed."
        return JSONResponse(envelope(code, message, _rid(request)), status_code=exc.status_code,
                            headers=getattr(exc, "headers", None))

    @app.exception_handler(Exception)
    async def _unhandled(request: Request, exc: Exception):
        log.exception("unhandled error", extra={"request_id": _rid(request), "path": request.url.path})
        return JSONResponse(envelope("internal_error", "Something went wrong on our side.", _rid(request)), status_code=500)
