from typing import Any

import httpx
import pytest
import pytest_asyncio
from app.core.security import create_access_token
from app.features.auth.models import User
from app.features.issues.models import Flag, Issue, Win
from app.features.issues.service import build_search_blob
from app.features.representatives.models import RepresentativeProfile
from app.features.wards.models import Ward
from fastapi import FastAPI
from sqlalchemy import update
from sqlalchemy.ext.asyncio import AsyncSession

pytestmark = pytest.mark.asyncio

COORDINATES = {"latitude": 19.1136, "longitude": 72.8697}
WARD = "Ward 45, Urban Central"
PUBLIC = 1
RESOLVED = 2
PRIVATE = 3
PENDING = 4
HIDDEN = 5
UNASSIGNED = 6
MISMATCHED_WARD = 7
BANNED_REPORTER = 8


@pytest_asyncio.fixture
async def viewers(app: FastAPI) -> dict[str, dict[str, str]]:
    users = {
        "reporter": User(id=101),
        "resident": User(id=102),
        "assigned": User(id=103, role="representative"),
        "same_ward": User(id=104, role="representative"),
        "moderator": User(id=105, role="moderator"),
        "admin": User(id=106, is_admin=True),
        "banned": User(id=107, is_banned=True),
    }
    async with app.state.database.session_factory() as session:
        session.add_all(users.values())
        session.add(
            Ward(
                name=WARD,
                slug="ward-45",
                code="45",
                center_latitude=19.1136,
                center_longitude=72.8697,
            )
        )
        await session.flush()
        session.add_all(
            [
                RepresentativeProfile(
                    id="assigned", user_id=103, official_name="Assigned Rep", title="Rep", ward=WARD
                ),
                RepresentativeProfile(
                    id="same-ward", user_id=104, official_name="Second Rep", title="Rep", ward=WARD
                ),
            ]
        )
        await session.commit()

    headers = {
        name: {"Authorization": f"Bearer {create_access_token(str(user.id), app.state.settings)}"}
        for name, user in users.items()
    }
    headers["signed_out"] = {}
    guest = create_access_token("guest:visibility-test", app.state.settings)
    headers["guest"] = {"Authorization": f"Bearer {guest}"}
    return headers


@pytest_asyncio.fixture
async def reports(app: FastAPI, viewers: dict[str, dict[str, str]]) -> None:
    def make_report(report_id: int, **fields: Any) -> Issue:
        title = f"Visibility report {report_id}"
        category = fields.pop("category", "roads")
        ward = fields.pop("ward", WARD)
        return Issue(
            id=report_id,
            title=title,
            category=category,
            ward=ward,
            search_blob=build_search_blob(
                title=title, description="", category=category, ward=ward
            ),
            **COORDINATES,
            **fields,
        )

    async with app.state.database.session_factory() as session:
        session.add_all(
            [
                make_report(PUBLIC, reporter_id=101),
                make_report(
                    RESOLVED,
                    reporter_id=101,
                    is_shielded=True,
                    status="resolved",
                    assigned_representative_id="assigned",
                ),
                make_report(
                    PRIVATE,
                    reporter_id=101,
                    is_shielded=True,
                    is_anonymous=True,
                    assigned_representative_id="assigned",
                    category="water",
                ),
                make_report(
                    PENDING,
                    reporter_id=101,
                    is_shielded=True,
                    status="pending_quorum",
                    assigned_representative_id="assigned",
                    confirmations_count=2,
                ),
                make_report(
                    HIDDEN,
                    reporter_id=101,
                    is_hidden=True,
                    status="resolved",
                    category="waste",
                    flag_count=1,
                ),
                make_report(UNASSIGNED, is_shielded=True, is_anonymous=True),
                make_report(
                    MISMATCHED_WARD,
                    is_shielded=True,
                    assigned_representative_id="assigned",
                    ward="Ward 4",
                ),
                make_report(BANNED_REPORTER, is_shielded=True, reporter_id=107),
            ]
        )
        await session.flush()
        session.add(Flag(issue_id=HIDDEN, reporter_id=102, anon_id="fixture-flag", category="pii"))
        for report_id in (RESOLVED, HIDDEN):
            session.add(
                Win(
                    id=report_id,
                    issue_id=report_id,
                    title=f"Resolved visibility report {report_id}",
                    **COORDINATES,
                )
            )
        await session.commit()


@pytest.mark.usefixtures("reports")
async def test_public_discovery_and_counts(client: httpx.AsyncClient) -> None:
    for path, params in (
        ("issues", COORDINATES),
        ("issues/near-duplicate", COORDINATES),
        ("feed", {"type": "issue"}),
        ("geo/map-pins", {}),
        ("search", {"q": "Visibility report"}),
        ("search", {"q": "Visibility report", **COORDINATES}),
    ):
        response = await client.get(f"/api/v1/{path}", params=params)
        assert response.status_code == 200, response.text
        assert {report["id"] for report in response.json()} == {PUBLIC, RESOLVED}, path

    for path in ("users/101", "auth/users/101"):
        response = await client.get(f"/api/v1/{path}")
        assert response.status_code == 200, response.text
        profile = response.json()
        assert {report["id"] for report in profile["public_issues"]} == {PUBLIC, RESOLVED}
        assert profile["issues_count"] == 2
        assert profile["resolutions_count"] == 1
        assert profile["impact_score"] == 100

    detail = await client.get("/api/v1/wards/ward-45")
    assert detail.status_code == 200, detail.text
    ward = detail.json()
    assert ward["total_issues"] == 2
    assert ward["resolved_issues"] == 1
    assert ward["top_categories"] == ["roads"]
    assert {report["id"] for report in ward["recent_issues"]} == {PUBLIC, RESOLVED}
    assert all(rep["total_ward_issues"] == 2 for rep in ward["representatives"])

    response = await client.get("/api/v1/wards")
    assert response.status_code == 200, response.text
    assert response.json()["items"][0]["total_issues"] == 2


@pytest.mark.usefixtures("reports")
async def test_issue_and_related_reads_share_visibility(
    client: httpx.AsyncClient, viewers: dict[str, dict[str, str]]
) -> None:
    for report_id, eligible in (
        (PUBLIC, set(viewers)),
        (RESOLVED, set(viewers)),
        (PRIVATE, {"reporter", "assigned", "moderator", "admin"}),
        (PENDING, {"reporter", "assigned", "moderator", "admin"}),
        (HIDDEN, set()),
        (UNASSIGNED, {"moderator", "admin"}),
        (MISMATCHED_WARD, {"moderator", "admin"}),
        (BANNED_REPORTER, {"moderator", "admin"}),
    ):
        for viewer, headers in viewers.items():
            for suffix in ("", "/timeline", "/comments", "/official-responses"):
                response = await client.get(f"/api/v1/issues/{report_id}{suffix}", headers=headers)
                assert response.status_code == (200 if viewer in eligible else 404), (
                    report_id,
                    viewer,
                    suffix,
                    response.text,
                )
                if report_id == PRIVATE and not suffix and viewer in eligible:
                    expected_reporter = 101 if viewer == "reporter" else None
                    assert response.json()["reporter_id"] == expected_reporter


@pytest.mark.usefixtures("reports")
async def test_owner_and_assigned_representative_listings(
    client: httpx.AsyncClient, viewers: dict[str, dict[str, str]]
) -> None:
    for path in ("issues/my", "auth/me/issues"):
        response = await client.get(f"/api/v1/{path}", headers=viewers["reporter"])
        assert response.status_code == 200, response.text
        assert {report["id"] for report in response.json()} == {PUBLIC, RESOLVED, PRIVATE, PENDING}
        response = await client.get(f"/api/v1/{path}", headers=viewers["resident"])
        assert response.status_code == 200, response.text
        assert response.json() == []

    for viewer, expected_reports in (
        ("assigned", {PUBLIC, RESOLVED, PRIVATE, PENDING}),
        ("same_ward", {PUBLIC, RESOLVED}),
    ):
        response = await client.get("/api/v1/representatives/ward-issues", headers=viewers[viewer])
        assert response.status_code == 200, response.text
        assert {report["id"] for report in response.json()["items"]} == expected_reports
        assert response.json()["total"] == len(expected_reports)

    response = await client.get("/api/v1/representatives/by-user/103")
    assert response.status_code == 200, response.text
    assert response.json()["total_ward_issues"] == 2


@pytest.mark.usefixtures("reports")
@pytest.mark.parametrize(
    ("action", "payload", "new_status"),
    [
        ("acknowledge", None, "under_review"),
        ("resolve", {"resolution_proof": "https://example.org/photo"}, "pending_quorum"),
    ],
)
async def test_reopening_resolved_shielded_issue_requires_private_access(
    client: httpx.AsyncClient,
    viewers: dict[str, dict[str, str]],
    action: str,
    payload: dict[str, str] | None,
    new_status: str,
) -> None:
    response = await client.post(
        f"/api/v1/issues/{RESOLVED}/{action}", headers=viewers["same_ward"], json=payload
    )
    assert response.status_code == 404, response.text

    response = await client.get(f"/api/v1/issues/{RESOLVED}")
    assert response.status_code == 200, response.text
    report = response.json()
    assert report["status"] == "resolved"
    assert report["acknowledged_at"] is None
    assert report["resolution_proof"] is None

    response = await client.post(
        f"/api/v1/issues/{PUBLIC}/{action}", headers=viewers["same_ward"], json=payload
    )
    assert response.status_code == 200, response.text
    assert response.json()["status"] == new_status

    response = await client.post(
        f"/api/v1/issues/{RESOLVED}/{action}", headers=viewers["assigned"], json=payload
    )
    assert response.status_code == 200, response.text
    assert response.json()["status"] == new_status
    assert (await client.get(f"/api/v1/issues/{RESOLVED}")).status_code == 404


@pytest.mark.usefixtures("reports")
@pytest.mark.parametrize(
    ("report_id", "changed_fields"),
    [(PUBLIC, {"is_hidden": True}), (RESOLVED, {"status": "pending_quorum"})],
)
async def test_issue_mutation_response_uses_visibility_at_reload(
    client: httpx.AsyncClient,
    app: FastAPI,
    viewers: dict[str, dict[str, str]],
    monkeypatch: pytest.MonkeyPatch,
    report_id: int,
    changed_fields: dict[str, bool | str],
) -> None:
    commit = AsyncSession.commit

    async def commit_and_change_visibility(session: AsyncSession) -> None:
        await commit(session)
        async with app.state.database.session_factory() as other_session:
            await other_session.execute(
                update(Issue).where(Issue.id == report_id).values(changed_fields)
            )
            await commit(other_session)

    monkeypatch.setattr(AsyncSession, "commit", commit_and_change_visibility)
    response = await client.post(
        f"/api/v1/issues/{report_id}/upvote", headers=viewers["resident"], json=COORDINATES
    )
    assert response.status_code == 404, response.text
    assert response.json()["detail"] == "Issue not found"


@pytest.mark.usefixtures("reports")
async def test_protected_actions_require_visibility_before_changing_state(
    client: httpx.AsyncClient, viewers: dict[str, dict[str, str]], app: FastAPI
) -> None:
    response = await client.post(
        f"/api/v1/issues/{PENDING}/comments",
        headers=viewers["reporter"],
        json={"content": "Verification pending"},
    )
    assert response.status_code == 201, response.text
    comment_id = response.json()["id"]

    for method, suffix, payload in (
        ("POST", "/acknowledge", None),
        ("POST", "/resolve", {"resolution_proof": "https://example.org/photo"}),
        ("POST", "/quorum-vote", {"vote": "confirm", **COORDINATES}),
        ("POST", "/check-quorum-status", None),
        ("POST", "/upvote", COORDINATES),
        ("DELETE", "/upvote", None),
        ("POST", "/comments", {"content": "Verify report"}),
        ("DELETE", f"/comments/{comment_id}", None),
        ("POST", f"/comments/{comment_id}/delete", None),
        ("POST", "/flag", {"category": "other"}),
        ("POST", "/report-wrong-assignment", {"reason": "Check assignment"}),
        ("DELETE", "", None),
    ):
        response = await client.request(
            method, f"/api/v1/issues/{PENDING}{suffix}", headers=viewers["resident"], json=payload
        )
        assert response.status_code == 404, (suffix, response.text)

    for viewer in ("same_ward", "assigned"):
        response = await client.post(
            f"/api/v1/issues/{PENDING}/official-response",
            headers=viewers[viewer],
            json={"message": "Verification update", "status_update": "acknowledged"},
        )
        assert response.status_code == (201 if viewer == "assigned" else 404), response.text

    response = await client.get(f"/api/v1/issues/{PENDING}", headers=viewers["reporter"])
    assert response.status_code == 200, response.text
    report = response.json()
    assert report["status"] == "pending_quorum"
    assert report["confirmations_count"] == 2
    assert report["upvotes_count"] == 0
    assert report["comments_count"] == 1
    assert report["resolution_proof"] is None
    async with app.state.database.session_factory() as session:
        report_row = await session.get(Issue, PENDING)
        assert report_row is not None and report_row.flag_count == 0

    response = await client.get("/api/v1/representatives/by-user/103")
    assert response.status_code == 200, response.text
    assert response.json()["responded_ward_issues"] == 0
    assert response.json()["acknowledged_ward_issues"] == 0

    response = await client.get("/api/v1/users/101")
    assert response.status_code == 200, response.text
    assert response.json()["impact_score"] == 100

    response = await client.post(
        f"/api/v1/issues/{PENDING}/quorum-vote",
        headers=viewers["assigned"],
        json={"vote": "confirm", **COORDINATES},
    )
    assert response.status_code == 200, response.text
    assert response.json()["status"] == "resolved"
    assert response.json()["confirmations_count"] == 3

    response = await client.get(f"/api/v1/issues/{PENDING}/official-responses")
    assert response.status_code == 200, response.text
    assert [item["message"] for item in response.json()] == ["Verification update"]


@pytest.mark.usefixtures("reports")
async def test_linked_wins_follow_issue_visibility_and_hidden_issue_remains_in_moderation(
    client: httpx.AsyncClient, viewers: dict[str, dict[str, str]]
) -> None:
    response = await client.get(f"/api/v1/wins/{RESOLVED}")
    assert response.status_code == 200, response.text
    assert response.json()["issue_id"] == RESOLVED

    for path, params in (("wins", COORDINATES), ("feed", {"type": "win"})):
        response = await client.get(f"/api/v1/{path}", params=params)
        assert response.status_code == 200, response.text
        assert [win["issue_id"] for win in response.json()] == [RESOLVED]

    response = await client.delete(f"/api/v1/issues/{RESOLVED}", headers=viewers["reporter"])
    assert response.status_code == 200, response.text
    for report_id in (RESOLVED, HIDDEN):
        response = await client.get(f"/api/v1/wins/{report_id}")
        assert response.status_code == 404, response.text

    response = await client.get("/api/v1/feed", params={"type": "win"})
    assert response.status_code == 200, response.text
    assert response.json() == []

    response = await client.get(
        "/api/v1/admin/flagged-issues", params={"status": "hidden"}, headers=viewers["moderator"]
    )
    assert response.status_code == 200, response.text
    assert [item["issue_id"] for item in response.json()["items"]] == [HIDDEN]


@pytest.mark.usefixtures("reports")
async def test_media_follows_report_visibility(app, client, viewers, tmp_path):
    from app.features.media.models import Media

    app.state.settings = app.state.settings.model_copy(update={"media_dir": str(tmp_path)})
    async with app.state.database.session_factory() as db:
        for key in [PUBLIC, RESOLVED, PRIVATE, PENDING, HIDDEN]:
            paths = [f"{key}.jpg", f"thumb_{key}.jpg"]
            for name in paths:
                (tmp_path / name).write_bytes(b"fixture")
            db.add(Media(
                user_id="101", issue_id=key, watermark_label="test", derived_hash=str(key),
                url=f"/api/v1/media/files/{paths[0]}", thumbnail_url=f"/api/v1/media/files/{paths[1]}",
            ))
        await db.commit()

    for key in [PUBLIC, RESOLVED, PRIVATE, PENDING, HIDDEN]:
        for viewer, headers in viewers.items():
            allowed = key in (PUBLIC, RESOLVED) or (
                key in (PRIVATE, PENDING) and viewer in ("reporter", "assigned", "moderator", "admin")
            )
            for prefix in ("", "thumb_"):
                response = await client.get(f"/api/v1/media/files/{prefix}{key}.jpg", headers=headers)
                assert response.status_code == (200 if allowed else 404), (viewer, prefix, key)
                assert "location" not in response.headers
                assert (response.content == b"fixture") == allowed
                assert "no-store" in response.headers["cache-control"]


@pytest.mark.usefixtures("reports")
async def test_assigned_authority_proof_stays_private_during_quorum(app, client, viewers, tmp_path):
    from app.features.media.models import Media

    app.state.settings = app.state.settings.model_copy(update={"media_dir": str(tmp_path)})
    url = "/api/v1/media/files/authority.jpg"
    (tmp_path / "authority.jpg").write_bytes(b"proof")
    async with app.state.database.session_factory() as db:
        db.add(
            Media(
                user_id="103",
                url=url,
                thumbnail_url="/api/v1/media/files/thumb_authority.jpg",
                watermark_label="test",
                derived_hash="proof",
            )
        )
        await db.commit()
    assert (await client.get(url, headers=viewers["reporter"])).status_code == 404
    result = await client.post(
        f"/api/v1/issues/{PRIVATE}/resolve",
        headers=viewers["assigned"],
        json={"resolution_proof": url},
    )
    assert result.status_code == 200
    assert (await client.get(url, headers=viewers["reporter"])).content == b"proof"
    for name in ("resident", "same_ward", "signed_out"):
        assert (await client.get(url, headers=viewers[name])).status_code == 404
