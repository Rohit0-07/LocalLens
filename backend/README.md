# LocalLens Backend

FastAPI + SQLAlchemy 2 (async) API for LocalLens, managed with [uv](https://docs.astral.sh/uv/).

## Layout

```
backend/
├── app/
│   ├── main.py            application factory (create_app) + lifespan
│   ├── api/               transport layer: router aggregation, deps, health
│   ├── core/              cross-cutting: config, database, security, exceptions, logging
│   └── features/          one folder per domain capability
│       ├── auth/          models / schemas / service / router — OTP + JWT
│       └── issues/        models / schemas / service / router — geo-anchored reports
└── tests/                 pytest suite mirroring features/
```

## Rules of the structure

- A feature owns its models, schemas, business logic (service) and HTTP surface (router).
  Files stay small: `service.py` holds logic, `router.py` only wires HTTP to the service.
- `core/` never imports from `features/` (features depend on core, never the reverse).
- Database sessions and auth come from `app/api/deps.py` (`SessionDep`, `CurrentUser`).
- All datetimes are UTC-naive; anything else will produce timezone bugs.
- Consumers talk to the API through schemas, never ORM objects.

## Commands

```sh
uv run uvicorn app.main:app --reload        # dev server on :8000
uv run pytest                               # tests
uv run ruff check . && uv run ruff format --check .
uv run mypy app
uv run alembic revision --autogenerate -m "..."   # schema evolution
uv run alembic upgrade head
```

## Configuration

Configure settings in `backend/.env` or with `LOCALLENS_` environment variables.
With `LOCALLENS_ENVIRONMENT=development` (the default), request a phone or email
OTP and read the latest six-digit code in the backend terminal. The INFO log
identifies the channel and omits the recipient. Resending replaces the code.
No SMS or email is sent. Other environments do not log codes.

Only automated tests running with `LOCALLENS_ENVIRONMENT=test` can use
`LOCALLENS_OTP_MASTER_CODE`. Development ignores old overrides. Production
rejects them at startup and requires a delivery provider before OTP login
can be offered.

`DATABASE_URL` (without prefix) is also honored as an alias for
`LOCALLENS_DATABASE_URL` — set by most PaaS providers (Heroku, Supabase,
Neon, Railway). `postgres://` and `postgresql://` are auto-normalized to
`postgresql+asyncpg://`; `sqlite://` to `sqlite+aiosqlite://`.

`LOCALLENS_CORS_ORIGINS` accepts `*` or a comma list
`https://app.example.com,https://admin.example.com` (also JSON list).

`LOCALLENS_MEDIA_DIR` overrides the upload folder (default `backend/uploads/media`,
`/app/uploads/media` inside Docker — mount a volume for persistence).

`LOCALLENS_STORAGE_BACKEND` (`local` default) switches media to S3-compatible
bucket (`s3`). When `s3`, set `LOCALLENS_S3_BUCKET` plus `AWS_ACCESS_KEY_ID` /
`AWS_SECRET_ACCESS_KEY` (aliases `LOCALLENS_S3_*` / `AWS_*` accepted),
optional `LOCALLENS_S3_REGION`, `LOCALLENS_S3_ENDPOINT_URL` (MinIO/R2), and
`LOCALLENS_S3_PUBLIC_BASE_URL` for custom CDN. Storage is via `app/core/storage.py`
(`LocalStorage` vs `S3Storage` via `boto3` + `asyncio.to_thread`); URLs become
`https://bucket.s3.region.amazonaws.com/<key>` instead of `/api/v1/media/files/...`,
and `GET /files/{name}` redirects to S3 when local file missing.

## Cloud deploy (minimal env)

```sh
# 1. Set only these on your host (Render/Railway/Fly/Supabase):
LOCALLENS_ENVIRONMENT=production
DATABASE_URL=postgresql://user:pass@host:5432/locallens?sslmode=require
LOCALLENS_JWT_SECRET=<32+ random chars>
LOCALLENS_ANON_HMAC_SECRET=<32+ random chars>
LOCALLENS_CORS_ORIGINS=https://your-app.example.com

# 2. Build & run via Docker (migrations run automatically):
docker build -t locallens-backend ./backend
docker run -p 8000:8000 --env-file .env locallens-backend
# or: docker compose up (see repo root if present)

# 3. Or without Docker:
uv run alembic upgrade head
uv run uvicorn app.main:app --host 0.0.0.0 --port $PORT --proxy-headers
```

Local dev stays `sqlite+aiosqlite:///./locallens.db`.
Migrations: `make backend` runs `alembic upgrade head` automatically before
`uvicorn --reload`; in production the Docker `CMD` does the same.

## Next steps (foundation gaps, by design)

- SMS provider integration for OTP delivery in production.
- Ward/geofence routing, duplicate guard, and the escalation ladder.
- Real password-less rep verification and the anonymous-identity (anon-ID) split.