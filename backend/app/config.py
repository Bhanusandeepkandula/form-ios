"""Settings read from the environment (names match the repository .env.example).

Secrets are SecretStr so they never appear in reprs, logs or error messages.
"""
from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_DIR = BACKEND_DIR.parent
DEFAULT_PROMPTS_DIR = REPO_DIR / "prompts"
DEFAULT_SEED_PATH = REPO_DIR / "contracts" / "foods_seed.json"

INSECURE_DEV_SECRET = "dev-only-insecure-secret-change-me-0123456789"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore", case_sensitive=False)

    env: Literal["development", "test", "staging", "production"] = Field(default="production", alias="ENV")
    app_version: str = "0.3.0"

    # Database and cache
    database_url: str = Field(default="", alias="DATABASE_URL")
    redis_url: str = Field(default="", alias="REDIS_URL")

    # OpenAI (server side only)
    openai_api_key: SecretStr = Field(default=SecretStr(""), alias="OPENAI_API_KEY")
    openai_base_url: str = Field(default="", alias="OPENAI_BASE_URL")
    openai_coach_model: str = Field(default="gpt-6.2-sol", alias="OPENAI_COACH_MODEL")
    openai_reasoning_model: str = Field(default="gpt-6.2-astra", alias="OPENAI_REASONING_MODEL")
    openai_vision_model: str = Field(default="gpt-6.2-sol", alias="OPENAI_VISION_MODEL")
    openai_cheap_model: str = Field(default="gpt-6-luna", alias="OPENAI_CHEAP_MODEL")
    openai_image_model: str = Field(default="gpt-image-2.6-sunburst", alias="OPENAI_IMAGE_MODEL")
    openai_transcription_model: str = Field(default="gpt-transcribe", alias="OPENAI_TRANSCRIPTION_MODEL")
    openai_timeout_seconds: float = Field(default=60.0, alias="OPENAI_TIMEOUT_SECONDS")
    openai_max_attempts: int = Field(default=3, alias="OPENAI_MAX_ATTEMPTS")
    openai_backoff_base_seconds: float = Field(default=0.5, alias="OPENAI_BACKOFF_BASE_SECONDS")

    # Spending caps
    ai_monthly_budget_usd: float = Field(default=10.0, alias="AI_MONTHLY_BUDGET_USD")
    ai_user_monthly_budget_usd: float | None = Field(default=None, alias="AI_USER_MONTHLY_BUDGET_USD")
    ai_cheap_model_threshold: float = Field(default=0.8, alias="AI_CHEAP_MODEL_THRESHOLD")
    ai_image_cache_enabled: bool = Field(default=True, alias="AI_IMAGE_CACHE_ENABLED")
    coach_max_tool_rounds: int = Field(default=4, alias="COACH_MAX_TOOL_ROUNDS")
    coach_max_output_tokens: int = Field(default=1600, alias="COACH_MAX_OUTPUT_TOKENS")
    coach_history_messages: int = Field(default=20, alias="COACH_HISTORY_MESSAGES")

    # Auth
    jwt_secret: SecretStr = Field(default=SecretStr(INSECURE_DEV_SECRET), alias="JWT_SECRET")
    jwt_issuer: str = Field(default="form-api", alias="JWT_ISSUER")
    jwt_audience: str = Field(default="form-ios", alias="JWT_AUDIENCE")
    access_token_ttl_seconds: int = Field(default=900, alias="ACCESS_TOKEN_TTL_SECONDS")
    refresh_token_ttl_days: int = Field(default=30, alias="REFRESH_TOKEN_TTL_DAYS")
    apple_bundle_id: str = Field(default="app.form.coach", alias="APPLE_BUNDLE_ID")
    apple_jwks_url: str = Field(default="https://appleid.apple.com/auth/keys", alias="APPLE_JWKS_URL")
    apple_issuer: str = "https://appleid.apple.com"

    # Limits
    max_json_body_bytes: int = Field(default=256 * 1024, alias="MAX_JSON_BODY_BYTES")
    max_upload_bytes: int = Field(default=8 * 1024 * 1024, alias="MAX_UPLOAD_BYTES")
    rate_limit_default_per_minute: int = Field(default=120, alias="RATE_LIMIT_DEFAULT_PER_MINUTE")
    rate_limit_ai_per_minute: int = Field(default=12, alias="RATE_LIMIT_AI_PER_MINUTE")
    rate_limit_auth_per_minute: int = Field(default=20, alias="RATE_LIMIT_AUTH_PER_MINUTE")
    proposal_ttl_hours: int = Field(default=48, alias="PROPOSAL_TTL_HOURS")
    idempotency_ttl_hours: int = Field(default=24, alias="IDEMPOTENCY_TTL_HOURS")

    # Storage (S3 compatible, e.g. MinIO). Empty endpoint means local disk with signed URLs.
    storage_endpoint: str = Field(default="", alias="STORAGE_ENDPOINT")
    storage_bucket: str = Field(default="form-private", alias="STORAGE_BUCKET")
    storage_public_endpoint: str = Field(default="", alias="STORAGE_PUBLIC_ENDPOINT")  # host the phone can reach, for signed URLs
    storage_access_key: SecretStr = Field(default=SecretStr(""), alias="STORAGE_ACCESS_KEY")
    storage_secret_key: SecretStr = Field(default=SecretStr(""), alias="STORAGE_SECRET_KEY")
    storage_region: str = Field(default="us-east-1", alias="STORAGE_REGION")
    storage_sse: str = Field(default="", alias="STORAGE_SSE")  # e.g. AES256 when the server has KMS configured
    storage_local_dir: str = Field(default=str(BACKEND_DIR / ".data" / "media"), alias="STORAGE_LOCAL_DIR")
    signed_url_ttl_seconds: int = Field(default=900, alias="SIGNED_URL_TTL_SECONDS")
    public_base_url: str = Field(default="http://localhost:8000", alias="PUBLIC_BASE_URL")

    # USDA FoodData Central
    usda_fdc_api_key: SecretStr = Field(default=SecretStr(""), alias="USDA_FDC_API_KEY")
    usda_fdc_base_url: str = Field(default="https://api.nal.usda.gov/fdc/v1", alias="USDA_FDC_BASE_URL")
    fdc_cache_ttl_days: int = Field(default=30, alias="FDC_CACHE_TTL_DAYS")

    prompts_dir: str = Field(default=str(DEFAULT_PROMPTS_DIR), alias="PROMPTS_DIR")
    foods_seed_path: str = Field(default=str(DEFAULT_SEED_PATH), alias="FOODS_SEED_PATH")
    log_level: str = Field(default="INFO", alias="LOG_LEVEL")

    @model_validator(mode="after")
    def _check(self) -> "Settings":
        if not self.database_url:
            self.database_url = "sqlite:///" + str(BACKEND_DIR / ".data" / "form.db")
        if self.env in ("production", "staging"):
            secret = self.jwt_secret.get_secret_value()
            if secret == INSECURE_DEV_SECRET or len(secret) < 32:
                raise ValueError("JWT_SECRET must be set to a random value of at least 32 characters outside development")
        return self

    @property
    def is_development(self) -> bool:
        return self.env == "development"

    @property
    def user_budget_usd(self) -> float:
        return self.ai_user_monthly_budget_usd if self.ai_user_monthly_budget_usd is not None else self.ai_monthly_budget_usd

    @property
    def fdc_key(self) -> str:
        return self.usda_fdc_api_key.get_secret_value() or "DEMO_KEY"


@lru_cache
def get_settings() -> Settings:
    return Settings()
