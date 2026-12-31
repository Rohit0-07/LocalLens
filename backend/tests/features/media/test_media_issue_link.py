"""Feature F-A (backend): media <-> issue linking.

Covers:
  - creating an issue with ``media_urls`` links each Media row to the issue
    (``Media.issue_id`` is set),
  - linked media cannot be deleted (409) — this proves the linkage is enforced,
  - an issue created without media links nothing.
"""

import base64
from io import BytesIO

import httpx
import pytest
from app.core.exceptions import AppError
from app.features.issues import service
from app.features.issues.models import Issue
from app.features.media.models import Media
from fastapi import FastAPI
from PIL import Image
from sqlalchemy import func, select

pytestmark = pytest.mark.asyncio


async def _upload_media(client: httpx.AsyncClient, headers: dict[str, str]) -> dict:
    buffer = BytesIO()
    Image.new("RGB", (64, 64), color=(130, 40, 90)).save(buffer, format="JPEG")
    b64 = base64.b64encode(buffer.getvalue()).decode("utf-8")
    res = await client.post(
        "/api/v1/media/upload",
        json={
            "base64_payload": b64,
            "is_in_app_camera": True,
            "captured_lat": 19.11,
            "captured_lng": 72.87,
        },
        headers=headers,
    )
    assert res.status_code == 201, res.text
    return res.json()


async def _linked_media_rows(app, media_ids: list[str]) -> list[Media]:
    async with app.state.database.session_factory() as session:
        stmt = select(Media).where(Media.id.in_(media_ids))
        return (await session.execute(stmt)).scalars().all()


async def test_issue_links_uploaded_media(
    app, client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    """Media listed in an issue's media_urls get issue_id set; delete is blocked."""
    m1 = await _upload_media(client, auth_headers)
    m2 = await _upload_media(client, auth_headers)

    issue_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Deep pothole near the bus stop",
            "description": "Three tires punctured this week",
            "category": "road",
            "latitude": 19.1136,
            "longitude": 72.8697,
            "is_anonymous": False,
            "media_urls": [m1["url"], m2["url"]],
        },
        headers=auth_headers,
    )
    assert issue_res.status_code == 201, issue_res.text
    issue_id = issue_res.json()["id"]

    rows = await _linked_media_rows(app, [m1["id"], m2["id"]])
    assert len(rows) == 2
    for row in rows:
        assert row.issue_id == issue_id

    # Follow-up DELETE returning 409 proves the linkage is enforced
    for media in (m1, m2):
        res = await client.delete(f"/api/v1/media/{media['id']}", headers=auth_headers)
        assert res.status_code == 409


async def test_issue_without_media_links_nothing(
    app, client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    """An issue created without media_urls links no Media rows."""
    issue_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Deep pothole near the bus stop",
            "description": "Three tires punctured this week",
            "category": "road",
            "latitude": 19.1136,
            "longitude": 72.8697,
            "is_anonymous": False,
        },
        headers=auth_headers,
    )
    assert issue_res.status_code == 201, issue_res.text
    issue_id = issue_res.json()["id"]

    async with app.state.database.session_factory() as session:
        stmt = select(Media).where(Media.issue_id == issue_id)
        rows = (await session.execute(stmt)).scalars().all()
    assert rows == []


@pytest.mark.parametrize("step", ["link", "reload"])
async def test_report_creation_failure_rolls_back_and_can_retry(
    app: FastAPI,
    client: httpx.AsyncClient,
    auth_headers: dict[str, str],
    monkeypatch: pytest.MonkeyPatch,
    step: str,
) -> None:
    photo_url = "/api/v1/media/files/atomic-photo.jpg"
    profile = await client.get("/api/v1/auth/me", headers=auth_headers)
    async with app.state.database.session_factory() as session:
        session.add(
            Media(
                id="atomic-photo",
                user_id=str(profile.json()["id"]),
                url=photo_url,
                thumbnail_url="/api/v1/media/files/atomic-cover.jpg",
                watermark_label="test",
                derived_hash="test",
            )
        )
        await session.commit()

    payload = {
        "title": "Deep pothole near the bus stop",
        "description": "Three tires punctured this week",
        "category": "road",
        "latitude": 19.1136,
        "longitude": 72.8697,
        "is_anonymous": False,
        "media_urls": [photo_url],
    }

    async def unavailable(*args: object, **kwargs: object) -> None:
        raise AppError("Temporary test failure", status_code=503, code="test_unavailable")

    with monkeypatch.context() as patch:
        if step == "link":
            patch.setattr(service, "_link_media_to_issue", unavailable)
        else:
            patch.setattr(service, "_reloaded_issue", unavailable)
        failed = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
        assert failed.status_code == 503

    async with app.state.database.session_factory() as session:
        assert await session.scalar(select(func.count(Issue.id))) == 0
        media = await session.get(Media, "atomic-photo")
        assert media is not None and media.issue_id is None

    retried = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
    assert retried.status_code == 201, retried.text
    async with app.state.database.session_factory() as session:
        assert await session.scalar(select(func.count(Issue.id))) == 1
        media = await session.get(Media, "atomic-photo")
        assert media is not None and media.issue_id == retried.json()["id"]


@pytest.mark.parametrize(
    ("field", "state"),
    [
        ("media_urls", "foreign"),
        ("media_url", "foreign"),
        ("video_url", "foreign"),
        ("media_urls", "deleted"),
        ("media_urls", "unregistered"),
        ("media_urls", "ownerless"),
        ("media_urls", "ambiguous"),
    ],
)
async def test_invalid_attachment_rejects_whole_report(
    app, client, auth_headers, create_user_headers, field, state
):
    owned = await _upload_media(client, auth_headers)
    uploader = await create_user_headers("+919876540001") if state == "foreign" else auth_headers
    other = await _upload_media(client, uploader)
    url = other["thumbnail_url"] if field == "media_url" else other["url"]
    if state == "deleted":
        response = await client.delete(f"/api/v1/media/{other['id']}", headers=auth_headers)
        assert response.status_code == 200
    elif state == "unregistered":
        url = "https://example.invalid/unregistered.jpg"
    elif state in {"ownerless", "ambiguous"}:
        async with app.state.database.session_factory() as session:
            row = await session.get(Media, other["id"])
            if state == "ownerless":
                row.user_id = None
            else:
                row.thumbnail_url = owned["url"]
            await session.commit()

    payload = {
        "title": "Damaged road",
        "latitude": 19.11,
        "longitude": 72.87,
        "is_anonymous": field != "media_url",
        "media_urls": [owned["url"]],
    }
    if field == "media_urls":
        payload[field].append(url)
    else:
        payload[field] = url
    response = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
    assert response.status_code == 422
    assert response.json()["code"] == "invalid_attachment"
    async with app.state.database.session_factory() as session:
        assert await session.scalar(select(func.count(Issue.id))) == 0
    rows = await _linked_media_rows(app, [owned["id"], other["id"]])
    assert len(rows) == 2
    assert all(row.issue_id is None for row in rows)
    assert sum(row.deleted_at is not None for row in rows) == int(state == "deleted")


async def test_anonymous_author_can_link_thumbnail_but_cannot_reuse_original(
    app, client, auth_headers
):
    photo = await _upload_media(client, auth_headers)
    payload = {
        "title": "Broken pavement",
        "latitude": 19.11,
        "longitude": 72.87,
        "is_anonymous": True,
        "media_url": photo["thumbnail_url"],
    }
    created = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
    assert created.status_code == 201
    payload["media_url"] = photo["url"]
    duplicate = await client.post("/api/v1/issues", json=payload, headers=auth_headers)
    assert duplicate.status_code == 422
    assert duplicate.json()["code"] == "invalid_attachment"
    async with app.state.database.session_factory() as session:
        assert await session.scalar(select(func.count(Issue.id))) == 1
        row = await session.get(Media, photo["id"])
        assert row.issue_id == created.json()["id"]
