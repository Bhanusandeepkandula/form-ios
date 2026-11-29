from __future__ import annotations

from datetime import date, timedelta

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.deps import current_user, get_db
from app.models import User
from app.routers.common import ERRORS
from app.schemas.api import WeeklyReportOut
from app.services import reports

router = APIRouter(prefix="/v1/reports", tags=["reports"], responses=ERRORS)


@router.get("/weekly", response_model=WeeklyReportOut, summary="Deterministic weekly report from synced summaries")
def weekly(week_start: date | None = Query(default=None, description="Monday of the week. Defaults to the current week."),
           user: User = Depends(current_user), db: Session = Depends(get_db)) -> dict:
    today = date.today()
    start = week_start or (today - timedelta(days=today.weekday()))
    return reports.weekly_report(db, user.id, start)
