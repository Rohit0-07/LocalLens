# cloud-ready: Make backend + app ready for cloud deployment with minimal env

Status: Done

## Report

- Files: `backend/app/core/config.py:17,37,83`, `backend/app/core/database.py:22`, `backend/app/main.py:17,34,45`, `backend/app/features/media/service.py:15,34`, `backend/app/api/health.py:8`, `backend/alembic/env.py:20`, `backend/pyproject.toml:11`, `backend/Dockerfile:NEW`, `backend/.dockerignore:NEW`, `backend/.env.example`, `app/lib/core/config/app_config.dart:36`, `app/README.md`, `backend/README.md`, `README.md` — one line each.
- Verified: `cd backend && uv run ruff check .` (pass), `uv run mypy app` (0 errors in 62 files), `uv run pytest -q` (397 passed in 143s), `cd app && flutter analyze` (No issues), `flutter test` (430 passed).
- Deviations: no root `Dockerfile`/`docker-compose.yml` added (backend/Dockerfile suffices; ticket listed as optional); `alembic.ini` left generic as-is; `app_config_provider.dart`, `AndroidManifest.xml`, `Info.plist` verified no code change needed (docs only).

## Original

## Summary

LocalLens runs only on local SQLite (`sqlite+aiosqlite:///...`) and `127.0.0.1:8000` / `10.0.2.2:8000` hardcoding. There is no container image, no Postgres support, and production secrets/health/migrations rely on dev-only paths (`create_all` in `app/main.py:20`, sqlite adapter in `app/core/database.py:12`). For cloud, a deployer using a managed Postgres provider and a hosted backend (Render/Fly/Railway/etc) should only need to set minimal env (`DATABASE_URL`, `LOCALLENS_JWT_SECRET`, `LOCALLENS_ANON_HMAC_SECRET`, `LOCALLENS_CORS_ORIGINS`, and `API_BASE_URL` dart-define for the Flutter app) and have everything else — migrations, CORS, media uploads, camera/location permissions, deep links — work as in local.

## Files to touch

- `backend/app/core/config.py` — normalize `DATABASE_URL`/`LOCALLENS_DATABASE_URL` (accept `postgres://`/`postgresql://` → `postgresql+asyncpg://`, `DATABASE_URL` without prefix), env-aware `cors_origins` parsing (comma string), expose `media_dir`, make `get_settings` cloud-safe.
- `backend/app/core/database.py` — remove sqlite-only assumptions, support postgres/asyncpg engine kwargs, keep sqlite StaticPool only for memory tests, silence sqlite adapter only when needed.
- `backend/app/main.py` — production lifespan: run Alembic `upgrade head` (or at least not skip DB init), add `/health` readiness, keep data_sync only for dev, inject settings via `SettingsDep`, add trusted proxy/security headers minimal.
- `backend/app/features/media/service.py` — make `UPLOAD_DIR` configurable from `Settings.media_dir` / `LOCALLENS_MEDIA_DIR` instead of hardcoded `backend/uploads/media`; ensure dir creation.
- `backend/app/api/health.py` — include DB ping in health when available.
- `backend/alembic/env.py` — use normalized `database_url` (same conversion as config) so `alembic upgrade head` works against Postgres.
- `backend/alembic.ini` — keep generic; no hardcoded url.
- `backend/pyproject.toml` — add `asyncpg` (and keep `aiosqlite` for dev/tests) for postgres.
- `backend/Dockerfile` — NEW: multi-stage uv-based image, `alembic upgrade head` on start, `uvicorn app.main:app --host 0.0.0.0 --port $PORT`.
- `backend/.dockerignore` — NEW.
- `Dockerfile` (repo root optional) or `docker-compose.yml` — NEW if needed for local prod parity; otherwise document.
- `.env.example` / `backend/.env.example` — document minimal prod vars: `LOCALLENS_ENVIRONMENT=production`, `DATABASE_URL`, `LOCALLENS_JWT_SECRET`, `LOCALLENS_ANON_HMAC_SECRET`, `LOCALLENS_CORS_ORIGINS`, `LOCALLENS_MEDIA_DIR`.
- `app/lib/core/config/app_config.dart` — verify `resolveApiBaseUrl` already handles `--dart-define=API_BASE_URL` for cloud; keep `apiBaseUrl` configurable, ensure https works, add doc for release build.
- `app/lib/core/config/app_config_provider.dart` — keep override seam for tests/cloud flavour.
- `app/README.md` / `backend/README.md` / `README.md` — add “Deploy to cloud” section: backend env, `API_BASE_URL` dart-define, camera/location permissions already in `AndroidManifest.xml`/`Info.plist` remain valid — no code change needed, just ensure `usesCleartextTraffic` note and `NSAppTransportSecurity` allow https.
- `app/android/app/src/main/AndroidManifest.xml` — verify `INTERNET`, `CAMERA`, `ACCESS_FINE_LOCATION` etc. already present; keep `usesCleartextTraffic=true` for dev, document prod https.
- `app/ios/Runner/Info.plist` — verify `NSCameraUsageDescription` etc. present; no change unless missing.

## Out of scope

- Migrating media to S3/GCS or CDN; local `uploads/media` stays (volume mount in container).
- External SMS gateway / FCM / APNS integration.
- Full CI/CD pipeline YAML (GitHub Actions) beyond Dockerfile.
- Changing app UI/UX, adding new endpoints, or altering DB schema beyond config normalization.
- Offline outbox / data_sync postgres port (stays sqlite-specific dev tool, guarded).

## Verify command

```sh
make check
# targeted fallback if flutter not on PATH:
# cd backend && uv run ruff check . && uv run mypy app && uv run pytest -q
# cd app && flutter analyze
```

## Notes

- Follow AGENTS.md §5/§6: smallest diff, stay inside file list, no new deps without justification (only `asyncpg` for Postgres, explain in commit).
- `config.py:42` production validators must remain strict (`jwt_secret`/`anon_hmac_secret` ≥32ch, `otp_master_code` forbidden in prod).
- `database.py:25` `StaticPool` only for `sqlite:///:memory:` tests; postgres must use default async pool.
- `alembic/env.py:20` must normalize url same as `config.py` (handle `postgres://` from providers like Heroku/Supabase/Neon).
- App side: `AppConfig.resolveApiBaseUrl` already respects `--dart-define=API_BASE_URL` (`app/lib/core/config/app_config.dart:12`); cloud deploy just needs `flutter build apk --dart-define=API_BASE_URL=https://api.example.com/api/v1` — no code change, only docs. Verify `Dio` `api_client.dart` handles https without `usesCleartextTraffic` restriction.
- Camera/location permissions are already declared (`app/android/.../AndroidManifest.xml:9,14`, `app/ios/.../Info.plist:27,30`); confirm they still pass `flutter analyze`.
- Keep `make backend` (`make sync-db`/`make sync-export`) local-only; cloud uses Postgres + migrations, not `create_all`.
