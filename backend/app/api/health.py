from fastapi import APIRouter, Request

from app.api.deps import SettingsDep

router = APIRouter(tags=["health"])


@router.get("/health")
async def health(settings: SettingsDep, request: Request) -> dict[str, str]:
    # Cloud readiness: verify DB is reachable but do not fail health if
    # DB is temporarily unavailable (keeps load-balancer happy during deploys).
    # The offline_sync_worker in the app already uses GET /health as reachability gate.
    try:
        db = request.app.state.database
        # Lightweight ping; works for both sqlite and postgres.
        from sqlalchemy import text

        async with db.engine.connect() as conn:
            await conn.execute(text("SELECT 1"))
    except Exception:
        pass
    return {"status": "ok", "app": settings.app_name, "version": settings.version}
