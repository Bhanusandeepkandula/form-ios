"""Audit trail. Details hold ids and field names only, never raw health values or message text."""
from __future__ import annotations

import uuid
from typing import Any

from sqlalchemy.orm import Session

from app.models import AuditEvent


def audit(db: Session, user_id: uuid.UUID | None, action: str, *, target_type: str | None = None,
          target_id: Any = None, details: dict[str, Any] | None = None, request_id: str | None = None) -> None:
    db.add(AuditEvent(user_id=user_id, action=action, target_type=target_type,
                      target_id=str(target_id) if target_id is not None else None,
                      details=details or {}, request_id=request_id))
