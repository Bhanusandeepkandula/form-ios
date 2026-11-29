"""Service container and FastAPI dependencies (auth, DB session, rate limits)."""
from __future__ import annotations

import hashlib
import uuid
from collections.abc import Iterator
from dataclasses import dataclass

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.ai.client import AIClient
from app.config import Settings
from app.db import Database
from app.errors import AIUnavailable, TooManyRequests, Unauthorized
from app.models import User
from app.ratelimit import RateLimiter
from app.security.apple import AppleTokenVerifier
from app.security.tokens import decode_access_token
from app.services.fdc import FdcClient
from app.services.storage import Storage


@dataclass
class Services:
    settings: Settings
    db: Database
    apple: AppleTokenVerifier
    ai: AIClient | None
    fdc: FdcClient
    limiter: RateLimiter
    storage: Storage


def services(request: Request) -> Services:
    return request.app.state.services


def get_settings_dep(svc: Services = Depends(services)) -> Settings:
    return svc.settings


def get_db(svc: Services = Depends(services)) -> Iterator[Session]:
    yield from svc.db.iter_session()


_bearer = HTTPBearer(auto_error=False, description="Access token from /v1/auth/*")


def current_user(request: Request, creds: HTTPAuthorizationCredentials | None = Depends(_bearer),
                 svc: Services = Depends(services), db: Session = Depends(get_db)) -> User:
    if creds is None or creds.scheme.lower() != "bearer":
        raise Unauthorized("Sign in to continue.", code="missing_token", headers={"WWW-Authenticate": "Bearer"})
    user_id = decode_access_token(svc.settings, creds.credentials)
    user = db.get(User, user_id)
    if user is None:
        raise Unauthorized("This account no longer exists.", code="invalid_token")
    request.state.user_id = str(user.id)
    _apply_limit(request, svc, f"user:{user.id}:default", svc.settings.rate_limit_default_per_minute)
    return user


def _apply_limit(request: Request, svc: Services, key: str, limit: int, window: int = 60) -> None:
    decision = svc.limiter.hit(key, limit, window)
    if not decision.allowed:
        raise TooManyRequests("Too many requests. Wait a moment and try again.", code="rate_limited",
                              details={"retry_after_seconds": decision.retry_after},
                              headers={"Retry-After": str(decision.retry_after)})


def ai_rate_limit(request: Request, user: User = Depends(current_user), svc: Services = Depends(services)) -> None:
    _apply_limit(request, svc, f"user:{user.id}:ai", svc.settings.rate_limit_ai_per_minute)


def auth_rate_limit(request: Request, svc: Services = Depends(services)) -> None:
    ip = request.client.host if request.client else "unknown"
    _apply_limit(request, svc, f"ip:{ip}:auth", svc.settings.rate_limit_auth_per_minute)


def require_ai(svc: Services = Depends(services)) -> AIClient:
    if svc.ai is None:
        raise AIUnavailable("The AI coach is not configured on this server. Logging and calculations still work.",
                            code="ai_not_configured")
    return svc.ai


def safety_identifier(user_id: uuid.UUID) -> str:
    """Stable, non-reversible id for OpenAI abuse monitoring. Never the raw user id."""
    return hashlib.sha256(f"form:{user_id}".encode()).hexdigest()[:32]
