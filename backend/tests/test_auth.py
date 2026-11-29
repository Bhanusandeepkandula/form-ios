import hashlib
import time

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa

from app.errors import Unauthorized
from app.security.apple import AppleJWKSVerifier
from conftest import make_settings


def test_dev_login_profile_and_envelope_on_bad_token(h):
    headers = h.login("alice")
    r = h.client.get("/v1/profile", headers=headers)
    assert r.status_code == 200 and r.json()["revision"] == 1
    bad = h.client.get("/v1/profile", headers={"Authorization": "Bearer nope"})
    assert bad.status_code == 401
    body = bad.json()["error"]
    assert body["code"] == "invalid_token" and body["request_id"]
    missing = h.client.get("/v1/profile")
    assert missing.status_code == 401 and missing.json()["error"]["code"] == "missing_token"


def test_refresh_rotates_and_reuse_revokes_family(h):
    r = h.client.post("/v1/auth/dev", json={"handle": "bob"}).json()
    first = r["refresh_token"]
    r2 = h.client.post("/v1/auth/refresh", json={"refresh_token": first})
    assert r2.status_code == 200
    second = r2.json()["refresh_token"]
    assert second != first
    reuse = h.client.post("/v1/auth/refresh", json={"refresh_token": first})
    assert reuse.status_code == 401 and reuse.json()["error"]["code"] == "refresh_token_reused"
    # the whole family is revoked, including the newer token
    after = h.client.post("/v1/auth/refresh", json={"refresh_token": second})
    assert after.status_code == 401 and after.json()["error"]["code"] == "refresh_token_revoked"


def test_logout_revokes(h):
    r = h.client.post("/v1/auth/dev", json={"handle": "carol"}).json()
    assert h.client.post("/v1/auth/logout", json={"refresh_token": r["refresh_token"]}).status_code == 204
    assert h.client.post("/v1/auth/refresh", json={"refresh_token": r["refresh_token"]}).status_code == 401


def test_expired_access_token(h):
    token = jwt.encode({"sub": "00000000-0000-0000-0000-000000000000", "iss": h.settings.jwt_issuer, "aud": h.settings.jwt_audience,
                        "iat": int(time.time()) - 3600, "exp": int(time.time()) - 60, "typ": "access"},
                       h.settings.jwt_secret.get_secret_value(), algorithm="HS256")
    r = h.client.get("/v1/profile", headers={"Authorization": f"Bearer {token}"})
    assert r.status_code == 401 and r.json()["error"]["code"] == "token_expired"


def test_dev_login_disabled_outside_development(make_harness):
    hh = make_harness(ENV="staging")
    r = hh.client.post("/v1/auth/dev", json={"handle": "mallory"})
    assert r.status_code == 404


def test_production_requires_real_jwt_secret(tmp_path):
    with pytest.raises(ValueError):
        make_settings(tmp_path, ENV="production", JWT_SECRET="short")


def test_apple_sign_in_with_fake_verifier(h):
    r = h.client.post("/v1/auth/apple", json={"identity_token": "apple-ok-001234-padding-padding", "full_name": "Ravi"})
    assert r.status_code == 200 and r.json()["is_new_user"] is True
    again = h.client.post("/v1/auth/apple", json={"identity_token": "apple-ok-001234-padding-padding"})
    assert again.json()["is_new_user"] is False and again.json()["user_id"] == r.json()["user_id"]
    prof = h.client.get("/v1/profile", headers={"Authorization": f"Bearer {r.json()['access_token']}"}).json()
    assert prof["display_name"] == "Ravi"
    bad = h.client.post("/v1/auth/apple", json={"identity_token": "forged-token-xxxxxxxxxxxxxxxx"})
    assert bad.status_code == 401 and bad.json()["error"]["code"] == "invalid_apple_token"


# Real JWKS verifier against a locally generated key (no network)

@pytest.fixture
def apple_keys():
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    jwk = jwt.algorithms.RSAAlgorithm.to_jwk(key.public_key(), as_dict=True)
    jwk.update(kid="k1", alg="RS256", use="sig")
    return key, jwk


def _apple_token(key, **claims):
    now = int(time.time())
    base = {"iss": "https://appleid.apple.com", "aud": "app.form.coach", "sub": "000999.abc", "iat": now, "exp": now + 600}
    base.update(claims)
    return jwt.encode(base, key, algorithm="RS256", headers={"kid": claims.pop("_kid", "k1")})


def test_apple_jwks_verifier(apple_keys):
    key, jwk = apple_keys
    fetches = []

    def fetch():
        fetches.append(1)
        return {"keys": [jwk]}

    v = AppleJWKSVerifier(audience="app.form.coach", fetcher=fetch)
    raw_nonce = "n0nce-value"
    tok = _apple_token(key, nonce=hashlib.sha256(raw_nonce.encode()).hexdigest(), email="x@privaterelay.appleid.com",
                       is_private_email="true")
    ident = v.verify(tok, nonce=raw_nonce)
    assert ident.sub == "000999.abc" and ident.is_private_email
    v.verify(tok)
    assert len(fetches) == 1  # cached
    with pytest.raises(Unauthorized) as e:
        v.verify(tok, nonce="other")
    assert e.value.code == "invalid_apple_nonce"
    with pytest.raises(Unauthorized):
        v.verify(_apple_token(key, aud="com.someone.else"))
    with pytest.raises(Unauthorized) as e:
        v.verify(_apple_token(key, exp=int(time.time()) - 3600, iat=int(time.time()) - 7200))
    assert e.value.code == "apple_token_expired"
    with pytest.raises(Unauthorized):
        v.verify(_apple_token(key, iss="https://evil.example"))
    other = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    with pytest.raises(Unauthorized):
        v.verify(_apple_token(other))  # right kid, wrong signature
    unknown = jwt.encode({"sub": "x"}, key, algorithm="RS256", headers={"kid": "k2"})
    with pytest.raises(Unauthorized):
        v.verify(unknown)
    assert len(fetches) == 2  # unknown kid triggers one refetch
