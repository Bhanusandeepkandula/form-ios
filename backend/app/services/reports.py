"""Deterministic summaries over synced daily summaries. Used by the weekly report route and coach tools."""
from __future__ import annotations

import uuid
from datetime import date, datetime, time, timedelta, timezone
from statistics import mean
from typing import Any

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models import DailySummary, PlanChangeProposal, UserProfile
from app.services import engine


def summaries(db: Session, user_id: uuid.UUID, start: date, end: date) -> list[DailySummary]:
    return list(db.execute(select(DailySummary).where(DailySummary.user_id == user_id, DailySummary.day >= start,
                                                      DailySummary.day <= end).order_by(DailySummary.day)).scalars())


def _avg(vals: list[float | int | None], nd: int = 0) -> float | None:
    known = [v for v in vals if v is not None]
    return round(mean(known), nd) if known else None


def targets_for(profile: UserProfile | None) -> engine.Targets:
    if profile is None:
        return engine.nutrition_targets(weight_kg=None, height_cm=None, age_years=None, sex=None, activity=None,
                                        population=None, kidney_function_confirmed=None)
    return engine.nutrition_targets(weight_kg=profile.weight_kg, height_cm=profile.height_cm, age_years=profile.age_years,
                                    sex=profile.sex, activity=profile.activity, population=profile.population,
                                    kidney_function_confirmed=profile.kidney_function_confirmed,
                                    medical_constraints=profile.medical_constraints)


def targets_dict(t: engine.Targets) -> dict[str, Any]:
    def rng(v):
        return None if v is None else {"low": v[0], "high": v[1]}

    return {"available": t.available, "missing": t.missing, "bmi": t.bmi, "bmi_band": t.bmi_band,
            "bmr_kcal": rng(t.bmr_kcal), "tdee_kcal": rng(t.tdee_kcal), "calories_kcal": rng(t.calories_kcal),
            "protein_g": rng(t.protein_g), "protein_provisional": t.protein_provisional,
            "protein_withheld": t.protein_withheld, "notes": t.notes or [], "provenance": "estimated"}


def weight_trend_dict(db: Session, user_id: uuid.UUID, as_of: date, days: int = 28) -> dict[str, Any]:
    rows = summaries(db, user_id, as_of - timedelta(days=max(days, 28) - 1), as_of)
    pts = [(r.day, r.weight_kg) for r in rows if r.weight_kg is not None]
    tr = engine.weight_trend(pts, as_of)
    return {
        "as_of": as_of.isoformat(), "weigh_in_days": len(pts), "confidence": tr.confidence,
        "weekly_change_kg": None if tr.weekly_change_kg is None else round(tr.weekly_change_kg, 2),
        "latest_7_day_average_kg": None if tr.latest_average_kg is None else round(tr.latest_average_kg, 1),
        "is_rapid_loss": tr.is_rapid_loss, "is_plateau": tr.is_plateau, "provenance": "calculated",
        "note": None if tr.weekly_change_kg is not None else "Needs at least 8 weigh-in days spanning 14 days.",
    }


def daily_dict(r: DailySummary | None, day: date) -> dict[str, Any]:
    if r is None:
        return {"date": day.isoformat(), "logged": False}
    return {"date": day.isoformat(), "logged": True, "intake_kcal": r.intake_kcal, "protein_g": r.protein_g,
            "carbs_g": r.carbs_g, "fat_g": r.fat_g, "fiber_g": r.fiber_g, "steps": r.steps,
            "active_energy_kcal": r.active_energy_kcal, "sleep_minutes": r.sleep_minutes, "weight_kg": r.weight_kg,
            "workouts_completed": r.workouts_completed, "water_ml": r.water_ml, "exercise_minutes": r.exercise_minutes,
            "provenance": r.provenance or {}}


def weekly_report(db: Session, user_id: uuid.UUID, week_start: date) -> dict[str, Any]:
    end = week_start + timedelta(days=6)
    rows = summaries(db, user_id, week_start, end)
    profile = db.execute(select(UserProfile).where(UserProfile.user_id == user_id)).scalar_one_or_none()
    t = targets_for(profile)
    kcal = [r.intake_kcal for r in rows]
    protein = [r.protein_g for r in rows]
    in_range = None
    if t.calories_kcal and any(v is not None for v in kcal):
        lo, hi = t.calories_kcal
        logged = [v for v in kcal if v is not None]
        in_range = sum(lo <= v <= hi for v in logged)
    protein_hit = None
    if t.protein_g and any(v is not None for v in protein):
        protein_hit = sum(v >= t.protein_g[0] for v in protein if v is not None)
    counts = dict(db.execute(select(PlanChangeProposal.status, func.count()).where(
        PlanChangeProposal.user_id == user_id,
        PlanChangeProposal.created_at >= datetime.combine(week_start, time(), tzinfo=timezone.utc),
        PlanChangeProposal.created_at < datetime.combine(end + timedelta(days=1), time(), tzinfo=timezone.utc),
    ).group_by(PlanChangeProposal.status)).all())
    notes = []
    if len(rows) < 4:
        notes.append("Fewer than four days have data, so averages are uncertain.")
    trend = weight_trend_dict(db, user_id, end)
    if trend["is_rapid_loss"]:
        notes.append("Weight is falling faster than 1 percent a week. Consider eating a little more and check in with a clinician.")
    return {
        "week_start": week_start, "week_end": end, "days_with_data": len(rows),
        "intake": {"average_kcal": _avg(kcal), "average_protein_g": _avg(protein), "average_fiber_g": _avg([r.fiber_g for r in rows], 1),
                   "days_logged": sum(v is not None for v in kcal), "days_in_calorie_range": in_range,
                   "days_protein_at_least_low_target": protein_hit},
        "activity": {"average_steps": _avg([r.steps for r in rows]), "workouts_completed": sum(r.workouts_completed or 0 for r in rows),
                     "exercise_minutes": sum(r.exercise_minutes or 0 for r in rows),
                     "average_active_energy_kcal": _avg([r.active_energy_kcal for r in rows])},
        "water": {"average_ml": _avg([r.water_ml for r in rows]), "days_logged": sum(r.water_ml is not None for r in rows)},
        "sleep": {"average_minutes": _avg([r.sleep_minutes for r in rows]),
                  "nights_under_6h": sum(1 for r in rows if r.sleep_minutes is not None and r.sleep_minutes < 360)},
        "weight": trend,
        "targets": targets_dict(t),
        "proposals": {k: int(v) for k, v in counts.items()},
        "notes": notes,
    }
