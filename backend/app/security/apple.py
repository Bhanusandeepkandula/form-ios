"""Sign in with Apple identity-token verification.

The verifier is an interface so tests can inject a fake. The real implementation fetches Apple's JWKS
(https://appleid.apple.com/auth/keys), caches it, refetches once on an unknown key id, and checks
signature (RS256), issuer, audience (the app's bundle id), expiry and, when given, the nonce.
"""
from __future__ import annotations

import hashlib
import threading
import time
from dataclasses import dataclass
from typing import Callable, Protocol

import httpx
import jwt

from app.errors import Unauthorized, UpstreamUnavailable


@dataclass(frozen=True)
class AppleIdentity:
    sub: str
    email: str | None
    email_verified: bool
    is_private_email: bool


class AppleTokenVerifier(Protocol):
    def verify(self, identity_token: str, *, nonce: str | None = None) -> AppleIdentity: ...


JwksFetcher = Callable[[], dict]


def http_jwks_fetcher(url: str, timeout: float = 5.0) -> JwksFetcher:
    def fetch() -> dict:
        try:
            resp = httpx.get(url, timeout=timeout)
            resp.raise_for_status()
            return resp.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise UpstreamUnavailable("Apple sign-in keys are unavailable. Try again shortly.") from exc

    return fetch


class AppleJWKSVerifier:
    def __init__(self, *, audience: str, issuer: str = "https://appleid.apple.com",
                 fetcher: JwksFetcher, cache_seconds: int = 24 * 3600, leeway_seconds: int = 30):
        self.audience = audience
        self.issuer = issuer
        self.fetcher = fetcher
        self.cache_seconds = cache_seconds
        self.leeway = leeway_seconds
        self._keys: dict[str, jwt.PyJWK] = {}
        self._fetched_at = 0.0
        self._lock = threading.Lock()

    def _refresh(self) -> None:
        jwks = self.fetcher()
        keys: dict[str, jwt.PyJWK] = {}
        for k in jwks.get("keys", []):
            kid = k.get("kid")
            if kid and k.get("kty") == "RSA":
                keys[kid] = jwt.PyJWK(k, algorithm="RS256")
        self._keys = keys
        self._fetched_at = time.time()

    def _key_for(self, kid: str) -> jwt.PyJWK:
        with self._lock:
            stale = time.time() - self._fetched_at > self.cache_seconds
            if stale or kid not in self._keys:
                self._refresh()
            key = self._keys.get(kid)
        if key is None:
            raise Unauthorized("The Apple identity token was signed with an unknown key.", code="invalid_apple_token")
        return key

    def verify(self, identity_token: str, *, nonce: str | None = None) -> AppleIdentity:
        try:
            header = jwt.get_unverified_header(identity_token)
        except jwt.PyJWTError as exc:
            raise Unauthorized("The Apple identity token is malformed.", code="invalid_apple_token") from exc
        if header.get("alg") != "RS256" or not header.get("kid"):
            raise Unauthorized("The Apple identity token uses an unexpected algorithm.", code="invalid_apple_token")
        key = self._key_for(header["kid"])
        try:
            claims = jwt.decode(identity_token, key=key, algorithms=["RS256"], audience=self.audience,
                                issuer=self.issuer, leeway=self.leeway,
                                options={"require": ["iss", "aud", "exp", "iat", "sub"]})
        except jwt.ExpiredSignatureError as exc:
            raise Unauthorized("The Apple identity token has expired.", code="apple_token_expired") from exc
        except jwt.PyJWTError as exc:
            raise Unauthorized("The Apple identity token is not valid.", code="invalid_apple_token") from exc
        if nonce is not None:
            # The app sends SHA-256(raw nonce) to Apple and the raw nonce to us.
            expected = hashlib.sha256(nonce.encode()).hexdigest()
            if claims.get("nonce") not in (expected, nonce):
                raise Unauthorized("The sign-in nonce does not match.", code="invalid_apple_nonce")
        return AppleIdentity(
            sub=str(claims["sub"]),
            email=claims.get("email"),
            email_verified=str(claims.get("email_verified", "false")).lower() == "true",
            is_private_email=str(claims.get("is_private_email", "false")).lower() == "true",
        )
