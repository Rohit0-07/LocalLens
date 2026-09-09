import os
from functools import lru_cache
from pathlib import Path
from typing import Self

from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_BACKEND_DIR = Path(__file__).resolve().parent.parent.parent
_DEFAULT_DB_PATH = (_BACKEND_DIR / "locallens.db").as_posix()

_DEV_JWT_SECRET = "dev-secret-change-me-before-production-32b-min"
_DEV_ANON_HMAC_SECRET = "locallens-zero-retention-hmac-secret-key-32b"
_MIN_SECRET_LENGTH = 32


def _normalize_database_url(url: str) -> str:
    """Normalize DB URLs for cloud providers.

    - ``postgres://`` (Heroku/Supabase legacy) -> ``postgresql+asyncpg://``
    - ``postgresql://`` without driver -> ``postgresql+asyncpg://``
    - ``sqlite://`` without driver -> ``sqlite+aiosqlite://``
    Already-qualified ``postgresql+asyncpg://`` / ``postgresql+psycopg://`` are left intact.
    """
    url = url.strip()
    if not url:
        return url
    if url.startswith("postgres://"):
        return url.replace("postgres://", "postgresql+asyncpg://", 1)
    if url.startswith("postgresql://"):
        return url.replace("postgresql://", "postgresql+asyncpg://", 1)
    if url.startswith("sqlite://") and "sqlite+aiosqlite" not in url:
        return url.replace("sqlite://", "sqlite+aiosqlite://", 1)
    return url


def _parse_cors_origins(value: object) -> list[str]:
    if isinstance(value, str):
        # Handle JSON-like '["*"]' or comma-separated 'https://a.com,https://b.com'
        stripped = value.strip()
        if stripped.startswith("["):
            import json

            try:
                parsed = json.loads(stripped)
                if isinstance(parsed, list):
                    return [str(v).strip() for v in parsed if str(v).strip()]
            except Exception:
                pass
        if not stripped:
            return ["*"]
        return [part.strip() for part in stripped.split(",") if part.strip()]
    if isinstance(value, list):
        return [str(v).strip() for v in value if str(v).strip()]
    return ["*"]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=str(_BACKEND_DIR / ".env"),
        env_prefix="LOCALLENS_",
        extra="ignore",
    )

    app_name: str = "LocalLens API"
    version: str = "0.1.0"
    environment: str = "development"
    debug: bool = False

    database_url: str = f"sqlite+aiosqlite:///{_DEFAULT_DB_PATH}"

    jwt_secret: str = _DEV_JWT_SECRET
    jwt_algorithm: str = "HS256"
    access_token_ttl_minutes: int = 60 * 24 * 7

    anon_hmac_secret: str = _DEV_ANON_HMAC_SECRET

    otp_ttl_minutes: int = 5
    otp_master_code: str | None = None

    # Stored as raw string to avoid pydantic-settings JSON decode for
    # comma-separated env like LOCALLENS_CORS_ORIGINS=https://a.com,https://b.com
    cors_origins: str = "*"

    media_dir: str | None = None

    # Media storage: local disk (default) or S3-compatible bucket
    storage_backend: str = "local"
    s3_bucket: str | None = None
    s3_region: str | None = None
    s3_endpoint_url: str | None = None
    s3_access_key_id: str | None = None
    s3_secret_access_key: str | None = None
    s3_public_base_url: str | None = None
    media_base_url: str | None = None

    def get_cors_origins(self) -> list[str]:
        return _parse_cors_origins(self.cors_origins)

    @model_validator(mode="before")
    @classmethod
    def _apply_cloud_aliases(cls, values: object) -> object:
        if not isinstance(values, dict):
            return values
        data = dict(values)
        # Plain DATABASE_URL (no prefix) is the de-facto standard on PaaS.
        # Honor it when LOCALLENS_DATABASE_URL / database_url isn't explicitly set.
        raw_db = data.get("database_url")
        # Any sqlite URL or missing value is considered "default" for cloud fallback
        is_default = not raw_db or (isinstance(raw_db, str) and raw_db.startswith("sqlite"))
        # Also handle absolute-path default that may not match relative string
        if is_default:
            fallback = os.getenv("DATABASE_URL")
            if fallback:
                data["database_url"] = fallback
        # Normalize whichever url we ended up with
        if "database_url" in data and isinstance(data["database_url"], str):
            data["database_url"] = _normalize_database_url(data["database_url"])
        # Media dir alias: LOCALLENS_MEDIA_DIR or plain MEDIA_DIR
        if not data.get("media_dir"):
            media_alias = os.getenv("LOCALLENS_MEDIA_DIR") or os.getenv("MEDIA_DIR")
            if media_alias:
                data["media_dir"] = media_alias
        # Storage backend aliases: S3 uses AWS_* and LOCALLENS_S3_* forms
        if not data.get("storage_backend"):
            sb = os.getenv("LOCALLENS_STORAGE_BACKEND") or os.getenv("STORAGE_BACKEND")
            if sb:
                data["storage_backend"] = sb
        if not data.get("s3_bucket"):
            b = (
                os.getenv("LOCALLENS_S3_BUCKET")
                or os.getenv("S3_BUCKET")
                or os.getenv("AWS_S3_BUCKET")
                or os.getenv("AWS_STORAGE_BUCKET_NAME")
            )
            if b:
                data["s3_bucket"] = b
        if not data.get("s3_region"):
            r = (
                os.getenv("LOCALLENS_S3_REGION")
                or os.getenv("S3_REGION")
                or os.getenv("AWS_REGION")
                or os.getenv("AWS_DEFAULT_REGION")
            )
            if r:
                data["s3_region"] = r
        if not data.get("s3_endpoint_url"):
            e = (
                os.getenv("LOCALLENS_S3_ENDPOINT_URL")
                or os.getenv("S3_ENDPOINT_URL")
                or os.getenv("AWS_S3_ENDPOINT_URL")
                or os.getenv("AWS_ENDPOINT_URL")
            )
            if e:
                data["s3_endpoint_url"] = e
        if not data.get("s3_access_key_id"):
            ak = (
                os.getenv("LOCALLENS_S3_ACCESS_KEY_ID")
                or os.getenv("S3_ACCESS_KEY_ID")
                or os.getenv("AWS_ACCESS_KEY_ID")
            )
            if ak:
                data["s3_access_key_id"] = ak
        if not data.get("s3_secret_access_key"):
            sk = (
                os.getenv("LOCALLENS_S3_SECRET_ACCESS_KEY")
                or os.getenv("S3_SECRET_ACCESS_KEY")
                or os.getenv("AWS_SECRET_ACCESS_KEY")
            )
            if sk:
                data["s3_secret_access_key"] = sk
        if not data.get("s3_public_base_url"):
            pb = (
                os.getenv("LOCALLENS_S3_PUBLIC_BASE_URL")
                or os.getenv("S3_PUBLIC_BASE_URL")
                or os.getenv("MEDIA_BASE_URL")
            )
            if pb:
                data["s3_public_base_url"] = pb
        if not data.get("media_base_url"):
            mb = os.getenv("LOCALLENS_MEDIA_BASE_URL") or os.getenv("MEDIA_BASE_URL")
            if mb:
                data["media_base_url"] = mb
        # Normalize storage_backend to lower
        if "storage_backend" in data and isinstance(data["storage_backend"], str):
            data["storage_backend"] = data["storage_backend"].strip().lower()
        return data

    @field_validator("storage_backend", mode="before")
    @classmethod
    def _coerce_storage_backend(cls, value: object) -> object:
        if isinstance(value, str):
            v = value.strip().lower()
            if v in ("s3", "bucket", "aws"):
                return "s3"
            if v in ("local", "disk", "filesystem"):
                return "local"
            return v
        return value

    @field_validator("cors_origins", mode="before")
    @classmethod
    def _coerce_cors_origins(cls, value: object) -> object:
        if isinstance(value, list):
            return ",".join(str(v) for v in value)
        return value

    @field_validator("database_url", mode="before")
    @classmethod
    def _coerce_database_url(cls, value: object) -> object:
        if isinstance(value, str):
            return _normalize_database_url(value)
        return value

    def resolve_media_dir(self) -> Path:
        if self.media_dir:
            return Path(self.media_dir)
        return _BACKEND_DIR / "uploads" / "media"

    def is_s3_enabled(self) -> bool:
        return self.storage_backend == "s3" and bool(self.s3_bucket)

    def s3_public_base(self) -> str | None:
        # Explicit public base wins, else derive from bucket/region/endpoint
        if self.s3_public_base_url:
            return self.s3_public_base_url.rstrip("/")
        if self.media_base_url:
            return self.media_base_url.rstrip("/")
        if self.s3_endpoint_url and self.s3_bucket:
            # e.g. https://s3.example.com/bucket  or custom MinIO
            return f"{self.s3_endpoint_url.rstrip('/')}/{self.s3_bucket}"
        if self.s3_bucket:
            region = self.s3_region or "us-east-1"
            # Virtual-hosted style (works for AWS); endpoint override handled above
            return f"https://{self.s3_bucket}.s3.{region}.amazonaws.com"
        return None

    @model_validator(mode="after")
    def _validate_production_secrets(self) -> Self:
        if self.environment != "production":
            if self.otp_master_code is None:
                self.otp_master_code = "000000"
            return self
        for name, value, dev_default in (
            ("jwt_secret", self.jwt_secret, _DEV_JWT_SECRET),
            ("anon_hmac_secret", self.anon_hmac_secret, _DEV_ANON_HMAC_SECRET),
        ):
            if value == dev_default or len(value) < _MIN_SECRET_LENGTH:
                raise ValueError(
                    f"{name} must be set to a unique value of at least "
                    f"{_MIN_SECRET_LENGTH} characters in production"
                )
        if self.otp_master_code is not None:
            raise ValueError("otp_master_code must not be set in production")
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
