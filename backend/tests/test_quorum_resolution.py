from datetime import UTC, datetime, timedelta

import httpx
import pytest
import pytest_asyncio
from app.features.issues import service
from app.features.issues.models import Issue, QuorumVote, Win
from fastapi import FastAPI
from sqlalchemy import select, text


@pytest_asyncio.fixture
async def admin_headers(client: httpx.AsyncClient, app: FastAPI) -> dict[str, str]:
    """Authentication headers for an admin user (see tests/features/issues/test_flagging.py)."""
    admin_phone = "+919999900009"
    await client.post("/api/v1/auth/otp/request", json={"phone": admin_phone})
    res = await client.post(
        "/api/v1/auth/otp/verify", json={"phone": admin_phone, "code": "000000"}
    )
    token = res.json()["access_token"]
    async with app.state.database.session_factory() as session:
        await session.execute(
            text("UPDATE users SET is_admin = 1, role = 'admin' WHERE phone = :phone"),
            {"phone": admin_phone},
        )
        await session.commit()
    return {"Authorization": f"Bearer {token}"}


@pytest.mark.parametrize("seconds_from_deadline", [-1, 0, 1], ids=["before", "at", "after"])
async def test_quorum_resolution_confirmation_threshold(
    app: FastAPI,
    client: httpx.AsyncClient,
    auth_headers: dict[str, str],
    create_user_headers,
    monkeypatch: pytest.MonkeyPatch,
    seconds_from_deadline: int,
) -> None:
    # 1. Create issue
    create_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Broken storm drain cover on main junction",
            "category": "safety",
            "latitude": 19.1136,
            "longitude": 72.8697,
        },
        headers=auth_headers,
    )
    issue_id = create_res.json()["id"]

    # 2. Authority submits resolution
    resolve_res = await client.post(
        f"/api/v1/issues/{issue_id}/resolve",
        json={
            "resolution_proof": "https://cdn.locallens.in/proofs/drain_fixed.jpg",
            "notes": "Replaced cover",
        },
        headers=auth_headers,
    )
    assert resolve_res.status_code == 200
    assert resolve_res.json()["status"] == "pending_quorum"
    assert (
        resolve_res.json()["resolution_proof"] == "https://cdn.locallens.in/proofs/drain_fixed.jpg"
    )

    # 3. Three neighbor confirmations
    u1_headers = await create_user_headers("+919000000001")
    u2_headers = await create_user_headers("+919000000002")
    u3_headers = await create_user_headers("+919000000003")

    vote1 = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={"vote": "confirm", "latitude": 19.1140, "longitude": 72.8700},
        headers=u1_headers,
    )
    assert vote1.status_code == 200
    assert vote1.json()["status"] == "pending_quorum"
    assert vote1.json()["confirmations_count"] == 1

    vote2 = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={"vote": "confirm", "latitude": 19.1138, "longitude": 72.8695},
        headers=u2_headers,
    )
    assert vote2.status_code == 200
    assert vote2.json()["status"] == "pending_quorum"
    assert vote2.json()["confirmations_count"] == 2

    async with app.state.database.session_factory() as session:
        issue = await session.get(Issue, issue_id)
        assert issue is not None
        assert issue.quorum_expires_at is not None
        vote_time = issue.quorum_expires_at + timedelta(seconds=seconds_from_deadline)
    monkeypatch.setattr(service, "_utc_now", lambda: vote_time)

    vote3 = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={"vote": "confirm", "latitude": 19.1136, "longitude": 72.8697},
        headers=u3_headers,
    )
    async with app.state.database.session_factory() as session:
        issue = await session.get(Issue, issue_id)
        assert issue is not None
        votes = await session.scalars(select(QuorumVote).where(QuorumVote.issue_id == issue_id))
        wins = await session.scalars(select(Win).where(Win.issue_id == issue_id))

        if seconds_from_deadline < 0:
            assert vote3.status_code == 200
            assert vote3.json()["status"] == "resolved"
            assert issue.confirmations_count == len(votes.all()) == 3
            assert issue.resolved_at is not None
            assert len(wins.all()) == 1
        else:
            assert vote3.status_code == 400
            assert vote3.json()["code"] == "quorum_expired"
            assert issue.status == "pending_quorum"
            assert issue.confirmations_count == len(votes.all()) == 2
            assert issue.resolved_at is None
            assert wins.first() is None


@pytest.mark.parametrize("stale_counts", [False, True], ids=["current-counts", "stale-counts"])
async def test_quorum_resolution_dispute_fallback(
    app: FastAPI,
    client: httpx.AsyncClient,
    auth_headers: dict[str, str],
    create_user_headers,
    stale_counts: bool,
) -> None:
    create_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Streetlight unserviceable near school",
            "category": "power",
            "latitude": 19.1136,
            "longitude": 72.8697,
        },
        headers=auth_headers,
    )
    issue_id = create_res.json()["id"]

    resolve_url = f"/api/v1/issues/{issue_id}/resolve"
    first_proof = await client.post(
        resolve_url,
        json={"resolution_proof": "https://cdn.locallens.in/proofs/light_initial.jpg"},
        headers=auth_headers,
    )
    assert first_proof.status_code == 200

    proof_url = "https://cdn.locallens.in/proofs/light_fixed.jpg"
    replacement = await client.post(
        resolve_url,
        json={"resolution_proof": proof_url, "notes": "Installed replacement fixture"},
        headers=auth_headers,
    )
    assert replacement.status_code == 200
    assert replacement.json()["resolution_proof"] == proof_url

    for phone in ("+919000000001", "+919000000002"):
        confirmer_headers = await create_user_headers(phone)
        confirm = await client.post(
            f"/api/v1/issues/{issue_id}/quorum-vote",
            json={"vote": "confirm", "latitude": 19.1137, "longitude": 72.8698},
            headers=confirmer_headers,
        )
        assert confirm.status_code == 200

    disputer_headers = await create_user_headers("+919000000099")
    dispute_res = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={
            "vote": "dispute",
            "latitude": 19.1137,
            "longitude": 72.8698,
            "reason": "Light is still flickering and dark at night",
        },
        headers=disputer_headers,
    )
    assert dispute_res.status_code == 200
    data = dispute_res.json()
    assert data["status"] == "disputed"
    assert data["confirmations_count"] == 2
    assert data["disputes_count"] == 1

    async with app.state.database.session_factory() as session:
        issue = await session.get(Issue, issue_id)
        assert issue is not None
        original_deadline = issue.quorum_expires_at
        if stale_counts:
            issue.confirmations_count = 0
            issue.disputes_count = 0
            await session.commit()

    blocked = await client.post(
        resolve_url,
        json={"resolution_proof": "https://cdn.locallens.in/proofs/light_retry.jpg"},
        headers=auth_headers,
    )
    assert blocked.status_code == 409
    assert blocked.json()["code"] == "quorum_voting_started"

    async with app.state.database.session_factory() as session:
        issue = await session.get(Issue, issue_id)
        assert issue is not None
        assert issue.resolution_proof == proof_url
        assert issue.resolution_notes == "Installed replacement fixture"
        assert issue.quorum_expires_at == original_deadline
        assert issue.status == "disputed"
        assert issue.confirmations_count == (0 if stale_counts else 2)
        assert issue.disputes_count == (0 if stale_counts else 1)
        votes = await session.scalars(
            select(QuorumVote.vote).where(QuorumVote.issue_id == issue_id)
        )
        assert sorted(votes.all()) == ["confirm", "confirm", "dispute"]
        assert await session.scalar(select(Win.id).where(Win.issue_id == issue_id)) is None


async def test_quorum_vote_out_of_radius_rejection(
    client: httpx.AsyncClient, auth_headers: dict[str, str], create_user_headers
) -> None:
    create_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Water leakage from main pipe",
            "category": "water",
            "latitude": 19.1136,
            "longitude": 72.8697,
        },
        headers=auth_headers,
    )
    issue_id = create_res.json()["id"]

    await client.post(
        f"/api/v1/issues/{issue_id}/resolve",
        json={"resolution_proof": "https://cdn.locallens.in/proofs/leak_fixed.jpg"},
        headers=auth_headers,
    )

    far_user_headers = await create_user_headers("+919000000888")
    far_vote = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={"vote": "confirm", "latitude": 19.3000, "longitude": 72.9500},
        headers=far_user_headers,
    )
    assert far_vote.status_code == 400
    assert far_vote.json()["code"] == "out_of_radius"


async def test_quorum_duplicate_vote_prevention(
    client: httpx.AsyncClient, auth_headers: dict[str, str], create_user_headers
) -> None:
    create_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Open manhole cover",
            "category": "safety",
            "latitude": 19.1136,
            "longitude": 72.8697,
        },
        headers=auth_headers,
    )
    issue_id = create_res.json()["id"]

    await client.post(
        f"/api/v1/issues/{issue_id}/resolve",
        json={"resolution_proof": "https://cdn.locallens.in/proofs/manhole.jpg"},
        headers=auth_headers,
    )

    voter_headers = await create_user_headers("+919000000777")
    first_vote = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={"vote": "confirm", "latitude": 19.1136, "longitude": 72.8697},
        headers=voter_headers,
    )
    assert first_vote.status_code == 200

    second_vote = await client.post(
        f"/api/v1/issues/{issue_id}/quorum-vote",
        json={"vote": "confirm", "latitude": 19.1136, "longitude": 72.8697},
        headers=voter_headers,
    )
    assert second_vote.status_code == 400
    assert second_vote.json()["code"] == "already_voted"


@pytest.mark.parametrize(
    ("confirmations", "disputes", "expected"),
    [(0, 0, "verification_expired"), (2, 0, "verification_expired"), (0, 1, "disputed"), (3, 0, "resolved")],
)
async def test_quorum_expiration_fallback(
    app, client: httpx.AsyncClient, auth_headers: dict[str, str], admin_headers: dict[str, str],
    confirmations: int, disputes: int, expected: str,
) -> None:
    create_res = await client.post(
        "/api/v1/issues",
        json={
            "title": "Broken pavement tiles",
            "category": "road",
            "latitude": 19.1136,
            "longitude": 72.8697,
        },
        headers=auth_headers,
    )
    issue_id = create_res.json()["id"]

    resolve_res = await client.post(
        f"/api/v1/issues/{issue_id}/resolve",
        json={"resolution_proof": "https://cdn.locallens.in/proofs/tiles.jpg"},
        headers=auth_headers,
    )
    assert resolve_res.json()["status"] == "pending_quorum"

    # Manually expire the quorum in database
    async with app.state.database.session_factory() as session:
        issue = await session.get(Issue, issue_id)
        assert issue is not None
        issue.quorum_expires_at = datetime.now(UTC).replace(tzinfo=None) - timedelta(days=1)
        issue.confirmations_count = confirmations
        issue.disputes_count = disputes
        await session.commit()

    # Missing token -> 401; authenticated non-admin -> 403 (admin/moderator only)
    anon_check = await client.post(f"/api/v1/issues/{issue_id}/check-quorum-status")
    assert anon_check.status_code == 401
    citizen_check = await client.post(
        f"/api/v1/issues/{issue_id}/check-quorum-status", headers=auth_headers
    )
    assert citizen_check.status_code == 403
    assert citizen_check.json()["error_code"] == "admin_required"

    check_res = await client.post(
        f"/api/v1/issues/{issue_id}/check-quorum-status", headers=admin_headers
    )
    assert check_res.status_code == 200
    assert check_res.json()["status"] == expected
    repeated = await client.post(
        f"/api/v1/issues/{issue_id}/check-quorum-status", headers=admin_headers
    )
    assert repeated.status_code == 200
    assert repeated.json()["status"] == expected

    results = await client.get("/api/v1/search", params={"status": expected})
    assert results.status_code == 200
    assert [result["id"] for result in results.json()] == [issue_id]
