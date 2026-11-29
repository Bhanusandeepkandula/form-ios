"""Profile, consents and calculated targets."""
from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.deps import current_user, get_db
from app.errors import Conflict, NotFound
from app.models import User, UserProfile
from app.routers.common import ERRORS, rid
from app.schemas.api import ConsentIn, ConsentKind, ConsentOut, ProfileOut, ProfilePatch, TargetsOut
from app.services import consent as consent_svc
from app.services import reports
from app.services.audit import audit

router = APIRouter(prefix="/v1", tags=["profile"], responses=ERRORS)


def _profile(db: Session, user: User) -> UserProfile:
    p = db.execute(select(UserProfile).where(UserProfile.user_id == user.id)).scalar_one_or_none()
    if p is None:
        p = UserProfile(user_id=user.id)
        db.add(p)
        db.commit()
    return p


@router.get("/profile", response_model=ProfileOut)
def get_profile(user: User = Depends(current_user), db: Session = Depends(get_db)) -> UserProfile:
    return _profile(db, user)


@router.patch("/profile", response_model=ProfileOut, summary="Partial update. Send only changed fields; null clears a field")
def patch_profile(body: ProfilePatch, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> UserProfile:
    p = _profile(db, user)
    if body.base_revision is not None and body.base_revision != p.revision:
        raise Conflict("The profile changed on another device.", code="stale_revision", details={"current_revision": p.revision})
    changes = body.model_dump(exclude_unset=True, exclude={"base_revision"})
    list_fields = {"cuisines", "allergies", "dislikes", "medical_constraints", "equipment"}
    for k, v in changes.items():
        setattr(p, k, ([] if v is None else v) if k in list_fields else v)
    if k_changed := sorted(changes):
        p.revision += 1
        audit(db, user.id, "profile.updated", target_type="profile", details={"fields": k_changed, "revision": p.revision},
              request_id=rid(request))
    db.commit()
    return p


@router.get("/targets", response_model=TargetsOut, summary="Calorie and protein ranges from the deterministic engine")
def get_targets(user: User = Depends(current_user), db: Session = Depends(get_db)) -> dict:
    return reports.targets_dict(reports.targets_for(_profile(db, user)))


@router.get("/consents", response_model=list[ConsentOut])
def list_consents(user: User = Depends(current_user), db: Session = Depends(get_db)) -> list[ConsentOut]:
    state = consent_svc.consents(db, user.id)
    return [ConsentOut(kind=k, granted=state[k], description=d, policy_version=consent_svc.POLICY_VERSION)
            for k, d in consent_svc.KINDS.items()]


@router.put("/consents/{kind}", response_model=ConsentOut,
            summary="Grant or withdraw one consent. Withdrawing health_sync deletes synced summaries")
def put_consent(kind: ConsentKind, body: ConsentIn, request: Request, user: User = Depends(current_user),
                db: Session = Depends(get_db)) -> ConsentOut:
    if kind not in consent_svc.KINDS:
        raise NotFound("Unknown consent.", code="unknown_consent")
    consent_svc.set_consent(db, user.id, kind, body.granted, rid(request))
    return ConsentOut(kind=kind, granted=body.granted, description=consent_svc.KINDS[kind], policy_version=consent_svc.POLICY_VERSION)
