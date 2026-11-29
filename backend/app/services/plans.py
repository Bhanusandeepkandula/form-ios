"""Versioned plans and plan change proposals.

A plan is a JSON document per user and kind with an integer revision. Changes are addressed by a dotted
path of safe keys (for example days.2026-11-30.lunch). The coach can only create proposals; a proposal
records previous and new values, a reason, an expiry and the plan revision it was based on. Accepting
re-checks ownership, status, expiry and revision inside one transaction, then writes a PlanRevision.
"""
from __future__ import annotations

import copy
import re
import uuid
from datetime import timedelta
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import utcnow
from app.errors import Conflict, Gone, NotFound, ValidationFailed
from app.models import Plan, PlanChangeProposal, PlanRevision
from app.services.audit import audit

PLAN_KINDS = ("meal_plan", "workout_plan", "schedule", "pantry", "grocery")
_SEG = re.compile(r"^[A-Za-z0-9_\-]{1,64}$")
_MISSING = object()


def split_path(path: str) -> list[str]:
    parts = path.split(".")
    if not parts or len(parts) > 6 or not all(_SEG.match(p) for p in parts):
        raise ValidationFailed("Plan paths are up to six dot separated keys of letters, digits, - and _.",
                               code="invalid_plan_path", details={"path": path})
    return parts


def get_at(data: dict, path: str) -> Any:
    cur: Any = data
    for p in split_path(path):
        if not isinstance(cur, dict) or p not in cur:
            return None
        cur = cur[p]
    return copy.deepcopy(cur)


def set_at(data: dict, path: str, value: Any) -> dict:
    out = copy.deepcopy(data)
    parts = split_path(path)
    cur = out
    for p in parts[:-1]:
        nxt = cur.get(p)
        if not isinstance(nxt, dict):
            nxt = {}
            cur[p] = nxt
        cur = nxt
    if value is None:
        cur.pop(parts[-1], None)
    else:
        cur[parts[-1]] = copy.deepcopy(value)
    return out


def get_plan(db: Session, user_id: uuid.UUID, kind: str, *, create: bool = False, lock: bool = False) -> Plan | None:
    if kind not in PLAN_KINDS:
        raise NotFound("Unknown plan kind.", code="unknown_plan_kind")
    q = select(Plan).where(Plan.user_id == user_id, Plan.kind == kind)
    if lock:
        q = q.with_for_update()
    plan = db.execute(q).scalar_one_or_none()
    if plan is None and create:
        plan = Plan(user_id=user_id, kind=kind, revision=0, data={})
        db.add(plan)
        db.flush()
    return plan


def replace_plan(db: Session, user_id: uuid.UUID, kind: str, base_revision: int, data: dict,
                 request_id: str | None = None) -> Plan:
    plan = get_plan(db, user_id, kind, create=True, lock=True)
    assert plan is not None
    if plan.revision != base_revision:
        raise Conflict("The plan changed on another device. Fetch it and try again.", code="stale_revision",
                       details={"current_revision": plan.revision})
    previous = plan.data
    plan.data = copy.deepcopy(data)
    plan.revision += 1
    db.add(PlanRevision(plan_id=plan.id, user_id=user_id, revision=plan.revision, source="device_sync",
                        changes=[{"path": "*", "previous": previous, "new": data}]))
    audit(db, user_id, "plan.replaced", target_type="plan", target_id=kind, details={"revision": plan.revision},
          request_id=request_id)
    db.commit()
    return plan


def create_proposal(db: Session, *, user_id: uuid.UUID, kind: str, plan_kind: str, title: str,
                    changes: list[tuple[str, Any]], reason: str, ttl_hours: int, confidence: str = "moderate",
                    warnings: list[str] | None = None, conversation_id: uuid.UUID | None = None,
                    tool_execution_id: uuid.UUID | None = None, trigger: str = "coach_chat") -> PlanChangeProposal:
    plan = get_plan(db, user_id, plan_kind, create=True)
    assert plan is not None
    diff = [{"path": path, "previous": get_at(plan.data, path), "new": new} for path, new in changes]
    for d in diff:
        split_path(d["path"])
    proposal = PlanChangeProposal(
        user_id=user_id, kind=kind, plan_kind=plan_kind, title=title[:160], changes=diff, reason=reason[:1000],
        confidence=confidence, warnings=warnings or [], base_revision=plan.revision,
        expires_at=utcnow() + timedelta(hours=ttl_hours), conversation_id=conversation_id,
        tool_execution_id=tool_execution_id, trigger=trigger)
    db.add(proposal)
    db.flush()
    audit(db, user_id, "proposal.created", target_type="proposal", target_id=proposal.id,
          details={"kind": kind, "plan_kind": plan_kind, "base_revision": plan.revision})
    return proposal


def _owned(db: Session, user_id: uuid.UUID, proposal_id: uuid.UUID, lock: bool = False) -> PlanChangeProposal:
    q = select(PlanChangeProposal).where(PlanChangeProposal.id == proposal_id, PlanChangeProposal.user_id == user_id)
    if lock:
        q = q.with_for_update()
    p = db.execute(q).scalar_one_or_none()
    if p is None:  # also covers other users' proposals: never reveal they exist
        raise NotFound("Proposal not found.", code="proposal_not_found")
    return p


def refresh_expiry(p: PlanChangeProposal) -> bool:
    if p.status == "pending" and p.expires_at <= utcnow():
        p.status = "expired"
        p.decided_at = utcnow()
        return True
    return False


def accept(db: Session, user_id: uuid.UUID, proposal_id: uuid.UUID, request_id: str | None = None) -> tuple[PlanChangeProposal, Plan]:
    p = _owned(db, user_id, proposal_id, lock=True)
    if refresh_expiry(p):
        audit(db, user_id, "proposal.expired", target_type="proposal", target_id=p.id, request_id=request_id)
        db.commit()
        raise Gone("This proposal expired. Ask the coach for a fresh one.", code="proposal_expired")
    if p.status != "pending":
        raise Conflict(f"This proposal is already {p.status}.", code="proposal_not_pending", details={"status": p.status})
    plan = get_plan(db, user_id, p.plan_kind, create=True, lock=True)
    assert plan is not None
    stale = plan.revision != p.base_revision or any(get_at(plan.data, c["path"]) != c["previous"] for c in p.changes)
    if stale:
        p.status, p.decided_at = "stale", utcnow()
        audit(db, user_id, "proposal.stale", target_type="proposal", target_id=p.id,
              details={"base_revision": p.base_revision, "current_revision": plan.revision}, request_id=request_id)
        db.commit()
        raise Conflict("The plan changed since this proposal was made. Ask the coach again.", code="stale_revision",
                       details={"base_revision": p.base_revision, "current_revision": plan.revision})
    data = plan.data
    for c in p.changes:
        data = set_at(data, c["path"], c["new"])
    plan.data = data
    plan.revision += 1
    p.status, p.decided_at, p.result_revision = "accepted", utcnow(), plan.revision
    db.add(PlanRevision(plan_id=plan.id, user_id=user_id, revision=plan.revision, source="proposal",
                        proposal_id=p.id, changes=p.changes))
    audit(db, user_id, "proposal.accepted", target_type="proposal", target_id=p.id,
          details={"plan_kind": p.plan_kind, "revision": plan.revision}, request_id=request_id)
    db.commit()
    return p, plan


def reject(db: Session, user_id: uuid.UUID, proposal_id: uuid.UUID, request_id: str | None = None) -> PlanChangeProposal:
    p = _owned(db, user_id, proposal_id, lock=True)
    if refresh_expiry(p):
        db.commit()
        raise Gone("This proposal already expired.", code="proposal_expired")
    if p.status != "pending":
        raise Conflict(f"This proposal is already {p.status}.", code="proposal_not_pending", details={"status": p.status})
    p.status, p.decided_at = "rejected", utcnow()
    audit(db, user_id, "proposal.rejected", target_type="proposal", target_id=p.id, request_id=request_id)
    db.commit()
    return p


def get_proposal(db: Session, user_id: uuid.UUID, proposal_id: uuid.UUID) -> PlanChangeProposal:
    p = _owned(db, user_id, proposal_id)
    if refresh_expiry(p):
        db.commit()
    return p
