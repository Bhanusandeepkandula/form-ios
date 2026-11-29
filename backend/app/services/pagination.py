"""Keyset pagination on (created_at desc, id desc). Cursors are opaque base64url strings."""
from __future__ import annotations

import base64
import json
import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import Select, and_, or_
from sqlalchemy.orm import Session

from app.errors import ValidationFailed


def encode_cursor(created_at: datetime, row_id: uuid.UUID) -> str:
    return base64.urlsafe_b64encode(json.dumps([created_at.isoformat(), str(row_id)]).encode()).decode().rstrip("=")


def decode_cursor(cursor: str) -> tuple[datetime, uuid.UUID]:
    try:
        pad = "=" * (-len(cursor) % 4)
        ts, rid = json.loads(base64.urlsafe_b64decode(cursor + pad))
        return datetime.fromisoformat(ts), uuid.UUID(rid)
    except Exception as exc:  # noqa: BLE001
        raise ValidationFailed("The cursor is not valid.", code="invalid_cursor") from exc


def paginate(db: Session, query: Select, model: Any, *, limit: int, cursor: str | None, ascending: bool = False) -> tuple[list[Any], str | None]:
    col_t, col_id = model.created_at, model.id
    if cursor:
        ts, rid = decode_cursor(cursor)
        if ascending:
            query = query.where(or_(col_t > ts, and_(col_t == ts, col_id > rid)))
        else:
            query = query.where(or_(col_t < ts, and_(col_t == ts, col_id < rid)))
    order = (col_t.asc(), col_id.asc()) if ascending else (col_t.desc(), col_id.desc())
    rows = list(db.execute(query.order_by(*order).limit(limit + 1)).scalars())
    nxt = None
    if len(rows) > limit:
        rows = rows[:limit]
        nxt = encode_cursor(rows[-1].created_at, rows[-1].id)
    return rows, nxt
