# syntax=docker/dockerfile:1
FROM python:3.12-slim AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# System deps for Pillow and asyncpg build
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq-dev gcc curl \
    && rm -rf /var/lib/apt/lists/*

# Install uv (fast pip replacement) for dep install, fallback to pip
COPY pyproject.toml README.md ./
COPY app ./app
COPY alembic ./alembic
COPY alembic.ini ./alembic.ini
COPY seed ./seed
# Install deps via pip (uv not guaranteed in image); cache layer
RUN pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir .

# Uploads volume — cloud providers mount ephemeral disk here; keep writable
RUN mkdir -p /app/uploads/media && chmod -R 777 /app/uploads

EXPOSE 8000

ENV PORT=8000 \
    LOCALLENS_ENVIRONMENT=production \
    PYTHONPATH=/app

# Entrypoint: run migrations then start server.
# Honors $PORT (Render/Railway/Fly) and $DATABASE_URL or $LOCALLENS_DATABASE_URL.
CMD sh -c "alembic upgrade head && uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000} --proxy-headers --forwarded-allow-ips='*'"
