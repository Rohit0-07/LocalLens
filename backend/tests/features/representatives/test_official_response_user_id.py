from datetime import UTC, datetime

import httpx
import pytest
from app.features.representatives import service as rep_service
from sqlalchemy import text

pytestmark = pytest.mark.asyncio


async def _setup_rep_and_issue(
    app,
    client: httpx.AsyncClient,
    phone: str = "+919876543301",
    ward: str = "Ward 45, Urban Central",
) -> tuple[dict[str, str], int, str, int]:
    """Helper creating a representative user and profile along with a ward issue."""
    await client.post("/api/v1/auth/otp/request", json={"phone": phone})
    res = await client.post("/api/v1/auth/otp/verify", json={"phone": phone, "code": "000000"})
    assert res.status_code == 200, res.text
    token = res.json()["access_token"]
    user_id = res.json()["user_id"]
    headers = {"Authorization": f"Bearer {token}"}

    rep_id = f"repr_{user_id}"
    async with app.state.database.session_factory() as session:
        await session.execute(
            text("""
            CREATE TABLE IF NOT EXISTS representative_profiles (
                id TEXT PRIMARY KEY,
                user_id INTEGER NOT NULL,
                official_name TEXT NOT NULL,
                title TEXT NOT NULL,
                ward TEXT NOT NULL,
                verified_at DATETIME NOT NULL
            )
            """)
        )
        await session.execute(
            text("""
            CREATE TABLE IF NOT EXISTS official_responses (
                id TEXT PRIMARY KEY,
                issue_id INTEGER NOT NULL,
                representative_id TEXT NOT NULL,
                message TEXT NOT NULL,
                estimated_resolution_days INTEGER NULL,
                status_update TEXT NULL,
                created_at DATETIME NOT NULL
            )
            """)
        )
        await session.execute(
            text("""
            INSERT INTO representative_profiles
            (id, user_id, official_name, title, ward, verified_at)
            VALUES (:id, :user_id, :official_name, :title, :ward, :verified_at)
            """),
            {
                "id": rep_id,
                "user_id": user_id,
                "official_name": "Hon. Sarah Jenkins",
                "title": "Ward Councilor",
                "ward": ward,
                "verified_at": datetime.now(UTC).replace(tzinfo=None),
            },
        )
        await session.commit()

    # Create an issue in that ward
    issue_payload = {
        "title": "Broken Streetlight on 5th Cross",
        "description": "Streetlight has been out for two weeks",
        "category": "electricity",
        "latitude": 12.9716,
        "longitude": 77.5946,
        "is_anonymous": False,
    }
    issue_res = await client.post("/api/v1/issues", json=issue_payload, headers=headers)
    assert issue_res.status_code == 201, issue_res.text
    issue_id = issue_res.json()["id"]

    async with app.state.database.session_factory() as session:
        await session.execute(
            text("UPDATE issues SET ward = :ward WHERE id = :id"),
            {"ward": ward, "id": issue_id},
        )
        await session.commit()

    return headers, user_id, rep_id, issue_id


async def test_official_response_returns_user_id_endpoint(app, client: httpx.AsyncClient) -> None:
    """Ensure POST and GET official-responses expose the representative's user_id."""
    rep_headers, rep_user_id, rep_id, issue_id = await _setup_rep_and_issue(
        app, client, phone="+919876543302"
    )

    # Post official response
    post_res = await client.post(
        f"/api/v1/issues/{issue_id}/official-response",
        json={
            "message": "Inspection completed. Repair team has been dispatched.",
            "estimated_resolution_days": 2,
            "status_update": "in_progress",
        },
        headers=rep_headers,
    )
    assert post_res.status_code == 201, post_res.text
    post_data = post_res.json()
    assert post_data["representative_id"] == rep_id
    assert post_data["user_id"] == rep_user_id

    # Retrieve official responses via public GET endpoint
    get_res = await client.get(f"/api/v1/issues/{issue_id}/official-responses")
    assert get_res.status_code == 200, get_res.text
    responses = get_res.json()
    assert isinstance(responses, list)
    assert len(responses) == 1
    assert responses[0]["id"] == post_data["id"]
    assert responses[0]["representative_id"] == rep_id
    assert responses[0]["user_id"] == rep_user_id
    assert responses[0]["official_name"] == "Hon. Sarah Jenkins"


async def test_get_official_responses_service_direct(app, client: httpx.AsyncClient) -> None:
    """Directly test service.get_official_responses returns user_id matching representative profile."""
    rep_headers, rep_user_id, rep_id, issue_id = await _setup_rep_and_issue(
        app, client, phone="+919876543303"
    )

    # Post official response
    await client.post(
        f"/api/v1/issues/{issue_id}/official-response",
        json={
            "message": "Acknowledged and scheduled for routine maintenance.",
            "status_update": "acknowledged",
        },
        headers=rep_headers,
    )

    async with app.state.database.session_factory() as session:
        responses = await rep_service.get_official_responses(session, issue_id)
        assert len(responses) == 1
        resp = responses[0]
        assert resp.representative_id == rep_id
        assert resp.user_id == rep_user_id
        assert resp.official_name == "Hon. Sarah Jenkins"
