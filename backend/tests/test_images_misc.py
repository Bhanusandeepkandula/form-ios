"""Recipe image jobs with content-hash cache, health check, engine parity, migrations."""
import json
from pathlib import Path

import pytest
from alembic import command
from alembic.autogenerate import compare_metadata
from alembic.config import Config
from alembic.migration import MigrationContext

from app.ai.client import AIError
from app.config import REPO_DIR
from app.db import Base, make_engine
from app.models import AiUsage, ImageJob
from app.services import engine

BACKEND = Path(__file__).resolve().parents[1]


def _recipe(h, a, name="Pepper chicken"):
    return h.client.post("/v1/recipes", json={"name": name, "cuisine": "Andhra", "ingredients": [
        {"name": "chicken breast", "grams": 500, "state": "raw", "food_key": "chicken_breast_raw"},
        {"name": "onion", "grams": 100, "state": "raw", "food_key": "onion_raw"}]}, headers=a).json()


def test_image_job_generates_then_cache_hits(h):
    a, b = h.login("img1"), h.login("img2")
    h.grant(a, "ai_processing")
    h.grant(b, "ai_processing")
    ra, rb = _recipe(h, a), _recipe(h, b)
    r = h.client.post(f"/v1/recipes/{ra['id']}/image", json={"variant": "card"}, headers=a)
    assert r.status_code == 202 and r.json()["status"] == "queued" and r.json()["illustrative"] is True
    job = h.client.get(f"/v1/images/jobs/{r.json()['id']}", headers=a).json()  # background task ran after the response
    assert job["status"] == "succeeded" and job["image_url"].startswith("http://testserver/v1/media/images/")
    req = h.ai.image_requests[0]
    assert req["size"] == "1536x1024" and "Pepper chicken" in req["prompt"] and "No text" in req["prompt"]
    media = h.client.get(job["image_url"].replace("http://testserver", ""))
    assert media.status_code == 200 and media.content.startswith(b"RIFF")
    tampered = h.client.get(job["image_url"].replace("http://testserver", "")[:-4] + "0000")
    assert tampered.status_code == 404
    # identical recipe content from another user reuses the stored image: no second generation or charge
    rb_job = h.client.post(f"/v1/recipes/{rb['id']}/image", json={"variant": "card"}, headers=b)
    assert rb_job.status_code == 200 and rb_job.json()["cached"] is True and rb_job.json()["content_hash"] == job["content_hash"]
    assert len(h.ai.image_requests) == 1
    with h.db() as db:
        assert db.query(AiUsage).filter_by(feature="recipe_image").count() == 1
    # a different variant is a different hash
    other = h.client.post(f"/v1/recipes/{ra['id']}/image", json={"variant": "thumbnail"}, headers=a).json()
    assert other["content_hash"] != job["content_hash"]


def test_image_failure_leaves_failed_job(h):
    a = h.login("imgfail")
    h.grant(a, "ai_processing")
    r = _recipe(h, a, "Egg curry")
    h.ai.image_turns += [AIError("x", retryable=False, code="ai_bad_request")]
    job = h.client.post(f"/v1/recipes/{r['id']}/image", json={}, headers=a).json()
    got = h.client.get(f"/v1/images/jobs/{job['id']}", headers=a).json()
    assert got["status"] == "failed" and got["error_code"] == "ai_bad_request" and got["image_url"] is None
    with h.db() as db:
        assert db.query(ImageJob).count() == 1 and db.query(AiUsage).count() == 0


def test_healthz_and_docs(h):
    r = h.client.get("/healthz")
    assert r.status_code == 200 and r.json()["status"] == "ok" and r.json()["database"] == "ok"
    assert r.headers["x-request-id"]
    assert h.client.get("/docs").status_code == 200
    spec = h.client.get("/openapi.json").json()
    assert "/v1/coach/messages" in spec["paths"] and "ErrorResponse" in spec["components"]["schemas"]


def test_targets_match_fixture(h):
    a = h.login("fixture")
    h.client.patch("/v1/profile", json={"age_years": 26, "height_cm": 182.88, "weight_kg": 150, "sex": "male",
                                        "activity": "sedentary", "population": "asian"}, headers=a)
    t = h.client.get("/v1/targets", headers=a).json()
    assert t["bmr_kcal"] == {"low": 2518, "high": 2518} and t["tdee_kcal"]["low"] == 3022
    assert t["calories_kcal"] == {"low": 2200, "high": 2400} and t["protein_g"] == {"low": 120, "high": 140}
    assert t["bmi"] == 44.8 and t["protein_provisional"] is True
    empty = h.client.get("/v1/targets", headers=h.login("empty")).json()
    assert empty["available"] is False and "weight_kg" in empty["missing"]


GOLDEN = REPO_DIR / "ios/Packages/FormCore/Tests/FormCoreTests/Fixtures/engine-golden.json"


@pytest.mark.skipif(not GOLDEN.exists(), reason="iOS golden fixture not present")
def test_engine_matches_golden_fixture():
    data = json.loads(GOLDEN.read_text())
    for case in data["cases"]:
        c, e = case["input"], case["expected"]
        t = engine.nutrition_targets(weight_kg=c["weightKg"], height_cm=c["heightCm"], age_years=c["ageYears"], sex=c["sex"],
                                     activity=c["activity"], population=c.get("population"), kidney_function_confirmed=None)
        assert t.bmi_band == e["bmiBand"], c["name"]
        assert t.protein_g == (e["proteinLower"], e["proteinUpper"]), c["name"]
        if "caloriesLower" in e:
            assert t.calories_kcal == (e["caloriesLower"], e["caloriesUpper"]), c["name"]


def test_weight_trend_rules():
    from datetime import date, timedelta

    d0 = date(2026, 11, 1)
    pts = [(d0 + timedelta(days=i), 150 - 0.1 * i) for i in range(21)]
    tr = engine.weight_trend(pts, d0 + timedelta(days=20))
    assert tr.weekly_change_kg == pytest.approx(-0.7) and tr.confidence == "high" and not tr.is_rapid_loss
    few = engine.weight_trend(pts[:5], d0 + timedelta(days=4))
    assert few.weekly_change_kg is None and few.confidence == "insufficient"


def test_alembic_upgrade_matches_models(tmp_path):
    url = f"sqlite:///{tmp_path / 'mig.db'}"
    cfg = Config(str(BACKEND / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND / "alembic"))
    cfg.attributes["url"] = url
    command.upgrade(cfg, "head")
    eng = make_engine(url)
    with eng.connect() as conn:
        diff = compare_metadata(MigrationContext.configure(conn), Base.metadata)
        assert diff == []
        prices = conn.exec_driver_sql("select count(*) from ai_model_prices").scalar()
        assert prices >= 5
    command.downgrade(cfg, "base")


def test_s3_presigned_url_uses_public_host():
    from app.services.storage import S3Storage

    st = S3Storage(endpoint="http://minio:9000", public_endpoint="https://media.example.test", bucket="form-private",
                   access_key="k", secret_key="s", region="us-east-1")
    url = st.signed_url("images/abc/detail.webp", 900)
    assert url.startswith("https://media.example.test/form-private/images/abc/detail.webp?") and "X-Amz-Expires=900" in url
    with pytest.raises(ValueError):
        st.signed_url("../etc/passwd", 60)
