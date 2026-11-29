#!/usr/bin/env python3
"""Independent reference for FormCore's deterministic engine.

Generates ios/Packages/FormCore/Tests/FormCoreTests/Fixtures/engine-golden.json.
The Swift tests assert FormCore matches these numbers, so the math is checked by two
separate implementations. Run: python3 scripts/engine_reference.py [--check]
"""
import json, math, sys, pathlib

KCAL_PER_KG = 7700.0
MAX_WEEKLY_LOSS = 0.01
FACTORS = {"sedentary": 1.2, "light": 1.375, "moderate": 1.55, "active": 1.725, "veryActive": 1.9}


def rnd(v, step):  # round half away from zero, like Swift .toNearestOrAwayFromZero
    q = v / step
    return math.copysign(math.floor(abs(q) + 0.5), q) * step


def bmi(w, h):
    return w / (h / 100) ** 2


def band(b, pop):
    cuts = [18.5, 23, 27.5, 32.5, 37.5] if pop == "asian" else [18.5, 25, 30, 35, 40]
    names = ["underweight", "healthy", "overweight", "obesity1", "obesity2"]
    for c, n in zip(cuts, names):
        if b < c:
            return n
    return "obesity3"


def mifflin(w, h, age, sex):
    base = 10 * w + 6.25 * h - 5 * age
    return {"male": (base + 5, base + 5), "female": (base - 161, base - 161), "unspecified": (base - 161, base + 5)}[sex]


def deficits(tdee, b):
    if b == "underweight":
        return 0, 0
    if b == "healthy":
        return min(300, 0.15 * tdee), min(500, 0.20 * tdee)
    return min(600, 0.20 * tdee), min(800, 0.27 * tdee)


def plan(c):
    w, h, age, sex, act, pop = c["weightKg"], c["heightCm"], c["ageYears"], c["sex"], c["activity"], c.get("population", "general")
    b = bmi(w, h)
    bd = band(b, pop)
    lo, hi = mifflin(w, h, age, sex)
    f = FACTORS[act]
    tl, th = lo * f, hi * f
    tm = (tl + th) / 2
    out = {"bmi": b, "bmiBand": bd, "bmrLower": lo, "bmrUpper": hi, "tdeeLower": tl, "tdeeUpper": th}
    floor = 1200 if sex == "female" else 1500
    if bd != "underweight":
        dl, dh = deficits(tm, bd)
        cap = w * MAX_WEEKLY_LOSS * KCAL_PER_KG / 7
        dl, dh = min(dl, cap), min(dh, cap)
        up = max(floor, rnd(th - dl, 50))
        low = max(floor, rnd(tl - dh, 50))
        out.update(caloriesLower=min(low, up), caloriesUpper=max(low, up))
    ref = 25 * (h / 100) ** 2 if b > 25 else w
    out.update(proteinLower=rnd(ref * 1.45, 10), proteinUpper=rnd(ref * 1.65, 10))
    if bd not in ("underweight", "healthy"):
        out["milestones"] = [math.floor(w * (1 - p) * 10 + 0.5) / 10 for p in (0.05, 0.075, 0.10)]
    return out


CASES = [
    # Owner's development fixture (editable profile, not business logic).
    {"name": "owner-fixture", "ageYears": 26, "heightCm": 182.88, "weightKg": 150, "sex": "male", "activity": "sedentary", "population": "asian"},
    {"name": "female-moderate", "ageYears": 34, "heightCm": 163, "weightKg": 82, "sex": "female", "activity": "moderate"},
    {"name": "unspecified-light", "ageYears": 45, "heightCm": 170, "weightKg": 95, "sex": "unspecified", "activity": "light"},
    {"name": "healthy-male", "ageYears": 30, "heightCm": 178, "weightKg": 74, "sex": "male", "activity": "light"},
    {"name": "small-female-floor", "ageYears": 60, "heightCm": 150, "weightKg": 62, "sex": "female", "activity": "sedentary"},
]


def main():
    path = pathlib.Path(__file__).resolve().parents[1] / "ios/Packages/FormCore/Tests/FormCoreTests/Fixtures/engine-golden.json"
    data = {"generatedBy": "scripts/engine_reference.py", "cases": [dict(input=c, expected=plan(c)) for c in CASES]}
    text = json.dumps(data, indent=2, sort_keys=True) + "\n"
    if "--check" in sys.argv:
        ok = path.exists() and path.read_text() == text
        print("golden up to date" if ok else "golden is stale — rerun without --check")
        sys.exit(0 if ok else 1)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    for c in data["cases"]:
        e = c["expected"]
        print(f'{c["input"]["name"]:20s} BMI {e["bmi"]:.1f} {e["bmiBand"]:10s} BMR {e["bmrLower"]:.0f}-{e["bmrUpper"]:.0f} '
              f'TDEE {e["tdeeLower"]:.0f}-{e["tdeeUpper"]:.0f} kcal {e.get("caloriesLower")}-{e.get("caloriesUpper")} '
              f'protein {e["proteinLower"]:.0f}-{e["proteinUpper"]:.0f} milestones {e.get("milestones")}')


if __name__ == "__main__":
    main()
