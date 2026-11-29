"""Meal photo scan. Returns candidates for review; nothing is ever saved by this route."""
from __future__ import annotations

from fastapi import APIRouter, Depends, File, Form, Header, Request, UploadFile
from sqlalchemy.orm import Session

from app.ai.client import AIClient
from app.ai.scan import scan_meal
from app.deps import Services, ai_rate_limit, current_user, get_db, require_ai, services
from app.errors import ApiError
from app.models import User
from app.routers.common import ERRORS, idempotent, rid
from app.schemas.api import MealScanOut
from app.services.consent import require_consent
from app.services.idempotency import fingerprint

router = APIRouter(prefix="/v1/meals", tags=["meals"], responses={**ERRORS, 415: ERRORS[422], 502: ERRORS[503]})


@router.post("/scan", response_model=MealScanOut, dependencies=[Depends(ai_rate_limit)],
             summary="Estimate foods in a photo for review. Never saved; the app logs after the person confirms")
def scan(request: Request, image: UploadFile = File(description="JPEG, PNG, WebP or HEIC, up to MAX_UPLOAD_BYTES"),
         note: str | None = Form(default=None, max_length=500, description="Optional note, treated as data"),
         idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
         user: User = Depends(current_user), svc: Services = Depends(services), ai: AIClient = Depends(require_ai),
         db: Session = Depends(get_db)):
    require_consent(db, user.id, "ai_processing")
    data = image.file.read(svc.settings.max_upload_bytes + 1)
    if len(data) > svc.settings.max_upload_bytes:
        raise ApiError("The photo is too large.", code="payload_too_large", status_code=413)

    def compute():
        return 200, scan_meal(db, svc.settings, ai, user.id, data, note, rid(request))

    return idempotent(db, request, user, idempotency_key, fingerprint(data, note or ""), compute, svc.settings.idempotency_ttl_hours)
