import asyncio
from pathlib import Path

import httpx
from app.core.config import Settings
from app.features.auth.models import User
from app.features.issues.models import Flag, Issue, Win
from app.main import create_app
from fastapi import FastAPI
from sqlalchemy import event, func, select


async def test_category_summary_is_batched_and_private(
    app: FastAPI, client: httpx.AsyncClient, auth_headers: dict[str, str], create_user_headers
) -> None:
    other = await create_user_headers("+919876540001")
    async with app.state.database.session_factory() as session:
        session.add_all([Issue(title="Repair", latitude=19, longitude=72) for _ in range(3)])
        await session.flush()
        session.add(Win(id=22, issue_id=1, title="Fixed", latitude=19, longitude=72))
        session.add(Flag(issue_id=3, category="legacy private text", anon_id="private-key"))
        await session.commit()
    for headers, category in [(auth_headers, "spam"), (other, "abuse")]:
        response = await client.post(
            "/api/v1/issues/1/flag",
            headers=headers,
            json={"category": category, "details": "Private text"},
        )
        assert response.status_code == 201, response.text
        assert response.json()["flag_summary"]["has_flagged"] is True

    queries = []

    @event.listens_for(app.state.database.engine.sync_engine, "before_cursor_execute")
    def count_flag_queries(conn, cursor, statement, parameters, context, executemany):
        if "from flags" in statement.lower():
            queries.append(statement)

    for viewer, mine in [({}, False), (auth_headers, True), (other, True)]:
        queries.clear()
        feed = await client.get("/api/v1/feed", headers=viewer)
        assert feed.status_code == 200
        assert "Private text" not in feed.text
        rows = {item["id"]: item["flag_summary"] for item in feed.json()}
        assert rows[1] == {"counts": {"spam": 1, "abuse": 1}, "has_flagged": mine}
        assert rows[2] == {"counts": {}, "has_flagged": False}
        assert rows[22] == rows[1]
        assert rows[3] == {"counts": {"other": 1}, "has_flagged": False}
        assert "private-key" not in feed.text
        assert len(queries) == 1


async def test_simultaneous_flags_count_once_per_account(tmp_path: Path) -> None:
    # Independent connections exercise real transaction boundaries.
    app = create_app(
        Settings(
            environment="test",
            otp_master_code="000000",
            database_url=f"sqlite+aiosqlite:///{tmp_path / 'race.db'}",
        )
    )
    database = app.state.database
    await database.create_all()
    try:
        async with database.session_factory() as session:
            session.add_all(
                [User(id=1), User(id=2), Issue(id=1, title="Repair", latitude=19, longitude=72)]
            )
            await session.commit()
        from app.core.security import create_access_token

        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=app), base_url="http://test"
        ) as client:

            async def flag(user: int) -> int:
                token = create_access_token(str(user), app.state.settings)
                response = await client.post(
                    "/api/v1/issues/1/flag",
                    json={"category": "spam"},
                    headers={"Authorization": f"Bearer {token}"},
                )
                return response.status_code

            results = await asyncio.gather(flag(1), flag(1), flag(2))
            assert sorted(results) == [201, 201, 409]
            for _ in range(6):
                assert await flag(1) == 409
        async with database.session_factory() as session:
            assert await session.scalar(select(func.count(Flag.id))) == 2
            assert await session.scalar(select(Issue.flag_count)) == 2
    finally:
        await database.dispose()
