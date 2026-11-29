"""Versioned plan documents (meal, workout, schedule, pantry, grocery)."""
from __future__ import annotations

import json

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.deps import current_user, get_db
from app.errors import ValidationFailed
from app.models import PlanRevision, User
from app.routers.common import ERRORS, rid
from app.schemas.api import Page, PlanKind, PlanOut, PlanPut, PlanRevisionOut
from app.services import plans as plan_svc
from app.services.pagination import paginate

router = APIRouter(prefix="/v1/plans", tags=["plans"], responses=ERRORS)
MAX_PLAN_BYTES = 200_000


@router.get("/{kind}", response_model=PlanOut)
def get_plan(kind: PlanKind, user: User = Depends(current_user), db: Session = Depends(get_db)) -> PlanOut:
    p = plan_svc.get_plan(db, user.id, kind)
    if p is None:
        return PlanOut(kind=kind, revision=0, data={})
    return PlanOut(kind=kind, revision=p.revision, data=p.data, updated_at=p.updated_at)


@router.put("/{kind}", response_model=PlanOut, summary="Replace the plan from the device. 409 stale_revision if base_revision is old")
def put_plan(kind: PlanKind, body: PlanPut, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> PlanOut:
    if len(json.dumps(body.data)) > MAX_PLAN_BYTES:
        raise ValidationFailed("The plan is too large.", code="plan_too_large")
    p = plan_svc.replace_plan(db, user.id, kind, body.base_revision, body.data, rid(request))
    return PlanOut(kind=kind, revision=p.revision, data=p.data, updated_at=p.updated_at)


@router.get("/{kind}/revisions", response_model=Page[PlanRevisionOut], summary="Revision history, newest first")
def revisions(kind: PlanKind, limit: int = Query(20, ge=1, le=100), cursor: str | None = None,
              user: User = Depends(current_user), db: Session = Depends(get_db)) -> Page[PlanRevisionOut]:
    p = plan_svc.get_plan(db, user.id, kind)
    if p is None:
        return Page(items=[], next_cursor=None)
    rows, nxt = paginate(db, select(PlanRevision).where(PlanRevision.plan_id == p.id, PlanRevision.user_id == user.id),
                         PlanRevision, limit=limit, cursor=cursor)
    return Page(items=[PlanRevisionOut.model_validate(r) for r in rows], next_cursor=nxt)
