# media-bucket-runtime: Bucket storage, runtime app config & binary secret obfuscation

Status: Done

## Report

- Files: `backend/app/core/config.py:86`, `backend/app/core/storage.py:NEW`, `backend/app/features/media/service.py:18,210`, `backend/app/features/media/router.py:15,141`, `backend/pyproject.toml:11`, `backend/.env.example`, `app/lib/core/config/app_config.dart:14,34`, `app/lib/core/config/obfuscate.dart:NEW`, `app/lib/core/config/app_config_provider.dart:5`, `app/lib/core/storage/local_store.dart:7,52`, `app/tool/obfuscate.dart:NEW`, `app/test/core/config_obfuscation_test.dart:NEW`, `backend/README.md`, `app/README.md`.
- Verified: `cd backend && uv run ruff check .` (pass), `uv run mypy app` (0 errors, 63 files), `uv run pytest -q` (397 passed), `cd app && flutter analyze` (No issues), `flutter test` (434 passed, +4 new obfuscation tests).
- Deviations: `app/lib/core/network/network_providers.dart` left as-is (already watches `appConfigProvider`); no separate CDN expiry logic; `boto3` added as required dep (justified S3) not optional.

## Original

## Summary

Backend still writes media to local disk (`backend/uploads/media`) which is ephemeral on cloud hosts; need S3-compatible bucket backend with env-driven switch and presigned/public URL handling. Flutter `AppConfig` uses compile-time `String.fromEnvironment('API_BASE_URL')` only (`app/lib/core/config/app_config.dart:12`) so pointing the built APK/IPA at a new server requires a rebuild; need runtime override via `LocalStore` without rebuild. Current binary embeds plain `API_BASE_URL` string, trivially extractable via `strings`; need lightweight obfuscation at rest so secrets/config are not plain in the binary (backend secrets never ship to client).

## Files to touch

- `backend/app/core/config.py` — add bucket settings: `storage_backend` (`local`/`s3`), `s3_bucket`, `s3_region`, `s3_endpoint_url`, `s3_access_key_id`, `s3_secret_access_key`, `s3_public_base_url` / `media_base_url`, plus `LOCALLENS_S3_*` / `AWS_*` aliases; keep production validators for backend secrets out of client.
- `backend/app/core/storage.py` — NEW: `StorageBackend` abstraction (`save_bytes(key, data, content_type) -> url`, `delete`, `exists`); `LocalStorage` (current `uploads/media` via `Settings.resolve_media_dir`) and `S3Storage` (boto3 via `asyncio.to_thread`, PUT with `public-read` or presigned URL fallback); factory `get_storage(settings)`.
- `backend/app/features/media/service.py` — refactor `create_media_record`/`_write_thumbnail` to use `StorageBackend` instead of direct `Path.write_bytes`; keep local fallback, generate `url`/`thumbnail_url` from storage (local `/api/v1/media/files/...` vs S3 `https://bucket.../key`); update `find_media_path`/`get_media_file` to handle S3 URLs (redirect or 302) or keep local serving only when backend==local; keep `derive_media_hash` unchanged.
- `backend/app/features/media/router.py` — keep `/upload` and `/files/{filename}` but delegate to storage; add S3 redirect handling for `GET /files` when not local (optional 404 if S3 public).
- `backend/pyproject.toml` — add optional `boto3>=1.35` (and `botocore`) for S3; keep `aiosqlite`/`asyncpg` coexistence.
- `backend/.env.example` — document bucket env: `LOCALLENS_STORAGE_BACKEND=s3`, `LOCALLENS_S3_BUCKET`, `LOCALLENS_S3_REGION`, `LOCALLENS_S3_ENDPOINT_URL`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `LOCALLENS_MEDIA_BASE_URL`.
- `app/lib/core/config/app_config.dart` — keep `String.fromEnvironment` as compile-time default but add runtime decoding via obfuscator; expose `resolveApiBaseUrl` with decode layer.
- `app/lib/core/config/obfuscate.dart` — NEW: tiny XOR+Base64 `obfuscate`/`deobfuscate` helpers so plain URL/keys are not stored as cleartext in binary; compile-time value is obfuscated and decoded at runtime.
- `app/lib/core/config/app_config_provider.dart` — read runtime override from `LocalStore` (`getApiBaseUrl`/`setApiBaseUrl`) before falling back to `AppConfig.resolveApiBaseUrl()`; allows changing server without rebuild.
- `app/lib/core/storage/local_store.dart` — add `apiBaseUrl` get/set (`_apiBaseUrlKey`) in `session` box, with `restoreApiBaseUrl()`/`saveApiBaseUrl()`.
- `app/lib/core/network/network_providers.dart` — ensure `ApiClient` rebuilds when `appConfigProvider` runtime value changes (watch `localStoreProvider` already).
- `app/test/core/config_test.dart` — NEW (or `test/features/...`): verify obfuscation round-trip and `resolveApiBaseUrl` precedence (runtime override > dart-define > default); no secrets in plain.

## Out of scope

- Full CDN/signed-URL expiry policy beyond simple public S3 URL; no image resize lambda.
- Migrating existing local files to S3 in bulk; manual `aws s3 sync` documented only.
- Replacing Hive with `flutter_secure_storage` for tokens (tokens are runtime, not binary secrets); noted but not implemented here.
- Changing OTP/SMS, auth, or escalation flows.

## Verify command

```sh
cd backend && uv run ruff check . && uv run mypy app && uv run pytest -q
cd app && flutter analyze && flutter test
# or `make check`
```

## Notes

- Follow AGENTS.md §5/§6: smallest diff, stay inside file list, add dependency only with justification (boto3 for S3 — explain vs existing Pillow/SQLAlchemy).
- `config.py:42` production validators remain; new S3 keys are not required in `environment==development` (local fallback).
- `storage.py:NEW` must lazily import `boto3` so tests without it still pass; `pip install boto3` optional for local dev, required only when `storage_backend==s3`.
- App obfuscation is not crypto — just anti-`strings` via XOR+Base64 and `split` constants; real secret is that app ships no backend secrets (`LOCALLENS_JWT_SECRET` etc never leave server). Document this in code comment.
- Runtime override: `LocalStore.saveApiBaseUrl(url)` persists to Hive; `appConfigProvider` watches `localStoreProvider` so `ApiClient` baseUrl hot-reloads; deep links `locallens://` unaffected.
- Keep `make check` green: `ruff`/`mypy` strict, 397+ backend tests, 430+ flutter tests.
