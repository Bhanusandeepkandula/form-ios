"""USDA FoodData Central client (https://api.nal.usda.gov/fdc/v1), CC0 data.

- The key goes in the X-Api-Key header (api.data.gov), never in a logged URL. DEMO_KEY when unset.
- Values for Foundation and SR Legacy foods are per 100 g of the food as described (raw or cooked).
- Energy: nutrient 1008 (kcal). Foundation foods often only report Atwater energy, so fall back to
  2048 (Atwater specific factors), then 2047 (Atwater general factors). kJ rows (1062) are ignored.
- Responses are cached in the fdc_cache table (public data, not user data).
"""
from __future__ import annotations

import logging
import re
from dataclasses import asdict, dataclass, field
from datetime import timedelta
from typing import Any

import httpx
from sqlalchemy.orm import Session

from app.db import utcnow
from app.errors import NotFound, UpstreamUnavailable
from app.models import FdcCache

log = logging.getLogger("form.fdc")

# nutrient id -> (field, expected unit)
NUTRIENTS: dict[int, tuple[str, str]] = {
    1008: ("energy_kcal", "KCAL"),
    1003: ("protein_g", "G"),
    1004: ("fat_g", "G"),
    1005: ("carbs_g", "G"),
    1079: ("fiber_g", "G"),
    2000: ("sugars_g", "G"),
    1235: ("added_sugars_g", "G"),
    1093: ("sodium_mg", "MG"),
    1258: ("saturated_fat_g", "G"),
}
ENERGY_FALLBACKS = [(2048, "atwater_specific"), (2047, "atwater_general")]
# Foundation foods sometimes use these ids for the same quantities.
FIELD_FALLBACKS = {"sugars_g": [1063], "carbs_g": [1050], "fat_g": [1085]}
NUTRIENT_FIELDS = [f for f, _ in NUTRIENTS.values()]
DEFAULT_DATA_TYPES = ["Foundation", "SR Legacy"]

_COOKED = re.compile(r"\b(cooked|boiled|roasted|baked|fried|grilled|steamed|braised|stewed|broiled|prepared|toasted)\b", re.I)
_RAW = re.compile(r"\b(raw|dry|uncooked|unprepared|flour|oil)\b", re.I)


@dataclass
class FoodRecord:
    fdc_id: int
    description: str
    data_type: str | None
    basis: str  # raw | cooked | unknown, describes the state the per-100 g values refer to
    per_100g: dict[str, float | None]
    energy_basis: str | None  # kcal_1008 | atwater_specific | atwater_general | None
    source: str = "USDA FoodData Central"
    verified: bool = True
    fetched_at: str | None = None
    notes: list[str] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


def infer_basis(description: str) -> str:
    if _COOKED.search(description):
        return "cooked"
    if _RAW.search(description):
        return "raw"
    return "unknown"


def _rows(food: dict[str, Any]) -> list[tuple[int | None, str, float | None]]:
    """Normalise the three nutrient shapes FDC returns (search, full details, abridged)."""
    out = []
    for n in food.get("foodNutrients", []) or []:
        if "nutrient" in n and isinstance(n["nutrient"], dict):  # /food/{id} full format
            nid = n["nutrient"].get("id")
            unit = (n["nutrient"].get("unitName") or "").upper()
            val = n.get("amount")
        elif "nutrientId" in n:  # /foods/search
            nid, unit, val = n.get("nutrientId"), (n.get("unitName") or "").upper(), n.get("value")
        else:  # abridged: {"number": "208", "name", "amount", "unitName"}
            nid, unit, val = n.get("nutrientId") or n.get("id"), (n.get("unitName") or "").upper(), n.get("amount")
        try:
            nid = int(nid) if nid is not None else None
        except (TypeError, ValueError):
            nid = None
        out.append((nid, unit, float(val) if isinstance(val, (int, float)) else None))
    return out


def parse_food(food: dict[str, Any], *, fetched_at: str | None = None) -> FoodRecord:
    rows = _rows(food)
    by_id: dict[int, tuple[str, float | None]] = {}
    for nid, unit, val in rows:
        if nid is not None and nid not in by_id:
            by_id[nid] = (unit, val)

    def value(nid: int, unit: str) -> float | None:
        got = by_id.get(nid)
        if got is None or got[1] is None:
            return None
        if got[0] and got[0] != unit:
            return None  # e.g. a kJ row where kcal was expected
        return got[1]

    per: dict[str, float | None] = {}
    for nid, (fname, unit) in NUTRIENTS.items():
        per[fname] = value(nid, unit)
    for fname, alts in FIELD_FALLBACKS.items():
        if per[fname] is None:
            for alt in alts:
                unit = NUTRIENTS[[k for k, v in NUTRIENTS.items() if v[0] == fname][0]][1]
                if (v := value(alt, unit)) is not None:
                    per[fname] = v
                    break
    energy_basis = "kcal_1008" if per["energy_kcal"] is not None else None
    if per["energy_kcal"] is None:
        for nid, label in ENERGY_FALLBACKS:
            if (v := value(nid, "KCAL")) is not None:
                per["energy_kcal"], energy_basis = v, label
                break
    desc = str(food.get("description", "")).strip()
    rec = FoodRecord(fdc_id=int(food["fdcId"]), description=desc, data_type=food.get("dataType"),
                     basis=infer_basis(desc), per_100g=per, energy_basis=energy_basis, fetched_at=fetched_at)
    if energy_basis and energy_basis != "kcal_1008":
        rec.notes.append(f"Energy from {energy_basis.replace('_', ' ')} factors (nutrient {2048 if energy_basis == 'atwater_specific' else 2047}).")
    return rec


class FdcClient:
    def __init__(self, *, base_url: str, api_key: str, transport: httpx.BaseTransport | None = None,
                 timeout: float = 10.0, cache_ttl_days: int = 30):
        self.base_url = base_url.rstrip("/")
        self.cache_ttl = timedelta(days=cache_ttl_days)
        self._http = httpx.Client(base_url=self.base_url, headers={"X-Api-Key": api_key, "Accept": "application/json"},
                                  timeout=timeout, transport=transport)

    def _get_cached(self, db: Session | None, key: str) -> dict | None:
        if db is None:
            return None
        row = db.get(FdcCache, key)
        if row is not None and utcnow() - row.fetched_at < self.cache_ttl:
            return row.payload
        return None

    def _put_cached(self, db: Session | None, key: str, payload: dict) -> None:
        if db is None:
            return
        row = db.get(FdcCache, key)
        if row is None:
            db.add(FdcCache(key=key, payload=payload, fetched_at=utcnow()))
        else:
            row.payload, row.fetched_at = payload, utcnow()
        db.commit()

    def _request(self, method: str, path: str, **kw) -> Any:
        try:
            resp = self._http.request(method, path, **kw)
        except httpx.HTTPError as exc:
            raise UpstreamUnavailable("FoodData Central is unreachable right now.", code="fdc_unavailable") from exc
        if resp.status_code == 429:
            raise UpstreamUnavailable("FoodData Central rate limit reached. Try again later.", code="fdc_rate_limited")
        if resp.status_code == 404:
            raise NotFound("That food is not in FoodData Central.", code="food_not_found")
        if resp.status_code >= 400:
            raise UpstreamUnavailable("FoodData Central returned an error.", code="fdc_error",
                                      details={"status": resp.status_code})
        try:
            return resp.json()
        except ValueError as exc:
            raise UpstreamUnavailable("FoodData Central returned an unreadable response.", code="fdc_error") from exc

    def search(self, db: Session | None, query: str, *, page_size: int = 20, page_number: int = 1,
               data_types: list[str] | None = None) -> tuple[list[FoodRecord], int, bool]:
        """Returns (foods, total_hits, from_cache)."""
        types = data_types or DEFAULT_DATA_TYPES
        norm = " ".join(query.lower().split())
        key = f"search:{','.join(sorted(types))}:{page_size}:{page_number}:{norm}"[:200]
        payload = self._get_cached(db, key)
        cached = payload is not None
        if payload is None:
            payload = self._request("POST", "/foods/search", json={
                "query": norm, "dataType": types, "pageSize": page_size, "pageNumber": page_number, "requireAllWords": True})
            payload = {"totalHits": payload.get("totalHits", 0), "fetched_at": utcnow().isoformat(),
                       "foods": payload.get("foods", [])}
            self._put_cached(db, key, payload)
        foods = [parse_food(f, fetched_at=payload.get("fetched_at")) for f in payload["foods"]]
        return foods, int(payload.get("totalHits", 0)), cached

    def food(self, db: Session | None, fdc_id: int) -> FoodRecord:
        key = f"food:{fdc_id}"
        payload = self._get_cached(db, key)
        if payload is None:
            raw = self._request("GET", f"/food/{int(fdc_id)}", params={"format": "full"})
            payload = {"fetched_at": utcnow().isoformat(), "food": raw}
            self._put_cached(db, key, payload)
        return parse_food(payload["food"], fetched_at=payload.get("fetched_at"))

    def foods(self, fdc_ids: list[int]) -> list[FoodRecord]:
        """Batch fetch (up to 20 ids per call) used by scripts/fdc_sync.py."""
        out: list[FoodRecord] = []
        now = utcnow().isoformat()
        for i in range(0, len(fdc_ids), 20):
            chunk = fdc_ids[i:i + 20]
            raw = self._request("POST", "/foods", json={"fdcIds": chunk, "format": "full"})
            out.extend(parse_food(f, fetched_at=now) for f in raw)
        return out
