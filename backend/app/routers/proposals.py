"""Plan change proposals created by the coach. Nothing changes until the person accepts."""
from __future__ import annotations

import uuid
from typing import Literal

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import utcnow
from app.deps import current_user, get_db
from app.models import PlanChangeProposal, User
from app.routers.common import ERRORS, rid
from app.schemas.api import Page, PlanOut, ProposalDecisionOut, ProposalOut
from app.services import plans as plan_svc
from app.services.pagination import paginate

router = APIRouter(prefix="/v1/proposals", tags=["proposals"], responses={**ERRORS, 410: ERRORS[409]})


@router.get("", response_model=Page[ProposalOut], summary="List proposals, newest first. Expired ones are marked on read")
def list_proposals(status: Literal["pending", "accepted", "rejected", "expired", "stale"] | None = None,
                   limit: int = Query(20, ge=1, le=100), cursor: str | None = None,
                   user: User = Depends(current_user), db: Session = Depends(get_db)) -> Page[ProposalOut]:
    # Mark this user's pending proposals that passed expiry, so filters are accurate.
    for p in db.execute(select(PlanChangeProposal).where(PlanChangeProposal.user_id == user.id, PlanChangeProposal.status == "pending",
                                                         PlanChangeProposal.expires_at <= utcnow())).scalars():
        plan_svc.refresh_expiry(p)
    db.commit()
    q = select(PlanChangeProposal).where(PlanChangeProposal.user_id == user.id)
    if status:
        q = q.where(PlanChangeProposal.status == status)
    rows, nxt = paginate(db, q, PlanChangeProposal, limit=limit, cursor=cursor)
    return Page(items=[ProposalOut.model_validate(r) for r in rows], next_cursor=nxt)


@router.get("/{proposal_id}", response_model=ProposalOut)
def get_proposal(proposal_id: uuid.UUID, user: User = Depends(current_user), db: Session = Depends(get_db)) -> PlanChangeProposal:
    return plan_svc.get_proposal(db, user.id, proposal_id)


@router.post("/{proposal_id}/accept", response_model=ProposalDecisionOut,
             summary="Apply the change. 409 stale_revision if the plan changed, 410 proposal_expired after expiry")
def accept(proposal_id: uuid.UUID, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> ProposalDecisionOut:
    p, plan = plan_svc.accept(db, user.id, proposal_id, rid(request))
    return ProposalDecisionOut(proposal=ProposalOut.model_validate(p),
                               plan=PlanOut(kind=plan.kind, revision=plan.revision, data=plan.data, updated_at=plan.updated_at))


@router.post("/{proposal_id}/reject", response_model=ProposalDecisionOut)
def reject(proposal_id: uuid.UUID, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> ProposalDecisionOut:
    p = plan_svc.reject(db, user.id, proposal_id, rid(request))
    return ProposalDecisionOut(proposal=ProposalOut.model_validate(p))
