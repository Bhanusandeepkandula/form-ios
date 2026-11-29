from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy import text

from app.deps import Services, services
from app.ratelimit import RedisRateLimiter
from app.schemas.api import HealthOut

router = APIRouter(tags=["health"])


@router.get("/healthz", response_model=HealthOut, summary="Liveness and dependency check")
def healthz(svc: Services = Depends(services)) -> HealthOut:
    db_ok = "ok"
    try:
        with svc.db.engine.connect() as conn:
            conn.execute(text("SELECT 1"))
    except Exception:  # noqa: BLE001
        db_ok = "error"
    redis_state = "disabled"
    if isinstance(svc.limiter, RedisRateLimiter):
        try:
            svc.limiter._redis.ping()
            redis_state = "ok"
        except Exception:  # noqa: BLE001
            redis_state = "error"
    status = "ok" if db_ok == "ok" and redis_state != "error" else "degraded"
    return HealthOut(status=status, version=svc.settings.app_version, database=db_ok, redis=redis_state,
                     ai_configured=svc.ai is not None, env=svc.settings.env)
