"""Token cost tracking per model and monthly spending caps (per user and global).

Prices live in the ai_model_prices table (seeded by the initial migration from DEFAULT_PRICES). The seed
values are placeholders marked verified=false: re-check https://platform.openai.com/pricing before launch
and update the rows. Unknown models are charged at the most expensive configured rate so caps stay safe.
"""
from __future__ import annotations

import logging
import uuid
from dataclasses import dataclass
from datetime import datetime, timezone

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.ai.client import Usage
from app.config import Settings
from app.db import utcnow
from app.errors import BudgetExceeded
from app.models import AiModelPrice, AiUsage

log = logging.getLogger("form.ai.budget")

PRICE_SOURCE = "placeholder, not verified against the live pricing page"

# model: (input $/Mtok, cached input $/Mtok, output $/Mtok, $ per image)
DEFAULT_PRICES: dict[str, tuple[float, float, float, float]] = {
    "gpt-6.2-sol": (2.50, 0.25, 15.00, 0.0),
    "gpt-6.2-astra": (5.00, 0.50, 30.00, 0.0),
    "gpt-6-luna": (0.30, 0.03, 2.40, 0.0),
    "gpt-image-2.6-sunburst": (5.00, 1.25, 40.00, 0.08),
    "gpt-transcribe": (2.50, 0.25, 10.00, 0.0),
}


@dataclass
class Price:
    model: str
    input: float
    cached_input: float
    output: float
    image: float

    def cost(self, usage: Usage) -> float:
        uncached = max(0, usage.input_tokens - usage.cached_input_tokens)
        return round(uncached * self.input / 1e6 + usage.cached_input_tokens * self.cached_input / 1e6
                     + usage.output_tokens * self.output / 1e6 + usage.images * self.image, 6)


def seed_prices(db: Session) -> None:
    existing = {m for (m,) in db.execute(select(AiModelPrice.model))}
    for model, (i, c, o, img) in DEFAULT_PRICES.items():
        if model not in existing:
            db.add(AiModelPrice(model=model, input_usd_per_mtok=i, cached_input_usd_per_mtok=c, output_usd_per_mtok=o,
                                image_usd_each=img, verified=False, source=PRICE_SOURCE))
    db.commit()


def price_for(db: Session, model: str) -> Price:
    row = db.get(AiModelPrice, model)
    if row is not None:
        return Price(model, row.input_usd_per_mtok, row.cached_input_usd_per_mtok, row.output_usd_per_mtok, row.image_usd_each)
    rows = list(db.execute(select(AiModelPrice)).scalars())
    log.warning("no price configured for model, charging the highest configured rate", extra={"model": model})
    if not rows:
        i, c, o, img = max(DEFAULT_PRICES.values(), key=lambda p: p[2])
        return Price(model, i, c, o, img)
    return Price(model, max(r.input_usd_per_mtok for r in rows), max(r.cached_input_usd_per_mtok for r in rows),
                 max(r.output_usd_per_mtok for r in rows), max(r.image_usd_each for r in rows))


def month_start(now: datetime | None = None) -> datetime:
    now = now or utcnow()
    return datetime(now.year, now.month, 1, tzinfo=timezone.utc)


def next_month_start(now: datetime | None = None) -> datetime:
    s = month_start(now)
    return datetime(s.year + (s.month == 12), 1 if s.month == 12 else s.month + 1, 1, tzinfo=timezone.utc)


def spent(db: Session, user_id: uuid.UUID | None) -> float:
    q = select(func.coalesce(func.sum(AiUsage.cost_usd), 0.0)).where(AiUsage.created_at >= month_start())
    if user_id is not None:
        q = q.where(AiUsage.user_id == user_id)
    return float(db.execute(q).scalar_one())


@dataclass
class BudgetStatus:
    user_spent: float
    user_cap: float
    global_spent: float
    global_cap: float

    @property
    def fraction_used(self) -> float:
        fu = self.user_spent / self.user_cap if self.user_cap > 0 else 1.0
        fg = self.global_spent / self.global_cap if self.global_cap > 0 else 1.0
        return max(fu, fg)


def status(db: Session, settings: Settings, user_id: uuid.UUID) -> BudgetStatus:
    return BudgetStatus(spent(db, user_id), settings.user_budget_usd, spent(db, None), settings.ai_monthly_budget_usd)


def ensure_within_budget(db: Session, settings: Settings, user_id: uuid.UUID, estimated_cost: float) -> BudgetStatus:
    """Refuse a call whose worst-case cost would cross either monthly cap."""
    st = status(db, settings, user_id)
    resets = next_month_start().isoformat()
    if st.global_spent + estimated_cost > st.global_cap:
        raise BudgetExceeded("The monthly AI budget is used up. Logging and calculations still work.",
                             details={"scope": "global", "resets_at": resets})
    if st.user_spent + estimated_cost > st.user_cap:
        raise BudgetExceeded("Your monthly AI allowance is used up. Logging and calculations still work.",
                             details={"scope": "user", "resets_at": resets})
    return st


def estimate_cost(db: Session, model: str, *, input_chars: int, max_output_tokens: int, images: int = 0) -> float:
    """Worst case: ~4 characters per token plus fixed overhead, every output token used."""
    est = Usage(input_tokens=input_chars // 3 + 500, output_tokens=max_output_tokens, images=images)
    return price_for(db, model).cost(est)


def record_usage(db: Session, *, user_id: uuid.UUID, feature: str, model: str, usage: Usage, succeeded: bool = True) -> float:
    cost = price_for(db, model).cost(usage)
    db.add(AiUsage(user_id=user_id, feature=feature, model=model, input_tokens=usage.input_tokens,
                   cached_input_tokens=usage.cached_input_tokens, output_tokens=usage.output_tokens, images=usage.images,
                   cost_usd=cost, succeeded=succeeded))
    db.commit()
    log.info("ai usage", extra={"user_id": str(user_id), "feature": feature, "model": model})
    return cost
