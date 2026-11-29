"""Minimised daily health summaries, synced from the device only with health_sync consent."""
from __future__ import annotations

from datetime import date, timedelta

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.deps import current_user, get_db
from app.errors import ValidationFailed
from app.models import DailySummary, User
from app.routers.common import ERRORS
from app.schemas.api import DailySummaryIn, DailySummaryOut
from app.services.consent import require_consent

router = APIRouter(prefix="/v1/health", tags=["health data"], responses=ERRORS)


@router.put("/daily/{day}", response_model=DailySummaryOut, summary="Upsert the summary for one day (idempotent by date)")
def put_daily(day: date, body: DailySummaryIn, request: Request, user: User = Depends(current_user),
              db: Session = Depends(get_db)) -> DailySummary:
    require_consent(db, user.id, "health_sync")
    if day > date.today() + timedelta(days=1):
        raise ValidationFailed("Summaries cannot be in the future.", code="future_date")
    row = db.execute(select(DailySummary).where(DailySummary.user_id == user.id, DailySummary.day == day)).scalar_one_or_none()
    if row is None:
        row = DailySummary(user_id=user.id, day=day)
        db.add(row)
    for k, v in body.model_dump().items():
        setattr(row, k, v)
    db.commit()
    return row


@router.get("/daily", response_model=list[DailySummaryOut], summary="Summaries in a date range (max 92 days)")
def list_daily(date_from: date = Query(alias="from"), date_to: date = Query(alias="to"), user: User = Depends(current_user),
               db: Session = Depends(get_db)) -> list[DailySummary]:
    if date_to < date_from or (date_to - date_from).days > 91:
        raise ValidationFailed("Use a range of at most 92 days.", code="invalid_range")
    return list(db.execute(select(DailySummary).where(DailySummary.user_id == user.id, DailySummary.day >= date_from,
                                                      DailySummary.day <= date_to).order_by(DailySummary.day)).scalars())
