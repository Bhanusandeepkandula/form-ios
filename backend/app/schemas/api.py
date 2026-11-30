"""Request and response models for the public API. These drive contracts/openapi.json."""
from __future__ import annotations

import uuid
from datetime import date, datetime
from typing import Annotated, Any, Generic, Literal, TypeVar

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.ai.blocks import RecipeDraft

T = TypeVar("T")

Sex = Literal["male", "female", "unspecified"]
Activity = Literal["sedentary", "light", "moderate", "active", "veryActive"]
ConsentKind = Literal["ai_processing", "ai_health_sharing", "health_sync"]
PlanKind = Literal["meal_plan", "workout_plan", "schedule", "pantry", "grocery"]
MemoryCategory = Literal["preference", "dislike", "allergy", "schedule", "cooking", "budget", "equipment", "goal",
                         "habit", "decision", "other"]
HHMM = r"^([01]\d|2[0-3]):[0-5]\d$"


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class ErrorDetail(BaseModel):
    code: str = Field(examples=["validation_error"])
    message: str
    request_id: str | None = None
    details: Any = None


class ErrorResponse(BaseModel):
    error: ErrorDetail


class Page(BaseModel, Generic[T]):
    items: list[T]
    next_cursor: str | None = Field(default=None, description="Pass as ?cursor= to get the next page. Null at the end.")


# Auth

class AppleSignIn(Strict):
    identity_token: str = Field(min_length=20, max_length=8000)
    nonce: str | None = Field(default=None, max_length=200, description="The raw nonce whose SHA-256 was sent to Apple.")
    full_name: str | None = Field(default=None, max_length=120, description="Only sent by Apple on first sign in.")


class DevSignIn(Strict):
    handle: str = Field(min_length=3, max_length=64, pattern=r"^[a-z0-9_\-]+$")


class RefreshIn(Strict):
    refresh_token: str = Field(min_length=20, max_length=200)


class TokenOut(BaseModel):
    access_token: str
    token_type: Literal["bearer"] = "bearer"
    expires_in: int = Field(description="Access token lifetime in seconds.")
    refresh_token: str
    refresh_expires_in: int
    user_id: uuid.UUID
    is_new_user: bool = False


# Profile, consent, targets

class ProfileOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    revision: int
    display_name: str | None = None
    age_years: int | None = None
    sex: Sex | None = None
    height_cm: float | None = None
    weight_kg: float | None = None
    activity: Activity | None = None
    population: Literal["general", "asian"] | None = None
    experience: Literal["beginner", "intermediate", "advanced"] | None = None
    goal_weight_kg: float | None = None
    goal_deadline: date | None = None
    diet: str | None = None
    cuisines: list[str] = []
    allergies: list[str] = []
    dislikes: list[str] = []
    medical_constraints: list[str] = []
    kidney_function_confirmed: bool | None = None
    equipment: list[str] = []
    weekly_budget_usd: float | None = None
    sleep_start: str | None = None
    sleep_end: str | None = None
    timezone: str = "UTC"
    updated_at: datetime


class ProfilePatch(Strict):
    base_revision: int | None = Field(default=None, description="If set, the patch fails with 409 stale_revision when the profile changed.")
    display_name: str | None = Field(default=None, max_length=80)
    age_years: int | None = Field(default=None, ge=13, le=110)
    sex: Sex | None = None
    height_cm: float | None = Field(default=None, ge=90, le=250)
    weight_kg: float | None = Field(default=None, ge=25, le=400)
    activity: Activity | None = None
    population: Literal["general", "asian"] | None = None
    experience: Literal["beginner", "intermediate", "advanced"] | None = None
    goal_weight_kg: float | None = Field(default=None, ge=25, le=400)
    goal_deadline: date | None = None
    diet: str | None = Field(default=None, max_length=32)
    cuisines: list[str] | None = Field(default=None, max_length=20)
    allergies: list[str] | None = Field(default=None, max_length=30)
    dislikes: list[str] | None = Field(default=None, max_length=50)
    medical_constraints: list[str] | None = Field(default=None, max_length=30)
    kidney_function_confirmed: bool | None = None
    equipment: list[str] | None = Field(default=None, max_length=40)
    weekly_budget_usd: float | None = Field(default=None, ge=0, le=2000)
    sleep_start: str | None = Field(default=None, pattern=HHMM)
    sleep_end: str | None = Field(default=None, pattern=HHMM)
    timezone: str | None = Field(default=None, max_length=64)

    @field_validator("cuisines", "allergies", "dislikes", "medical_constraints", "equipment")
    @classmethod
    def _short_items(cls, v: list[str] | None) -> list[str] | None:
        if v is None:
            return v
        cleaned = [s.strip() for s in v if s and s.strip()]
        if any(len(s) > 60 for s in cleaned):
            raise ValueError("each item must be 60 characters or fewer")
        return cleaned


class ConsentOut(BaseModel):
    kind: ConsentKind
    granted: bool
    description: str
    policy_version: str


class ConsentIn(Strict):
    granted: bool


class Range(BaseModel):
    low: float
    high: float


class TargetsOut(BaseModel):
    available: bool
    missing: list[str]
    provenance: Literal["estimated"] = "estimated"
    bmi: float | None = None
    bmi_band: str | None = None
    bmr_kcal: Range | None = None
    tdee_kcal: Range | None = None
    calories_kcal: Range | None = None
    protein_g: Range | None = None
    protein_provisional: bool = True
    protein_withheld: bool = False
    notes: list[str] = []


# Health summaries (synced only with health_sync consent)

class DailySummaryIn(Strict):
    intake_kcal: float | None = Field(default=None, ge=0, le=20000)
    protein_g: float | None = Field(default=None, ge=0, le=1000)
    carbs_g: float | None = Field(default=None, ge=0, le=3000)
    fat_g: float | None = Field(default=None, ge=0, le=1000)
    fiber_g: float | None = Field(default=None, ge=0, le=300)
    steps: int | None = Field(default=None, ge=0, le=200000)
    active_energy_kcal: float | None = Field(default=None, ge=0, le=20000)
    sleep_minutes: int | None = Field(default=None, ge=0, le=1440)
    weight_kg: float | None = Field(default=None, ge=25, le=400)
    workouts_completed: int | None = Field(default=None, ge=0, le=20)
    water_ml: float | None = Field(default=None, ge=0, le=20000)
    exercise_minutes: int | None = Field(default=None, ge=0, le=1440, description="Completed workout minutes.")
    provenance: dict[str, Literal["measured", "estimated", "manual", "healthkit"]] = Field(
        default_factory=dict, description="Per field provenance, for example {\"weight_kg\": \"measured\"}.")


class DailySummaryOut(DailySummaryIn):
    model_config = ConfigDict(from_attributes=True, extra="ignore")
    day: date
    updated_at: datetime


# Plans and proposals

class PlanOut(BaseModel):
    kind: PlanKind
    revision: int
    data: dict[str, Any]
    updated_at: datetime | None = None


class PlanPut(Strict):
    base_revision: int = Field(ge=0)
    data: dict[str, Any]


class PlanRevisionOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    revision: int
    source: str
    proposal_id: uuid.UUID | None
    changes: list[dict[str, Any]]
    created_at: datetime


class ProposalChange(BaseModel):
    path: str = Field(description="Dotted path inside the plan document, for example days.2026-11-30.lunch")
    previous: Any = Field(description="Value at path when the proposal was made. Null if empty.")
    new: Any = Field(description="Value after accepting. Null removes the entry.")


class ProposalOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    kind: Literal["meal_replacement", "weekly_meal_plan", "workout_adjustment", "schedule_change", "grocery_list", "reminder"]
    plan_kind: PlanKind
    title: str
    status: Literal["pending", "accepted", "rejected", "expired", "stale"]
    reason: str
    trigger: str
    confidence: Literal["low", "moderate", "high"]
    warnings: list[str]
    changes: list[ProposalChange]
    base_revision: int
    result_revision: int | None
    expires_at: datetime
    created_at: datetime
    decided_at: datetime | None
    conversation_id: uuid.UUID | None


class ProposalDecisionOut(BaseModel):
    proposal: ProposalOut
    plan: PlanOut | None = None


# Coach

class CoachMessageIn(Strict):
    text: str = Field(min_length=1, max_length=4000)
    conversation_id: uuid.UUID | None = None
    deep: bool = Field(default=False, description="Route to the reasoning model (costs more).")
    lite: bool = Field(default=False, description="Route to the lite model (faster, lower cost). Ignored when deep is true.")


class MessageOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    conversation_id: uuid.UUID
    role: Literal["user", "assistant"]
    content: str
    status: str
    model: str | None
    prompt_version: str | None
    blocks: list[dict[str, Any]] = Field(default_factory=list, description="Cards after the text (coach reply schema v1).")
    created_at: datetime


class ConversationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    title: str | None
    created_at: datetime
    updated_at: datetime


class CoachReplyOut(BaseModel):
    """Non-streaming reply (POST /v1/coach/messages with Accept: application/json)."""

    conversation_id: uuid.UUID
    user_message_id: uuid.UUID
    assistant_message_id: uuid.UUID
    text: str
    proposals: list[ProposalOut]
    suggested_actions: list[dict[str, Any]]
    usage: dict[str, Any]
    prompt_version: str
    model: str
    reply: dict[str, Any] = Field(default_factory=dict,
                                  description="Structured reply {version, blocks}: the text first, then cards. See docs/revamp/AI_COACH.md.")


class MemoryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    category: str
    value: str
    source: Literal["user_stated", "inferred"]
    confidence: float
    confirmed: bool
    expires_at: datetime | None
    created_at: datetime
    updated_at: datetime


class MemoryIn(Strict):
    category: MemoryCategory
    value: str = Field(min_length=1, max_length=500)
    expires_at: datetime | None = None


class MemoryPatch(Strict):
    value: str | None = Field(default=None, min_length=1, max_length=500)
    category: MemoryCategory | None = None
    confirmed: bool | None = None
    expires_at: datetime | None = None


class MemorySettingsPatch(Strict):
    enabled: bool


class MemorySettingsOut(BaseModel):
    enabled: bool


# Foods and recipes

class FoodOut(BaseModel):
    fdc_id: int
    description: str
    data_type: str | None
    basis: str = Field(description="State the per-100 g values describe: raw, cooked, as_sold or unknown.")
    per_100g: dict[str, float | None]
    energy_basis: str | None
    source: str
    verified: bool
    fetched_at: str | None
    notes: list[str] = []


class FoodSearchOut(BaseModel):
    items: list[FoodOut]
    total_hits: int
    page: int
    source: Literal["fdc", "fdc_cache", "seed_fallback"]


class RecipeIngredientIn(Strict):
    name: str = Field(min_length=1, max_length=120)
    grams: float = Field(gt=0, le=20000)
    state: Literal["raw", "cooked"] = Field(description="State the grams were weighed in.")
    fdc_id: int | None = Field(default=None, ge=1)
    food_key: str | None = Field(default=None, max_length=64, description="Key from contracts/foods_seed.json.")
    yield_factor: float | None = Field(default=None, gt=0, le=10, description="Cooked weight / raw weight. Needed when state differs from the food data.")


class RecipeNutritionIn(Strict):
    ingredients: list[RecipeIngredientIn] = Field(min_length=1, max_length=60)
    servings: float = Field(default=1, gt=0, le=100)
    cooked_total_grams: float | None = Field(default=None, gt=0, le=50000)


class IngredientNutritionOut(BaseModel):
    name: str
    grams: float
    state: str
    grams_as_food_basis: float
    food: FoodOut
    nutrients: dict[str, float | None]
    assumptions: list[str]


class RecipeNutritionOut(BaseModel):
    provenance: Literal["calculated"] = "calculated"
    ingredients: list[IngredientNutritionOut]
    totals: dict[str, float | None]
    per_serving: dict[str, float | None]
    per_100g_cooked: dict[str, float | None] | None
    servings: float
    energy_kcal_from_macros: float
    energy_macro_difference: float | None
    energy_consistent: bool | None
    missing_nutrients: dict[str, list[str]]
    raw_weight_g: float
    assumptions: list[str]


class RecipeIn(Strict):
    name: str = Field(min_length=1, max_length=120)
    cuisine: str | None = Field(default=None, max_length=64)
    description: str | None = Field(default=None, max_length=1000)
    servings: float = Field(default=1, gt=0, le=100)
    ingredients: list[RecipeIngredientIn] = Field(default_factory=list, max_length=60)
    instructions: list[str] = Field(default_factory=list, max_length=60)


class RecipeOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    name: str
    cuisine: str | None
    description: str | None
    servings: float
    ingredients: list[dict[str, Any]]
    instructions: list[str]
    created_at: datetime
    updated_at: datetime


class RecipeGenerateIn(Strict):
    prompt: str = Field(min_length=1, max_length=300, description="What the person wants, treated as data")
    count: int = Field(default=3, ge=1, le=5)
    diet: Literal["nonVegetarian", "eggetarian", "vegetarian", "vegan", "pescatarian", "jain"] = "nonVegetarian"
    allergies: list[Literal["milk", "egg", "fish", "shellfish", "treeNut", "peanut", "wheat", "soy", "sesame",
                            "mustard", "celery", "lupin", "mollusc", "sulphite", "lactose"]] = Field(
        default_factory=list, max_length=15)
    preferences: list[Annotated[str, Field(min_length=1, max_length=600)]] = Field(
        default_factory=list, max_length=16,
        description="Constraint lines from FormCore RecipeDrafting.constraintLines (fixed vocabulary, the person's settings)")
    avoid: list[Annotated[str, Field(min_length=1, max_length=40)]] = Field(
        default_factory=list, max_length=12, description="Other allergies in the person's words, treated as data")
    dislikes: list[Annotated[str, Field(min_length=1, max_length=40)]] = Field(
        default_factory=list, max_length=12, description="Disliked ingredients in the person's words, treated as data")
    lite: bool = False


class RecipeGenerateOut(BaseModel):
    recipes: list[RecipeDraft]
    note: str | None = Field(description="Set when the model changed or declined part of the request")
    dropped: int = Field(description="Recipes left out because they failed validation")
    provenance: Literal["estimated"] = "estimated"
    saved: Literal[False] = Field(default=False, description="Nothing is saved. The app keeps the recipes the person adds.")
    model: str
    prompt_version: str


class RecipeImageIn(Strict):
    name: str = Field(min_length=1, max_length=120)
    cuisine: str = Field(default="", max_length=60)
    ingredients: list[Annotated[str, Field(min_length=1, max_length=80)]] = Field(default_factory=list, max_length=20)


class RecipeImageOut(BaseModel):
    image_base64: str = Field(description="One illustrative photo. Not stored by the server")
    mime_type: str
    label: Literal["AI image"] = "AI image"
    model: str
    prompt_version: str


class ImageJobIn(Strict):
    variant: Literal["thumbnail", "card", "detail", "prep"] = "detail"


class ImageJobOut(BaseModel):
    id: uuid.UUID
    recipe_id: uuid.UUID
    status: Literal["queued", "running", "succeeded", "failed"]
    variant: str
    cached: bool
    illustrative: bool = Field(default=True, description="Generated image. Never evidence of what was eaten.")
    image_url: str | None = Field(default=None, description="Expiring signed URL when succeeded.")
    url_expires_in: int | None = None
    error_code: str | None = None
    content_hash: str
    created_at: datetime


# Meal scan

class ScanNutritionRange(BaseModel):
    energy_kcal: Range | None
    protein_g: Range | None
    carbs_g: Range | None
    fat_g: Range | None
    fiber_g: Range | None
    source: str | None
    verified: bool


class ScanCandidate(BaseModel):
    name: str
    food_key: str | None
    grams: Range
    preparation: str
    confidence: float
    assumptions: list[str]
    may_contain_hidden_fat: bool
    estimated_nutrition: ScanNutritionRange | None = Field(description="Calculated from food data for the gram range. Null when no food match.")


class MealScanOut(BaseModel):
    scan_id: str
    status: Literal["needs_review"] = "needs_review"
    saved: Literal[False] = Field(default=False, description="Scans are never saved. The app logs the meal after review.")
    provenance: Literal["estimated"] = "estimated"
    candidates: list[ScanCandidate]
    clarifying_questions: list[str]
    overall_confidence: float
    notes: str
    model: str
    prompt_version: str


# Reports, export, health

class WeeklyReportOut(BaseModel):
    week_start: date
    week_end: date
    days_with_data: int
    provenance: Literal["calculated"] = "calculated"
    intake: dict[str, Any]
    activity: dict[str, Any]
    sleep: dict[str, Any]
    weight: dict[str, Any]
    targets: TargetsOut
    proposals: dict[str, int]
    notes: list[str]


class HealthOut(BaseModel):
    status: Literal["ok", "degraded"]
    version: str
    database: Literal["ok", "error"]
    redis: Literal["ok", "error", "disabled"]
    ai_configured: bool
    env: str
