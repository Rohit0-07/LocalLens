from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware

from app.api.router import api_router
from app.core.config import Settings, get_settings
from app.core.database import Database
from app.core.exceptions import AppError, app_error_handler, validation_error_handler
from app.core.logging import configure_logging
from app.core.ratelimit import SlidingWindowRateLimiter
from app.features.media.router import router as media_router


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    settings: Settings = app.state.settings
    if settings.environment == "development":
        await app.state.database.create_all()
        from app.core.data_sync import run_startup_sync

        await run_startup_sync(app.state.database)
    else:
        # Production (Postgres): schema is managed by Alembic migrations.
        # `alembic upgrade head` is run in the Docker entrypoint / manually.
        # Do not call create_all or data_sync here.
        pass
    yield
    await app.state.database.dispose()


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    configure_logging()
    # Ensure upload directory exists (cloud volume or local tmp)
    try:
        settings.resolve_media_dir().mkdir(parents=True, exist_ok=True)
    except Exception:
        pass
    app = FastAPI(title=settings.app_name, version=settings.version, lifespan=lifespan)
    app.state.settings = settings
    app.state.database = Database(settings.database_url)
    cors_origins = settings.get_cors_origins()
    app.add_middleware(
        CORSMiddleware,
        allow_origins=cors_origins,
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
    )
    from app.features.issues import service as issues_service

    app.state.search_rate_limiter = SlidingWindowRateLimiter(max_requests=60, window_seconds=60)
    app.state.geo_rate_limiter = SlidingWindowRateLimiter(max_requests=60, window_seconds=60)
    app.state.rep_rate_limiter = SlidingWindowRateLimiter(max_requests=30, window_seconds=60)
    app.state.gamification_rate_limiter = SlidingWindowRateLimiter(
        max_requests=5, window_seconds=60
    )
    issues_service.flag_rate_limiter.reset()
    app.state.flag_rate_limiter = issues_service.flag_rate_limiter
    app.add_exception_handler(AppError, app_error_handler)
    app.add_exception_handler(RequestValidationError, validation_error_handler)  # type: ignore[arg-type]

    @app.middleware("http")
    async def add_security_headers(
        request: Request, call_next: Callable[[Request], Awaitable[Response]]
    ) -> Response:
        response = await call_next(request)
        response.headers["X-Content-Type-Options"] = "nosniff"
        return response

    app.include_router(media_router, prefix="/api/v1/media", tags=["media"])
    app.include_router(api_router)
    return app


app = create_app()
