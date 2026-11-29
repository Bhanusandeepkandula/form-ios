"""Granular consent flags. Every AI feature checks them server side."""
from __future__ import annotations

import uuid

from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.errors import Forbidden
from app.models import Consent, DailySummary
from app.services.audit import audit

POLICY_VERSION = "2026-11-29"
KINDS = {
    "ai_processing": "Send my messages, meal photos and recipe details to OpenAI to power the coach, scans and images.",
    "ai_health_sharing": "Include minimised health summaries (weight trend, intake, steps, sleep) in what the coach can read.",
    "health_sync": "Store daily health summaries on the FORM server so the coach and weekly report can use them.",
}


def consents(db: Session, user_id: uuid.UUID) -> dict[str, bool]:
    rows = db.execute(select(Consent).where(Consent.user_id == user_id)).scalars()
    out = {k: False for k in KINDS}
    for r in rows:
        out[r.kind] = bool(r.granted)
    return out


def set_consent(db: Session, user_id: uuid.UUID, kind: str, granted: bool, request_id: str | None = None) -> Consent:
    row = db.execute(select(Consent).where(Consent.user_id == user_id, Consent.kind == kind)).scalar_one_or_none()
    if row is None:
        row = Consent(user_id=user_id, kind=kind, granted=granted, policy_version=POLICY_VERSION)
        db.add(row)
    else:
        row.granted, row.policy_version = granted, POLICY_VERSION
    if kind == "health_sync" and not granted:
        # Withdrawing sync consent removes the synced summaries (retention follows consent).
        db.execute(delete(DailySummary).where(DailySummary.user_id == user_id))
    audit(db, user_id, "consent.updated", target_type="consent", target_id=kind,
          details={"granted": granted, "policy_version": POLICY_VERSION}, request_id=request_id)
    db.commit()
    return row


def require_consent(db: Session, user_id: uuid.UUID, kind: str) -> None:
    if not consents(db, user_id).get(kind):
        raise Forbidden(f"This needs the {kind} permission. Turn it on in privacy settings.", code="consent_required",
                        details={"consent": kind})
