"""Deterministic engine (server copy). Mirrors scripts/engine_reference.py and FormCore so all three agree.

Mifflin-St Jeor BMR x activity factor, safe calorie range, protein from reference weight, and the weight
trend rules from FormCore/Trends.swift. These are estimates, never measurements.
"""
from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import date, timedelta

KCAL_PER_KG = 7700.0
MAX_WEEKLY_LOSS = 0.01
FACTORS = {"sedentary": 1.2, "light": 1.375, "moderate": 1.55, "active": 1.725, "veryActive": 1.9}


def rnd(v: float, step: float) -> float:
    q = v / step
    return math.copysign(math.floor(abs(q) + 0.5), q) * step


def bmi(weight_kg: float, height_cm: float) -> float:
    return weight_kg / (height_cm / 100) ** 2


def bmi_band(b: float, population: str) -> str:
    cuts = [18.5, 23, 27.5, 32.5, 37.5] if population == "asian" else [18.5, 25, 30, 35, 40]
    for c, n in zip(cuts, ["underweight", "healthy", "overweight", "obesity1", "obesity2"]):
        if b < c:
            return n
    return "obesity3"


def mifflin(w: float, h: float, age: int, sex: str) -> tuple[float, float]:
    base = 10 * w + 6.25 * h - 5 * age
    return {"male": (base + 5, base + 5), "female": (base - 161, base - 161), "unspecified": (base - 161, base + 5)}[sex]


def _deficits(tdee: float, band: str) -> tuple[float, float]:
    if band == "underweight":
        return 0, 0
    if band == "healthy":
        return min(300, 0.15 * tdee), min(500, 0.20 * tdee)
    return min(600, 0.20 * tdee), min(800, 0.27 * tdee)


@dataclass
class Targets:
    available: bool
    missing: list[str]
    bmi: float | None = None
    bmi_band: str | None = None
    bmr_kcal: tuple[float, float] | None = None
    tdee_kcal: tuple[float, float] | None = None
    calories_kcal: tuple[float, float] | None = None
    protein_g: tuple[float, float] | None = None
    protein_provisional: bool = True
    protein_withheld: bool = False
    notes: list[str] | None = None


def nutrition_targets(*, weight_kg: float | None, height_cm: float | None, age_years: int | None, sex: str | None,
                      activity: str | None, population: str | None, kidney_function_confirmed: bool | None,
                      medical_constraints: list[str] | None = None) -> Targets:
    missing = [n for n, v in (("weight_kg", weight_kg), ("height_cm", height_cm), ("age_years", age_years),
                              ("sex", sex), ("activity", activity)) if v in (None, "")]
    if missing:
        return Targets(available=False, missing=missing, notes=["Targets need these profile fields first."])
    assert weight_kg and height_cm and age_years is not None and sex and activity
    notes: list[str] = ["Estimates from Mifflin-St Jeor and an activity factor, not measurements."]
    pop = population or "general"
    b = bmi(weight_kg, height_cm)
    band = bmi_band(b, pop)
    lo, hi = mifflin(weight_kg, height_cm, age_years, sex)
    f = FACTORS.get(activity, 1.2)
    tl, th = lo * f, hi * f
    out = Targets(available=True, missing=[], bmi=round(b, 1), bmi_band=band, bmr_kcal=(round(lo), round(hi)),
                  tdee_kcal=(round(tl), round(th)), notes=notes)
    constraints = {c.lower() for c in (medical_constraints or [])}
    no_deficit = band == "underweight" or bool(constraints & {"pregnancy", "breastfeeding", "eating_disorder_history"})
    if not no_deficit:
        floor = 1200 if sex == "female" else 1500
        dl, dh = _deficits((tl + th) / 2, band)
        cap = weight_kg * MAX_WEEKLY_LOSS * KCAL_PER_KG / 7
        dl, dh = min(dl, cap), min(dh, cap)
        up = max(floor, rnd(th - dl, 50))
        low = max(floor, rnd(tl - dh, 50))
        out.calories_kcal = (min(low, up), max(low, up))
    else:
        notes.append("No calorie deficit is suggested for this profile. Talk to a clinician.")
    if "kidney_disease" in constraints:
        out.protein_withheld = True
        notes.append("Protein target withheld because of a kidney condition. Ask a clinician.")
    else:
        ref = 25 * (height_cm / 100) ** 2 if b > 25 else weight_kg
        out.protein_g = (rnd(ref * 1.45, 10), rnd(ref * 1.65, 10))
        out.protein_provisional = kidney_function_confirmed is not True
    return out


# Trends (same rules as FormCore Trends.swift, days in UTC)

def daily_means(points: list[tuple[date, float]]) -> list[tuple[date, float]]:
    groups: dict[date, list[float]] = {}
    for d, v in points:
        groups.setdefault(d, []).append(v)
    return sorted((d, sum(vs) / len(vs)) for d, vs in groups.items())


def moving_average(points: list[tuple[date, float]], days: int = 7, minimum_entries: int = 3) -> list[tuple[date, float]]:
    daily = daily_means(points)
    out = []
    for d, _ in daily:
        window = [v for dd, v in daily if d - timedelta(days=days - 1) <= dd <= d]
        if len(window) >= minimum_entries:
            out.append((d, sum(window) / len(window)))
    return out


def slope_per_day(series: list[tuple[date, float]]) -> float | None:
    if len(series) < 2:
        return None
    t0 = series[0][0]
    xs = [(d - t0).days for d, _ in series]
    ys = [v for _, v in series]
    n = len(xs)
    mx, my = sum(xs) / n, sum(ys) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    if sxx <= 0:
        return None
    return sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sxx


@dataclass
class WeightTrend:
    weekly_change_kg: float | None
    latest_average_kg: float | None
    confidence: str
    is_rapid_loss: bool
    is_plateau: bool
    moving_average: list[tuple[date, float]]
    entries: int


def weight_trend(points: list[tuple[date, float]], as_of: date) -> WeightTrend:
    daily = daily_means(points)
    ma = moving_average(points)
    latest = ma[-1][1] if ma else None
    window = [(d, v) for d, v in daily if as_of - timedelta(days=27) <= d <= as_of]
    span = (window[-1][0] - window[0][0]).days if window else 0
    slope = slope_per_day(window) if len(window) >= 8 and span >= 14 else None
    if slope is None:
        return WeightTrend(None, latest, "insufficient", False, False, ma, len(window))
    weekly = slope * 7
    conf = "high" if len(window) >= 20 else ("moderate" if len(window) >= 12 else "low")
    reference = latest or window[-1][1]
    rapid = reference > 0 and -weekly > reference * MAX_WEEKLY_LOSS
    plateau = span >= 21 and abs(weekly) < 0.1
    return WeightTrend(weekly, latest, conf, rapid, plateau, ma, len(window))
