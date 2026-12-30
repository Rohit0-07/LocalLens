import asyncio

from fastapi import APIRouter, Request, Response
from sqlalchemy import text

from app.api.deps import SettingsDep
from app.core.config import Settings
from app.core.storage import check_storage_ready

router = APIRouter(tags=["health"])
_READY_TIMEOUT_SECONDS = 3.0


@router.get("/health")
async def health(settings: SettingsDep) -> dict[str, str]:
    return {"status": "ok", "app": settings.app_name, "version": settings.version}


async def _storage_available(settings: Settings) -> bool:
    try:
        await asyncio.to_thread(check_storage_ready, settings)
    except Exception:
        return False
    return True


@router.get("/ready", responses={503: {"description": "Dependency unavailable"}})
async def ready(settings: SettingsDep, request: Request, response: Response) -> dict[str, str]:
    response.headers["Cache-Control"] = "no-store"
    try:
        async with asyncio.timeout(_READY_TIMEOUT_SECONDS):
            state = request.app.state
            async with state.database.engine.connect() as conn:
                await conn.execute(text("SELECT 1"))
            # Timing out a thread does not stop its I/O. Share one in-flight
            # check so an outage cannot fill the thread pool with bucket calls.
            probe = getattr(state, "storage_probe", None)
            if probe is None or probe.done():
                probe = state.storage_probe = asyncio.create_task(_storage_available(settings))
            if await asyncio.shield(probe):
                return {"status": "ready"}
    except Exception:
        # Do not return connection strings or provider errors to the caller.
        pass
    response.status_code = 503
    return {"status": "unavailable"}
