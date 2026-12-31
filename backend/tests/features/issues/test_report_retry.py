import asyncio

import pytest
from app.core.config import Settings
from app.core.database import Database
from app.features.auth.models import User
from app.features.issues.models import Issue
from app.features.issues.schemas import IssueCreate
from app.features.issues.service import create_issue
from sqlalchemy import func, select

PAYLOAD = {
    "title": "Water leak near school",
    "latitude": 19.11,
    "longitude": 72.87,
    "client_draft_id": "draft-one",
}


@pytest.mark.asyncio
async def test_replay_returns_original_without_republish(client, auth_headers, create_user_headers):
    url = "/api/v1/issues"
    first = await client.post(url, json=PAYLOAD, headers=auth_headers)
    replay = await client.post(
        url, json={**PAYLOAD, "title": "Changed report title"}, headers=auth_headers
    )
    assert first.status_code == replay.status_code == 201
    assert first.json()["id"] == replay.json()["id"]
    assert replay.json()["title"] == PAYLOAD["title"]
    assert "client_draft_id" not in replay.json()
    other = await create_user_headers("+919876540009")
    separate = await client.post(url, json=PAYLOAD, headers=other)
    assert separate.status_code == 201
    assert separate.json()["id"] != first.json()["id"]

    removed = await client.delete(f"{url}/{first.json()['id']}", headers=auth_headers)
    assert removed.status_code in (200, 204)
    unavailable = await client.post(url, json=PAYLOAD, headers=auth_headers)
    assert unavailable.status_code == 404
    assert unavailable.json()["code"] == "report_retry_unavailable"


@pytest.mark.asyncio
async def test_concurrent_replays_create_one_report(tmp_path):
    settings = Settings(database_url=f"sqlite+aiosqlite:///{tmp_path / 'retry.db'}")
    database = Database(settings.database_url)
    try:
        await database.create_all()
        async with database.session_factory() as session:
            session.add(User(id=1))
            await session.commit()

        async def submit():
            async with database.session_factory() as session:
                return (await create_issue(session, IssueCreate(**PAYLOAD), reporter_id=1)).id

        ids = await asyncio.gather(submit(), submit())
        assert ids[0] == ids[1]
        async with database.session_factory() as session:
            assert await session.scalar(select(func.count(Issue.id))) == 1
    finally:
        await database.dispose()


@pytest.mark.asyncio
async def test_attachment_replay_keeps_original_link(app, client, auth_headers, register_uploads):
    from app.features.media.models import Media

    url = "/api/v1/media/files/replay.jpg"
    await register_uploads(url)
    payload = {**PAYLOAD, "media_urls": [url], "is_anonymous": True}
    first = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
    again = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
    assert first.status_code == again.status_code == 201
    assert first.json()["id"] == again.json()["id"]
    async with app.state.database.session_factory() as session:
        assert await session.scalar(select(func.count(Issue.id))) == 1
        assert await session.scalar(select(Media.issue_id)) == first.json()["id"]
