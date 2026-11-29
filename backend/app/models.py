"""ORM models. UUID primary keys, UTC timestamps, every user-owned row carries user_id with ON DELETE CASCADE."""
from __future__ import annotations

import uuid
from datetime import date, datetime

from sqlalchemy import (
    Boolean,
    Date,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
    Uuid,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base, JSONType, UTCDateTime, new_id, utcnow


def _owner_fk(nullable: bool = False, ondelete: str = "CASCADE") -> Mapped:
    return mapped_column(Uuid, ForeignKey("users.id", ondelete=ondelete), nullable=nullable, index=True)


class TimestampMixin:
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, onupdate=utcnow, nullable=False)


class User(TimestampMixin, Base):
    __tablename__ = "users"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    apple_sub: Mapped[str | None] = mapped_column(String(255), unique=True, nullable=True)
    dev_handle: Mapped[str | None] = mapped_column(String(64), unique=True, nullable=True)
    memory_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    last_login_at: Mapped[datetime | None] = mapped_column(UTCDateTime, nullable=True)

    profile: Mapped["UserProfile | None"] = relationship(back_populates="user", uselist=False, cascade="all, delete-orphan", passive_deletes=True)


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    family_id: Mapped[uuid.UUID] = mapped_column(Uuid, nullable=False, index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(UTCDateTime, nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(UTCDateTime, nullable=True)
    revoked_at: Mapped[datetime | None] = mapped_column(UTCDateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class UserProfile(TimestampMixin, Base):
    __tablename__ = "user_profiles"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = mapped_column(Uuid, ForeignKey("users.id", ondelete="CASCADE"), unique=True, nullable=False)
    revision: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    display_name: Mapped[str | None] = mapped_column(String(80))
    age_years: Mapped[int | None] = mapped_column(Integer)
    sex: Mapped[str | None] = mapped_column(String(16))  # male | female | unspecified (equation choice)
    height_cm: Mapped[float | None] = mapped_column(Float)
    weight_kg: Mapped[float | None] = mapped_column(Float)
    activity: Mapped[str | None] = mapped_column(String(16))
    population: Mapped[str | None] = mapped_column(String(16))  # general | asian (BMI action points)
    experience: Mapped[str | None] = mapped_column(String(16))
    goal_weight_kg: Mapped[float | None] = mapped_column(Float)
    goal_deadline: Mapped[date | None] = mapped_column(Date)
    diet: Mapped[str | None] = mapped_column(String(32))
    cuisines: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    allergies: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    dislikes: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    medical_constraints: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    kidney_function_confirmed: Mapped[bool | None] = mapped_column(Boolean)
    equipment: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    weekly_budget_usd: Mapped[float | None] = mapped_column(Float)
    sleep_start: Mapped[str | None] = mapped_column(String(5))
    sleep_end: Mapped[str | None] = mapped_column(String(5))
    timezone: Mapped[str] = mapped_column(String(64), default="UTC", nullable=False)

    user: Mapped[User] = relationship(back_populates="profile")


class Consent(TimestampMixin, Base):
    __tablename__ = "consents"
    __table_args__ = (UniqueConstraint("user_id", "kind", name="uq_consents_user_kind"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    kind: Mapped[str] = mapped_column(String(32), nullable=False)  # ai_processing | ai_health_sharing | health_sync
    granted: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    policy_version: Mapped[str] = mapped_column(String(32), nullable=False)


class DailySummary(TimestampMixin, Base):
    """Minimised per-day health summary the device syncs only with health_sync consent."""

    __tablename__ = "daily_summaries"
    __table_args__ = (UniqueConstraint("user_id", "day", name="uq_daily_summaries_user_day"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    day: Mapped[date] = mapped_column(Date, nullable=False)
    intake_kcal: Mapped[float | None] = mapped_column(Float)
    protein_g: Mapped[float | None] = mapped_column(Float)
    carbs_g: Mapped[float | None] = mapped_column(Float)
    fat_g: Mapped[float | None] = mapped_column(Float)
    fiber_g: Mapped[float | None] = mapped_column(Float)
    steps: Mapped[int | None] = mapped_column(Integer)
    active_energy_kcal: Mapped[float | None] = mapped_column(Float)
    sleep_minutes: Mapped[int | None] = mapped_column(Integer)
    weight_kg: Mapped[float | None] = mapped_column(Float)
    workouts_completed: Mapped[int | None] = mapped_column(Integer)
    water_ml: Mapped[float | None] = mapped_column(Float)
    exercise_minutes: Mapped[int | None] = mapped_column(Integer)
    provenance: Mapped[dict] = mapped_column(JSONType, default=dict, nullable=False)


class Plan(TimestampMixin, Base):
    __tablename__ = "plans"
    __table_args__ = (UniqueConstraint("user_id", "kind", name="uq_plans_user_kind"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    kind: Mapped[str] = mapped_column(String(24), nullable=False)  # meal_plan | workout_plan | schedule | pantry | grocery
    revision: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    data: Mapped[dict] = mapped_column(JSONType, default=dict, nullable=False)


class PlanRevision(Base):
    __tablename__ = "plan_revisions"
    __table_args__ = (UniqueConstraint("plan_id", "revision", name="uq_plan_revisions_plan_revision"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    plan_id: Mapped[uuid.UUID] = mapped_column(Uuid, ForeignKey("plans.id", ondelete="CASCADE"), nullable=False, index=True)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    revision: Mapped[int] = mapped_column(Integer, nullable=False)
    source: Mapped[str] = mapped_column(String(24), nullable=False)  # device_sync | proposal
    proposal_id: Mapped[uuid.UUID | None] = mapped_column(Uuid, ForeignKey("plan_change_proposals.id", ondelete="SET NULL"))
    changes: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class AgentConversation(TimestampMixin, Base):
    __tablename__ = "agent_conversations"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    title: Mapped[str | None] = mapped_column(String(120))


class AgentMessage(Base):
    __tablename__ = "agent_messages"
    __table_args__ = (Index("ix_agent_messages_conv_created", "conversation_id", "created_at"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    conversation_id: Mapped[uuid.UUID] = mapped_column(Uuid, ForeignKey("agent_conversations.id", ondelete="CASCADE"), nullable=False)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    role: Mapped[str] = mapped_column(String(16), nullable=False)  # user | assistant
    content: Mapped[str] = mapped_column(Text, default="", nullable=False)
    status: Mapped[str] = mapped_column(String(16), default="complete", nullable=False)  # complete | streaming | cancelled | error
    model: Mapped[str | None] = mapped_column(String(64))
    prompt_version: Mapped[str | None] = mapped_column(String(32))
    input_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    output_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    cost_usd: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    # Structured cards after the text (app/ai/blocks.py, schema version 1). Empty for user messages.
    blocks: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class AgentMemory(TimestampMixin, Base):
    __tablename__ = "agent_memories"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    category: Mapped[str] = mapped_column(String(32), nullable=False)
    value: Mapped[str] = mapped_column(String(500), nullable=False)
    source: Mapped[str] = mapped_column(String(16), nullable=False)  # user_stated | inferred
    confidence: Mapped[float] = mapped_column(Float, default=1.0, nullable=False)
    confirmed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    expires_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    conversation_id: Mapped[uuid.UUID | None] = mapped_column(Uuid, ForeignKey("agent_conversations.id", ondelete="SET NULL"))


class AgentToolExecution(Base):
    __tablename__ = "agent_tool_executions"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    conversation_id: Mapped[uuid.UUID | None] = mapped_column(Uuid, ForeignKey("agent_conversations.id", ondelete="CASCADE"), index=True)
    message_id: Mapped[uuid.UUID | None] = mapped_column(Uuid, ForeignKey("agent_messages.id", ondelete="SET NULL"))
    tool_name: Mapped[str] = mapped_column(String(64), nullable=False)
    call_id: Mapped[str] = mapped_column(String(128), nullable=False)
    arguments: Mapped[dict] = mapped_column(JSONType, default=dict, nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False)  # ok | error | denied
    error_code: Mapped[str | None] = mapped_column(String(64))
    result_keys: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    consent_snapshot: Mapped[dict] = mapped_column(JSONType, default=dict, nullable=False)
    duration_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class PlanChangeProposal(Base):
    __tablename__ = "plan_change_proposals"
    __table_args__ = (Index("ix_proposals_user_status", "user_id", "status"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    conversation_id: Mapped[uuid.UUID | None] = mapped_column(Uuid, ForeignKey("agent_conversations.id", ondelete="SET NULL"))
    tool_execution_id: Mapped[uuid.UUID | None] = mapped_column(Uuid, ForeignKey("agent_tool_executions.id", ondelete="SET NULL"))
    kind: Mapped[str] = mapped_column(String(32), nullable=False)
    plan_kind: Mapped[str] = mapped_column(String(24), nullable=False)
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    changes: Mapped[list] = mapped_column(JSONType, nullable=False)  # [{path, previous, new}]
    reason: Mapped[str] = mapped_column(String(1000), nullable=False)
    trigger: Mapped[str] = mapped_column(String(32), default="coach_chat", nullable=False)
    confidence: Mapped[str] = mapped_column(String(16), default="moderate", nullable=False)
    warnings: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    base_revision: Mapped[int] = mapped_column(Integer, nullable=False)
    status: Mapped[str] = mapped_column(String(16), default="pending", nullable=False)  # pending|accepted|rejected|expired|stale
    expires_at: Mapped[datetime] = mapped_column(UTCDateTime, nullable=False)
    decided_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    result_revision: Mapped[int | None] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class AuditEvent(Base):
    __tablename__ = "audit_events"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID | None] = _owner_fk(nullable=True)
    action: Mapped[str] = mapped_column(String(64), nullable=False)
    target_type: Mapped[str | None] = mapped_column(String(32))
    target_id: Mapped[str | None] = mapped_column(String(64))
    details: Mapped[dict] = mapped_column(JSONType, default=dict, nullable=False)
    request_id: Mapped[str | None] = mapped_column(String(64))
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class AiUsage(Base):
    """Token and cost ledger. user_id is kept NULL after account deletion so the global cap stays accurate."""

    __tablename__ = "ai_usage"
    __table_args__ = (Index("ix_ai_usage_created", "created_at"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID | None] = _owner_fk(nullable=True, ondelete="SET NULL")
    feature: Mapped[str] = mapped_column(String(32), nullable=False)  # coach | meal_scan | recipe_image
    model: Mapped[str] = mapped_column(String(64), nullable=False)
    input_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    cached_input_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    output_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    images: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    cost_usd: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    succeeded: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class AiModelPrice(Base):
    """Per-model price table (USD). Seeded by migration; edit rows to match the live pricing page."""

    __tablename__ = "ai_model_prices"
    model: Mapped[str] = mapped_column(String(64), primary_key=True)
    input_usd_per_mtok: Mapped[float] = mapped_column(Float, nullable=False)
    cached_input_usd_per_mtok: Mapped[float] = mapped_column(Float, nullable=False)
    output_usd_per_mtok: Mapped[float] = mapped_column(Float, nullable=False)
    image_usd_each: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    source: Mapped[str] = mapped_column(String(200), nullable=False)
    updated_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class Recipe(TimestampMixin, Base):
    __tablename__ = "recipes"
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    cuisine: Mapped[str | None] = mapped_column(String(64))
    description: Mapped[str | None] = mapped_column(String(1000))
    servings: Mapped[float] = mapped_column(Float, default=1.0, nullable=False)
    ingredients: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)
    instructions: Mapped[list] = mapped_column(JSONType, default=list, nullable=False)


class ImageJob(TimestampMixin, Base):
    __tablename__ = "image_jobs"
    __table_args__ = (Index("ix_image_jobs_hash", "content_hash"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    recipe_id: Mapped[uuid.UUID] = mapped_column(Uuid, ForeignKey("recipes.id", ondelete="CASCADE"), nullable=False, index=True)
    content_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    variant: Mapped[str] = mapped_column(String(16), nullable=False)
    status: Mapped[str] = mapped_column(String(16), default="queued", nullable=False)  # queued|running|succeeded|failed
    storage_key: Mapped[str | None] = mapped_column(String(200))
    cached: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    model: Mapped[str] = mapped_column(String(64), nullable=False)
    prompt_version: Mapped[str] = mapped_column(String(32), nullable=False)
    attempts: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    error_code: Mapped[str | None] = mapped_column(String(64))


class FdcCache(Base):
    """Shared cache of public USDA FDC responses (not user data)."""

    __tablename__ = "fdc_cache"
    key: Mapped[str] = mapped_column(String(200), primary_key=True)
    payload: Mapped[dict] = mapped_column(JSONType, nullable=False)
    fetched_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


class IdempotencyRecord(Base):
    __tablename__ = "idempotency_records"
    __table_args__ = (UniqueConstraint("user_id", "key", name="uq_idempotency_user_key"),)
    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    user_id: Mapped[uuid.UUID] = _owner_fk()
    key: Mapped[str] = mapped_column(String(128), nullable=False)
    method: Mapped[str] = mapped_column(String(8), nullable=False)
    path: Mapped[str] = mapped_column(String(200), nullable=False)
    request_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    status_code: Mapped[int] = mapped_column(Integer, nullable=False)
    response_body: Mapped[dict] = mapped_column(JSONType, nullable=False)
    created_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


USER_OWNED_MODELS = [
    RefreshToken, UserProfile, Consent, DailySummary, Plan, PlanRevision, AgentConversation, AgentMessage,
    AgentMemory, AgentToolExecution, PlanChangeProposal, AuditEvent, Recipe, ImageJob, IdempotencyRecord,
]
