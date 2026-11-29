from __future__ import annotations

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import JSONResponse
from sqlalchemy.orm import Session

from app.deps import Services, current_user, get_db, services
from app.errors import ValidationFailed
from app.models import User
from app.routers.common import ERRORS, rid
from app.services.export import delete_account, export_user

router = APIRouter(prefix="/v1", tags=["account"], responses=ERRORS)


@router.post("/data/export", summary="Download everything the server stores about you as JSON")
def export(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)) -> JSONResponse:
    return JSONResponse(export_user(db, user, rid(request)),
                        headers={"Content-Disposition": 'attachment; filename="form-export.json"', "Cache-Control": "no-store"})


@router.delete("/account", status_code=204, summary="Delete the account and all data. Requires ?confirm=true")
def delete(request: Request, confirm: bool = Query(False), user: User = Depends(current_user), svc: Services = Depends(services),
           db: Session = Depends(get_db)) -> None:
    if not confirm:
        raise ValidationFailed("Pass confirm=true to delete the account.", code="confirmation_required")
    delete_account(db, svc, user, rid(request))
