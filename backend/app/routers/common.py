"""Shared router helpers: error docs for OpenAPI and idempotent execution."""
from __future__ import annotations

from typing import Any, Callable

from fastapi import Request
from fastapi.responses import JSONResponse
from sqlalchemy.orm import Session

from app.models import User
from app.schemas.api import ErrorResponse
from app.services import idempotency

ERRORS: dict[int | str, dict[str, Any]] = {
    400: {"model": ErrorResponse}, 401: {"model": ErrorResponse}, 403: {"model": ErrorResponse},
    404: {"model": ErrorResponse}, 409: {"model": ErrorResponse}, 413: {"model": ErrorResponse},
    422: {"model": ErrorResponse}, 429: {"model": ErrorResponse}, 503: {"model": ErrorResponse},
}


def rid(request: Request) -> str | None:
    return getattr(request.state, "request_id", None)


def idempotent(db: Session, request: Request, user: User, key: str | None, fingerprint: str,
               compute: Callable[[], tuple[int, dict[str, Any]]], ttl_hours: int) -> JSONResponse:
    key = idempotency.check_key(key)
    path = request.url.path
    prior = idempotency.lookup(db, user.id, key, request.method, path, fingerprint, ttl_hours)
    if prior is not None:
        return JSONResponse(prior.response_body, status_code=prior.status_code, headers={"Idempotent-Replayed": "true"})
    status, body = compute()
    if status < 500:
        idempotency.store(db, user.id, key, request.method, path, fingerprint, status, body)
    return JSONResponse(body, status_code=status)
