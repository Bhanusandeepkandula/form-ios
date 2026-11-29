"""Short-lived access JWTs and rotating, reuse-detecting refresh tokens."""
from __future__ import annotations

import hashlib
import secrets
import uuid
from dataclasses import dataclass
from datetime import timedelta

import jwt
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from app.config import Settings
from app.db import utcnow
from app.errors import Unauthorized
from app.models import RefreshToken


@dataclass
class TokenPair:
    access_token: str
    expires_in: int
    refresh_token: str
    refresh_expires_in: int


def _hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def issue_access_token(settings: Settings, user_id: uuid.UUID) -> str:
    now = utcnow()
    claims = {
        "sub": str(user_id),
        "iss": settings.jwt_issuer,
        "aud": settings.jwt_audience,
        "iat": int(now.timestamp()),
        "nbf": int(now.timestamp()),
        "exp": int((now + timedelta(seconds=settings.access_token_ttl_seconds)).timestamp()),
        "jti": uuid.uuid4().hex,
        "typ": "access",
    }
    return jwt.encode(claims, settings.jwt_secret.get_secret_value(), algorithm="HS256")


def decode_access_token(settings: Settings, token: str) -> uuid.UUID:
    try:
        claims = jwt.decode(token, settings.jwt_secret.get_secret_value(), algorithms=["HS256"],
                            audience=settings.jwt_audience, issuer=settings.jwt_issuer,
                            options={"require": ["exp", "sub", "iat"]})
    except jwt.ExpiredSignatureError as exc:
        raise Unauthorized("The access token has expired.", code="token_expired") from exc
    except jwt.PyJWTError as exc:
        raise Unauthorized("The access token is not valid.", code="invalid_token") from exc
    if claims.get("typ") != "access":
        raise Unauthorized("The access token is not valid.", code="invalid_token")
    try:
        return uuid.UUID(claims["sub"])
    except ValueError as exc:
        raise Unauthorized("The access token is not valid.", code="invalid_token") from exc


def _new_refresh(db: Session, settings: Settings, user_id: uuid.UUID, family_id: uuid.UUID) -> str:
    raw = secrets.token_urlsafe(48)
    db.add(RefreshToken(user_id=user_id, family_id=family_id, token_hash=_hash(raw),
                        expires_at=utcnow() + timedelta(days=settings.refresh_token_ttl_days)))
    return raw


def issue_token_pair(db: Session, settings: Settings, user_id: uuid.UUID, family_id: uuid.UUID | None = None) -> TokenPair:
    refresh = _new_refresh(db, settings, user_id, family_id or uuid.uuid4())
    return TokenPair(issue_access_token(settings, user_id), settings.access_token_ttl_seconds,
                     refresh, settings.refresh_token_ttl_days * 86400)


def revoke_family(db: Session, family_id: uuid.UUID) -> None:
    db.execute(update(RefreshToken).where(RefreshToken.family_id == family_id, RefreshToken.revoked_at.is_(None))
               .values(revoked_at=utcnow()))


def rotate_refresh_token(db: Session, settings: Settings, raw: str) -> tuple[uuid.UUID, TokenPair]:
    row = db.execute(select(RefreshToken).where(RefreshToken.token_hash == _hash(raw)).with_for_update()).scalar_one_or_none()
    if row is None:
        raise Unauthorized("The refresh token is not valid.", code="invalid_refresh_token")
    now = utcnow()
    if row.revoked_at is not None:
        raise Unauthorized("The refresh token was revoked. Sign in again.", code="refresh_token_revoked")
    if row.used_at is not None:
        # Reuse of a rotated token means it may have leaked: revoke the whole family.
        revoke_family(db, row.family_id)
        db.commit()
        raise Unauthorized("The refresh token was already used. Sign in again.", code="refresh_token_reused")
    if row.expires_at <= now:
        raise Unauthorized("The refresh token has expired. Sign in again.", code="refresh_token_expired")
    row.used_at = now
    pair = issue_token_pair(db, settings, row.user_id, row.family_id)
    db.commit()
    return row.user_id, pair


def revoke_refresh_token(db: Session, raw: str) -> None:
    row = db.execute(select(RefreshToken).where(RefreshToken.token_hash == _hash(raw))).scalar_one_or_none()
    if row is not None:
        revoke_family(db, row.family_id)
        db.commit()
