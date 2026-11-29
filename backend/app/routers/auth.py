"""Sign in with Apple, refresh rotation, logout, and a development-only login."""
from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import utcnow
from app.deps import Services, auth_rate_limit, get_db, services
from app.errors import NotFound
from app.models import User, UserProfile
from app.routers.common import ERRORS, rid
from app.schemas.api import AppleSignIn, DevSignIn, RefreshIn, TokenOut
from app.security import tokens
from app.services.audit import audit

router = APIRouter(prefix="/v1/auth", tags=["auth"], responses=ERRORS, dependencies=[Depends(auth_rate_limit)])


def _session_for(db: Session, svc: Services, user: User, is_new: bool) -> TokenOut:
    user.last_login_at = utcnow()
    pair = tokens.issue_token_pair(db, svc.settings, user.id)
    db.commit()
    return TokenOut(access_token=pair.access_token, expires_in=pair.expires_in, refresh_token=pair.refresh_token,
                    refresh_expires_in=pair.refresh_expires_in, user_id=user.id, is_new_user=is_new)


def _new_user(db: Session, **kw) -> User:
    user = User(**kw)
    user.profile = UserProfile()
    db.add(user)
    db.flush()
    return user


@router.post("/apple", response_model=TokenOut, summary="Exchange an Apple identity token for FORM tokens")
def sign_in_apple(body: AppleSignIn, request: Request, svc: Services = Depends(services), db: Session = Depends(get_db)) -> TokenOut:
    identity = svc.apple.verify(body.identity_token, nonce=body.nonce)
    user = db.execute(select(User).where(User.apple_sub == identity.sub)).scalar_one_or_none()
    is_new = user is None
    if user is None:
        user = _new_user(db, apple_sub=identity.sub)
        if body.full_name and user.profile is not None:
            user.profile.display_name = body.full_name[:80]
    audit(db, user.id, "auth.sign_in", details={"method": "apple", "new": is_new}, request_id=rid(request))
    return _session_for(db, svc, user, is_new)


@router.post("/dev", response_model=TokenOut, summary="Development only: sign in with a handle (ENV=development)")
def sign_in_dev(body: DevSignIn, request: Request, svc: Services = Depends(services), db: Session = Depends(get_db)) -> TokenOut:
    if not svc.settings.is_development:
        raise NotFound("Not found.", code="not_found")
    user = db.execute(select(User).where(User.dev_handle == body.handle)).scalar_one_or_none()
    is_new = user is None
    if user is None:
        user = _new_user(db, dev_handle=body.handle)
    audit(db, user.id, "auth.sign_in", details={"method": "dev", "new": is_new}, request_id=rid(request))
    return _session_for(db, svc, user, is_new)


@router.post("/refresh", response_model=TokenOut, summary="Rotate a refresh token. Reusing an old one revokes the session")
def refresh(body: RefreshIn, svc: Services = Depends(services), db: Session = Depends(get_db)) -> TokenOut:
    user_id, pair = tokens.rotate_refresh_token(db, svc.settings, body.refresh_token)
    return TokenOut(access_token=pair.access_token, expires_in=pair.expires_in, refresh_token=pair.refresh_token,
                    refresh_expires_in=pair.refresh_expires_in, user_id=user_id)


@router.post("/logout", status_code=204, summary="Revoke the refresh token and its whole rotation family")
def logout(body: RefreshIn, db: Session = Depends(get_db)) -> None:
    tokens.revoke_refresh_token(db, body.refresh_token)
