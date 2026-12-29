from datetime import UTC, datetime

import httpx
import pytest
from app.features.media.models import Media
from fastapi import FastAPI
from sqlalchemy import event


@pytest.mark.asyncio
async def test_reel_covers_match_first_photo_in_one_query(
    app: FastAPI, client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    async with app.state.database.session_factory() as session:
        for name in ["a", "b", "deleted", "other"]:
            session.add(
                Media(
                    url=f"/{name}.jpg",
                    thumbnail_url=f"/small/{name}.jpg",
                    watermark_label="test",
                    derived_hash=name,
                    deleted_at=datetime.now(UTC) if name == "deleted" else None,
                )
            )
        await session.commit()
    for name in ["a", "b", "deleted", "missing"]:
        response = await client.post(
            "/api/v1/issues",
            headers=auth_headers,
            json={
                "title": f"Damaged road {name}",
                "description": "Large pothole in the road",
                "category": "road",
                "latitude": 19.1136,
                "longitude": 72.8697,
                "is_anonymous": False,
                "media_urls": [f"/{name}.jpg", "/other.jpg"],
            },
        )
        assert response.status_code == 201, response.text

    queries = []

    @event.listens_for(app.state.database.engine.sync_engine, "before_cursor_execute")
    def count_media_reads(conn, cursor, statement, parameters, context, executemany):
        if "from media" in statement.lower():
            queries.append(statement)

    response = await client.get("/api/v1/feed", params={"type": "issue"})
    assert response.status_code == 200
    assert {row["media_urls"][0]: row.get("thumbnail_url") for row in response.json()} == {
        "/a.jpg": "/small/a.jpg",
        "/b.jpg": "/small/b.jpg",
        "/deleted.jpg": None,
        "/missing.jpg": None,
    }
    assert len(queries) == 1
    await client.get("/api/v1/feed")
    assert len(queries) == 1
