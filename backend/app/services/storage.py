"""Private object storage with expiring signed URLs.

S3Storage targets any S3-compatible service (MinIO in docker compose). LocalStorage is for development
and tests: files on disk, URLs signed with HMAC and served by GET /v1/media/{key}.
"""
from __future__ import annotations

import hashlib
import hmac
import re
import time
from pathlib import Path
from typing import Protocol
from urllib.parse import quote

_KEY_OK = re.compile(r"^[a-z0-9][a-z0-9/_\-.]{0,199}$")


def _check_key(key: str) -> str:
    if not _KEY_OK.match(key) or ".." in key:
        raise ValueError("invalid storage key")
    return key


class Storage(Protocol):
    def put(self, key: str, data: bytes, content_type: str) -> None: ...
    def exists(self, key: str) -> bool: ...
    def delete(self, key: str) -> None: ...
    def signed_url(self, key: str, ttl_seconds: int) -> str: ...


class LocalStorage:
    def __init__(self, root: str, *, base_url: str, secret: bytes):
        self.root = Path(root)
        self.base_url = base_url.rstrip("/")
        self.secret = secret

    def _path(self, key: str) -> Path:
        return self.root / _check_key(key)

    def put(self, key: str, data: bytes, content_type: str) -> None:
        p = self._path(key)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)

    def get(self, key: str) -> bytes | None:
        p = self._path(key)
        return p.read_bytes() if p.exists() else None

    def exists(self, key: str) -> bool:
        return self._path(key).exists()

    def delete(self, key: str) -> None:
        p = self._path(key)
        if p.exists():
            p.unlink()

    def sign(self, key: str, expires: int) -> str:
        return hmac.new(self.secret, f"{key}:{expires}".encode(), hashlib.sha256).hexdigest()

    def verify(self, key: str, expires: int, sig: str) -> bool:
        return expires >= int(time.time()) and hmac.compare_digest(self.sign(key, expires), sig)

    def signed_url(self, key: str, ttl_seconds: int) -> str:
        expires = int(time.time()) + ttl_seconds
        return f"{self.base_url}/v1/media/{quote(_check_key(key))}?expires={expires}&sig={self.sign(key, expires)}"


class S3Storage:
    def __init__(self, *, endpoint: str, bucket: str, access_key: str, secret_key: str, region: str, sse: str = "",
                 public_endpoint: str = ""):
        import boto3
        from botocore.config import Config

        self.bucket = bucket
        self.sse = sse
        cfg = Config(signature_version="s3v4", s3={"addressing_style": "path"}, connect_timeout=5, read_timeout=20,
                     retries={"max_attempts": 3})

        def client(url: str):
            return boto3.client("s3", endpoint_url=url, aws_access_key_id=access_key or None,
                                aws_secret_access_key=secret_key or None, region_name=region, config=cfg)

        self.client = client(endpoint)
        # Presigned URLs embed the host in the signature, so sign with the host the phone can reach.
        self.presign_client = client(public_endpoint) if public_endpoint else self.client

    def ensure_bucket(self) -> None:
        """Create the private bucket if it is missing. No public policy is ever attached."""
        from botocore.exceptions import ClientError

        try:
            self.client.head_bucket(Bucket=self.bucket)
        except ClientError:
            self.client.create_bucket(Bucket=self.bucket)

    def put(self, key: str, data: bytes, content_type: str) -> None:
        extra = {"ServerSideEncryption": self.sse} if self.sse else {}
        self.client.put_object(Bucket=self.bucket, Key=_check_key(key), Body=data, ContentType=content_type, **extra)

    def exists(self, key: str) -> bool:
        from botocore.exceptions import ClientError

        try:
            self.client.head_object(Bucket=self.bucket, Key=_check_key(key))
            return True
        except ClientError:
            return False

    def delete(self, key: str) -> None:
        self.client.delete_object(Bucket=self.bucket, Key=_check_key(key))

    def signed_url(self, key: str, ttl_seconds: int) -> str:
        return self.presign_client.generate_presigned_url("get_object", Params={"Bucket": self.bucket, "Key": _check_key(key)},
                                                  ExpiresIn=ttl_seconds)


def build_storage(settings) -> Storage:
    if settings.storage_endpoint:
        return S3Storage(endpoint=settings.storage_endpoint, bucket=settings.storage_bucket,
                         access_key=settings.storage_access_key.get_secret_value(),
                         secret_key=settings.storage_secret_key.get_secret_value(), region=settings.storage_region,
                         sse=settings.storage_sse, public_endpoint=settings.storage_public_endpoint)
    secret = hashlib.sha256(b"media:" + settings.jwt_secret.get_secret_value().encode()).digest()
    return LocalStorage(settings.storage_local_dir, base_url=settings.public_base_url, secret=secret)
