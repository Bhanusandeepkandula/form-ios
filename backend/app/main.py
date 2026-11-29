"""FORM API application factory."""
from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import inspect

from app.ai.budget import seed_prices
from app.ai.client import AIClient, OpenAIResponsesClient
from app.config import Settings, get_settings
from app.db import Database
from app.deps import Services
from app.errors import install_error_handlers
from app.logging_setup import configure_logging
from app.middleware import RequestContextMiddleware
from app.ratelimit import RateLimiter, build_rate_limiter
from app.routers import account, auth, coach, foods, health, health_data, meals, plans, profile, proposals, recipes, reports
from app.security.apple import AppleJWKSVerifier, AppleTokenVerifier, http_jwks_fetcher
from app.services.fdc import FdcClient
from app.services.storage import Storage, build_storage

log = logging.getLogger("form.app")

UPLOAD_PATHS = (r"/v1/meals/scan",)


def build_services(settings: Settings, *, db: Database | None = None, apple: AppleTokenVerifier | None = None,
                   ai: AIClient | None | bool = True, fdc: FdcClient | None = None, limiter: RateLimiter | None = None,
                   storage: Storage | None = None) -> Services:
    if ai is True:
        key = settings.openai_api_key.get_secret_value()
        ai = OpenAIResponsesClient(api_key=key, base_url=settings.openai_base_url,
                                   timeout_seconds=settings.openai_timeout_seconds) if key else None
    return Services(
        settings=settings,
        db=db or Database(settings.database_url),
        apple=apple or AppleJWKSVerifier(audience=settings.apple_bundle_id, issuer=settings.apple_issuer,
                                         fetcher=http_jwks_fetcher(settings.apple_jwks_url)),
        ai=ai or None,
        fdc=fdc or FdcClient(base_url=settings.usda_fdc_base_url, api_key=settings.fdc_key, cache_ttl_days=settings.fdc_cache_ttl_days),
        limiter=limiter or build_rate_limiter(settings.redis_url),
        storage=storage or build_storage(settings),
    )


def create_app(settings: Settings | None = None, services: Services | None = None) -> FastAPI:
    settings = settings or (services.settings if services else get_settings())
    configure_logging(settings.log_level)
    svc = services or build_services(settings)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        if settings.is_development and svc.db.url.startswith("sqlite"):
            svc.db.create_all()  # convenience for local runs; production uses `alembic upgrade head`
        if hasattr(svc.storage, "ensure_bucket"):
            try:
                svc.storage.ensure_bucket()
            except Exception:  # noqa: BLE001  (storage down: images fail, everything else works)
                log.warning("object storage unavailable at startup", extra={"event": "storage_unavailable"})
        if inspect(svc.db.engine).has_table("ai_model_prices"):
            with svc.db.session() as s:
                seed_prices(s)
        log.info("startup", extra={"event": "startup", "code": settings.env})
        yield

    app = FastAPI(
        title="FORM API",
        version=settings.app_version,
        summary="Backend for the FORM iOS coach: auth, AI coach proxy, proposals, food data, recipe images.",
        description="All routes except /healthz and /v1/auth/* need `Authorization: Bearer <access_token>`. "
                    "Errors use one envelope: {\"error\": {\"code\", \"message\", \"request_id\", \"details\"}}.",
        lifespan=lifespan,
        docs_url="/docs",
        redoc_url=None,
    )
    app.state.services = svc
    install_error_handlers(app)
    if settings.is_development:
        app.add_middleware(CORSMiddleware, allow_origins=["http://localhost:3000"], allow_methods=["*"], allow_headers=["*"])
    app.add_middleware(RequestContextMiddleware, max_json_bytes=settings.max_json_body_bytes,
                       max_upload_bytes=settings.max_upload_bytes, upload_paths=UPLOAD_PATHS)
    for r in (health, auth, profile, health_data, plans, proposals, coach, meals, foods, recipes, reports, account):
        app.include_router(r.router)
    return app

