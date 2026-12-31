"""Pluggable media storage — local disk or S3-compatible bucket.

Local is default and matches `backend/uploads/media` (via `Settings.resolve_media_dir`).
When `storage_backend==s3` and `s3_bucket` is set, files are PUT to S3 via boto3
(`asyncio.to_thread` to avoid blocking the event loop) and API paths are returned.
If boto3 is missing while S3 is enabled, a clear AppError is raised.
"""

# mypy: disable-error-code="import-untyped,attr-defined,no-untyped-call"

from __future__ import annotations

import asyncio
from pathlib import Path
from tempfile import TemporaryFile
from typing import Protocol

from app.core.config import Settings

# Keep local fallback path same as media service historically used.
_BACKEND_DIR = Path(__file__).resolve().parent.parent.parent


class StorageBackend(Protocol):
    def check_ready(self) -> None: ...

    async def save(self, key: str, data: bytes, content_type: str = "image/jpeg") -> str: ...

    async def delete(self, key: str) -> None: ...

    def url_for(self, key: str) -> str: ...


class LocalStorage:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.base_dir = settings.resolve_media_dir()
        self.base_dir.mkdir(parents=True, exist_ok=True)

    def check_ready(self) -> None:
        # Exercise an actual write, including full and read-only volumes.
        with TemporaryFile(dir=self.base_dir) as probe:
            probe.write(b"1")
            probe.flush()

    async def save(self, key: str, data: bytes, content_type: str = "image/jpeg") -> str:
        # Use to_thread for file IO to not block event loop.
        path = self.base_dir / Path(key).name
        await asyncio.to_thread(path.write_bytes, data)
        return f"/api/v1/media/files/{Path(key).name}"

    async def delete(self, key: str) -> None:
        path = self.base_dir / Path(key).name
        await asyncio.to_thread(lambda: path.unlink(missing_ok=True))

    def url_for(self, key: str) -> str:
        return f"/api/v1/media/files/{Path(key).name}"


class S3Storage:
    def __init__(self, settings: Settings) -> None:
        if not settings.s3_bucket:
            raise ValueError("S3 bucket not configured (LOCALLENS_S3_BUCKET)")
        self.settings = settings
        self.bucket = settings.s3_bucket
        self._client = None  # lazy

    def check_ready(self) -> None:
        # A non-mutating check for bucket access, not a guarantee of PutObject.
        self._client_or_raise().head_bucket(Bucket=self.bucket)

    def _client_or_raise(self) -> object:
        if self._client is not None:
            return self._client
        try:
            import boto3

            kwargs: dict[str, object] = {}
            if self.settings.s3_region:
                kwargs["region_name"] = self.settings.s3_region
            if self.settings.s3_endpoint_url:
                kwargs["endpoint_url"] = self.settings.s3_endpoint_url
            if self.settings.s3_access_key_id and self.settings.s3_secret_access_key:
                kwargs["aws_access_key_id"] = self.settings.s3_access_key_id
                kwargs["aws_secret_access_key"] = self.settings.s3_secret_access_key
            self._client = boto3.client("s3", **kwargs)
            return self._client
        except ImportError as e:
            from app.core.exceptions import AppError

            raise AppError(
                "S3 storage enabled but boto3 not installed. Add boto3 to dependencies or set LOCALLENS_STORAGE_BACKEND=local.",
                status_code=500,
                code="s3_not_configured",
            ) from e

    async def save(self, key: str, data: bytes, content_type: str = "image/jpeg") -> str:
        clean = Path(key).name
        client = self._client_or_raise()

        def _put() -> None:
            client.put_object(
                Bucket=self.bucket,
                Key=clean,
                Body=data,
                ContentType=content_type,
                CacheControl="private, no-store",
            )

        await asyncio.to_thread(_put)
        return self.url_for(clean)

    def read_image(self, key: str, limit: int) -> bytes:
        # Uploaded media consists of bounded JPEG originals and thumbnails.
        body = self._client_or_raise().get_object(Bucket=self.bucket, Key=key)["Body"]
        try:
            data: bytes = body.read(limit + 1)
            if len(data) > limit:
                raise ValueError("Media object exceeds size limit")
            return data
        finally:
            body.close()

    async def delete(self, key: str) -> None:
        clean = Path(key).name
        client = self._client_or_raise()

        def _del() -> None:
            client.delete_object(Bucket=self.bucket, Key=clean)

        await asyncio.to_thread(_del)

    def url_for(self, key: str) -> str:
        return f"/api/v1/media/files/{Path(key).name}"


def check_storage_ready(settings: Settings) -> None:
    if settings.storage_backend == "s3" and not settings.s3_bucket:
        raise ValueError("S3 bucket not configured")
    get_storage(settings).check_ready()


def get_storage(settings: Settings | None = None) -> StorageBackend:
    from app.core.config import get_settings

    s = settings or get_settings()
    if s.is_s3_enabled():
        try:
            return S3Storage(s)
        except Exception:
            # Fallback to local if S3 misconfigured in dev (avoid crash)
            if s.environment != "production":
                return LocalStorage(s)
            raise
    return LocalStorage(s)
