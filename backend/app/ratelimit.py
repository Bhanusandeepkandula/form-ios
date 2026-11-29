"""Fixed-window rate limiter. Redis when REDIS_URL is set, in-memory otherwise (single process)."""
from __future__ import annotations

import logging
import threading
import time
from dataclasses import dataclass
from typing import Protocol

log = logging.getLogger("form.ratelimit")


@dataclass
class RateDecision:
    allowed: bool
    limit: int
    remaining: int
    retry_after: int


class RateLimiter(Protocol):
    def hit(self, key: str, limit: int, window_seconds: int) -> RateDecision: ...


class MemoryRateLimiter:
    def __init__(self, clock=time.time):
        self._counts: dict[str, tuple[int, int]] = {}
        self._lock = threading.Lock()
        self._clock = clock

    def hit(self, key: str, limit: int, window_seconds: int) -> RateDecision:
        now = self._clock()
        window = int(now // window_seconds)
        with self._lock:
            w, count = self._counts.get(key, (window, 0))
            if w != window:
                w, count = window, 0
            count += 1
            self._counts[key] = (w, count)
            if len(self._counts) > 50_000:  # crude bound on memory
                self._counts = {k: v for k, v in self._counts.items() if v[0] == window}
        retry = int((window + 1) * window_seconds - now) + 1
        return RateDecision(count <= limit, limit, max(0, limit - count), retry)


class RedisRateLimiter:
    def __init__(self, url: str):
        import redis

        self._redis = redis.Redis.from_url(url, socket_timeout=0.5, socket_connect_timeout=0.5)
        self._fallback = MemoryRateLimiter()

    def hit(self, key: str, limit: int, window_seconds: int) -> RateDecision:
        now = time.time()
        window = int(now // window_seconds)
        rkey = f"rl:{key}:{window}"
        try:
            pipe = self._redis.pipeline()
            pipe.incr(rkey)
            pipe.expire(rkey, window_seconds + 5)
            count = int(pipe.execute()[0])
        except Exception:  # noqa: BLE001  (Redis down: degrade to per-process limits)
            log.warning("redis unavailable, using in-memory rate limits")
            return self._fallback.hit(key, limit, window_seconds)
        retry = int((window + 1) * window_seconds - now) + 1
        return RateDecision(count <= limit, limit, max(0, limit - count), retry)


def build_rate_limiter(redis_url: str) -> RateLimiter:
    if redis_url:
        return RedisRateLimiter(redis_url)
    return MemoryRateLimiter()
