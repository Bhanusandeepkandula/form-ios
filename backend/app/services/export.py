"""Data export and account deletion."""
from __future__ import annotations

import uuid
from datetime import date, datetime
from typing import Any

from sqlalchemy import delete, inspect, select
from sqlalchemy.orm import Session

from app.db import utcnow
from app.deps import Services
from app.models import (
    AgentConversation, AgentMemory, AgentMessage, AgentToolExecution, AiUsage, AuditEvent, Consent, DailySummary,
    IdempotencyRecord, ImageJob, Plan, PlanChangeProposal, PlanRevision, Recipe, RefreshToken, User, UserProfile,
)
from app.services.audit import audit

EXPORT_TABLES = [
    ("profile", UserProfile), ("consents", Consent), ("daily_summaries", DailySummary), ("plans", Plan),
    ("plan_revisions", PlanRevision), ("proposals", PlanChangeProposal), ("conversations", AgentConversation),
    ("messages", AgentMessage), ("memories", AgentMemory), ("tool_executions", AgentToolExecution),
    ("recipes", Recipe), ("image_jobs", ImageJob), ("ai_usage", AiUsage), ("audit_events", AuditEvent),
]


def _row(obj: Any) -> dict[str, Any]:
    out = {}
    for col in inspect(obj).mapper.column_attrs:
        v = getattr(obj, col.key)
        if isinstance(v, (datetime, date)):
            v = v.isoformat()
        elif isinstance(v, uuid.UUID):
            v = str(v)
        out[col.key] = v
    return out


def export_user(db: Session, user: User, request_id: str | None = None) -> dict[str, Any]:
    data: dict[str, Any] = {
        "format": "form-export", "schema_version": 1, "exported_at": utcnow().isoformat(),
        "user": {"id": str(user.id), "created_at": user.created_at.isoformat(), "memory_enabled": user.memory_enabled,
                 "sign_in": "apple" if user.apple_sub else "development"},
    }
    for name, model in EXPORT_TABLES:
        rows = db.execute(select(model).where(model.user_id == user.id)).scalars().all()
        data[name] = [_row(r) for r in rows]
    audit(db, user.id, "data.exported", request_id=request_id)
    db.commit()
    return data


def delete_account(db: Session, svc: Services, user: User, request_id: str | None = None) -> dict[str, int]:
    """Delete the user and everything they own. AI usage rows stay, detached from the user, so the
    global spending cap remains accurate. Stored images no other user references are removed."""
    keys = {k for (k,) in db.execute(select(ImageJob.storage_key).where(ImageJob.user_id == user.id,
                                                                         ImageJob.storage_key.is_not(None)))}
    shared = {k for (k,) in db.execute(select(ImageJob.storage_key).where(ImageJob.user_id != user.id,
                                                                           ImageJob.storage_key.in_(keys)))} if keys else set()
    counts = {name: len(db.execute(select(model.id).where(model.user_id == user.id)).all()) for name, model in EXPORT_TABLES}
    # Explicit deletes in dependency order (the FKs also cascade; this keeps SQLite and PostgreSQL identical).
    for model in (AgentToolExecution, PlanRevision, PlanChangeProposal, AgentMessage, AgentMemory, AgentConversation,
                  ImageJob, Recipe, Plan, DailySummary, Consent, RefreshToken, IdempotencyRecord, AuditEvent, UserProfile):
        db.execute(delete(model).where(model.user_id == user.id))
    db.execute(AiUsage.__table__.update().where(AiUsage.user_id == user.id).values(user_id=None))
    db.execute(delete(User).where(User.id == user.id))
    audit(db, None, "account.deleted", request_id=request_id)  # no user id, no personal data
    db.commit()
    for k in keys - shared:
        try:
            svc.storage.delete(k)
        except Exception:  # noqa: BLE001
            pass
    return counts
