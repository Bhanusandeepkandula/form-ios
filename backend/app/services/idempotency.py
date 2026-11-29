"""Idempotency-Key support for POSTs that create things or spend money.

Same key + same body within IDEMPOTENCY_TTL_HOURS replays the stored response with the header
Idempotent-Replayed: true. Same key + different body is a 422 idempotency_key_reused.
"""
from __future__ import annotations

import hashlib
import json
import re
import uuid
from datetime import timedelta
from typing import Any

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.db import utcnow
from app.errors import ValidationFailed
from app.models import IdempotencyRecord

_KEY_OK = re.compile(r"^[A-Za-z0-9\-_:.]{8,128}$")


def fingerprint(*parts: Any) -> str:
    h = hashlib.sha256()
    for p in parts:
        h.update(p if isinstance(p, bytes) else json.dumps(p, sort_keys=True, default=str).encode())
        h.update(b"\x00")
    return h.hexdigest()


def check_key(key: str | None) -> str | None:
    if key is None:
        return None
    if not _KEY_OK.match(key):
        raise ValidationFailed("Idempotency-Key must be 8 to 128 characters of letters, digits, - _ : .",
                               code="invalid_idempotency_key")
    return key


def lookup(db: Session, user_id: uuid.UUID, key: str | None, method: str, path: str, request_hash: str,
           ttl_hours: int) -> IdempotencyRecord | None:
    if not key:
        return None
    row = db.execute(select(IdempotencyRecord).where(IdempotencyRecord.user_id == user_id,
                                                     IdempotencyRecord.key == key)).scalar_one_or_none()
    if row is None:
        return None
    if utcnow() - row.created_at > timedelta(hours=ttl_hours):
        db.delete(row)
        db.commit()
        return None
    if row.method != method or row.path != path or row.request_hash != request_hash:
        raise ValidationFailed("This Idempotency-Key was already used for a different request.",
                               code="idempotency_key_reused")
    return row


def store(db: Session, user_id: uuid.UUID, key: str | None, method: str, path: str, request_hash: str,
          status_code: int, body: dict) -> None:
    if not key:
        return
    db.add(IdempotencyRecord(user_id=user_id, key=key, method=method, path=path, request_hash=request_hash,
                             status_code=status_code, response_body=body))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()  # a concurrent duplicate stored first; its response wins
