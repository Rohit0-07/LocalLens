"""Test suite validating seed data authenticity, completeness, relational integrity, and schema drift guard."""

import json
from pathlib import Path

import pytest
from app.core.config import Settings
from app.core.database import Database
from app.core.seed_schema import inspect_schema_drift
from app.features.auth.service import verify_otp
from app.features.issues.models import Comment, Issue, Upvote, Win
from app.features.wards.models import LocalTalkPost, Notice
from sqlalchemy import select

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
SEED_DATA_DIR = REPO_ROOT / "seed" / "data"
SEED_MEDIA_DIR = REPO_ROOT / "seed" / "media"


def test_seed_schema_drift_is_synced() -> None:
    """Ensure that all SQLAlchemy models and fields are registered and synchronized."""
    report = inspect_schema_drift(SEED_DATA_DIR)
    assert report["synced"] is True, f"Schema drift detected: {report}"
    assert len(report["unseeded_models"]) == 0
    assert len(report["missing_fields"]) == 0


def test_wards_authenticity_and_boundaries() -> None:
    """Verify that ward data reflects realistic Mumbai municipal wards with valid polygon boundaries."""
    path = SEED_DATA_DIR / "wards.json"
    assert path.exists()
    with path.open(encoding="utf-8") as f:
        wards = json.load(f)

    assert len(wards) >= 10, f"Expected at least 10 wards, found {len(wards)}"
    ward_slugs = {w["slug"] for w in wards}
    assert "ward-45-urban-central" in ward_slugs
    assert "ward-18-coastal-west" in ward_slugs
    assert "ward-12-metro-corridor" in ward_slugs

    for w in wards:
        assert w["name"] and len(w["name"]) > 5
        assert w["code"] and len(w["code"]) >= 3
        assert 18.8 <= w["center_latitude"] <= 19.4, (
            f"Ward {w['slug']} latitude out of Mumbai range"
        )
        assert 72.7 <= w["center_longitude"] <= 73.1, (
            f"Ward {w['slug']} longitude out of Mumbai range"
        )

        # Boundary ring checks
        boundary = w.get("boundary")
        assert boundary is not None and isinstance(boundary, list)
        assert len(boundary) >= 3, f"Ward {w['slug']} boundary must have >= 3 points"
        for pt in boundary:
            assert len(pt) == 2
            lat, lng = pt
            assert 18.8 <= lat <= 19.4
            assert 72.7 <= lng <= 73.1


def test_users_authenticity_and_validity() -> None:
    """Verify user accounts have realistic names, bios, usernames, and phone/email formatting."""
    path = SEED_DATA_DIR / "users.json"
    assert path.exists()
    with path.open(encoding="utf-8") as f:
        users = json.load(f)

    assert len(users) >= 20, f"Expected at least 20 users, found {len(users)}"
    admin_users = [u for u in users if u.get("is_admin")]
    assert len(admin_users) >= 1
    rep_users = [u for u in users if u.get("role") == "representative"]
    assert len(rep_users) >= 2

    for u in users:
        assert u.get("username") and len(u["username"]) >= 3
        assert u.get("display_name") and len(u["display_name"]) >= 3
        assert u.get("phone") or u.get("email"), f"User {u['id']} has neither phone nor email"
        if u.get("phone"):
            assert u["phone"].startswith("+91"), f"User phone {u['phone']} must start with +91"
        if u.get("email"):
            assert "@" in u["email"] and "." in u["email"]


def test_issues_richness_and_natural_voice() -> None:
    """Verify issues have natural citizen phrasing, valid categories, and linked media."""
    path = SEED_DATA_DIR / "issues.json"
    with path.open(encoding="utf-8") as f:
        issues = json.load(f)

    assert len(issues) >= 40, f"Expected >= 40 issues, found {len(issues)}"
    categories = {"road", "water", "power", "lighting", "waste", "sewage", "other"}
    statuses = {
        "unacknowledged",
        "under_review",
        "escalating",
        "forwarded",
        "pending_quorum",
        "resolved",
        "disputed",
    }

    seen_categories = set()
    seen_statuses = set()

    for iss in issues:
        title = iss["title"]
        desc = iss["description"]
        assert len(title) >= 15, f"Title too short: {title}"
        assert len(desc) >= 30, f"Description too short for issue {iss['id']}"
        assert iss["category"] in categories
        assert iss["status"] in statuses
        seen_categories.add(iss["category"])
        seen_statuses.add(iss["status"])

        # Check coordinates are in Greater Mumbai bounds
        assert 18.8 <= iss["latitude"] <= 19.4
        assert 72.7 <= iss["longitude"] <= 73.1

        # Check media file physically exists
        if iss.get("media_url"):
            fname = Path(iss["media_url"]).name
            assert (SEED_MEDIA_DIR / fname).exists(), f"Missing media file {fname}"

    assert seen_categories == categories
    assert seen_statuses == statuses


@pytest.mark.asyncio
async def test_seed_database_relational_integrity_and_logins() -> None:
    """Verify full seed database execution, cross-table relationships, and immediate login readiness."""
    from seed import seed_database

    settings = Settings()
    db = Database(settings.database_url)
    try:
        await db.create_all()
        async with db.session_factory() as session:
            await seed_database(session, settings=settings, clear=True)

            # 1. Check user logins from seed state
            admin = await verify_otp(session, settings, "+919800000001", "000000")
            assert admin.is_admin is True

            rep = await verify_otp(session, settings, "+919800000002", "000000")
            assert rep.role == "representative"

            citizen = await verify_otp(session, settings, "+919876500001", "000000")
            assert citizen.role == "citizen"

            # 2. Check issues, upvotes, comments, and wins
            issue_count = len((await session.execute(select(Issue.id))).scalars().all())
            assert issue_count >= 40

            upvote_count = len((await session.execute(select(Upvote.issue_id))).all())
            assert upvote_count >= 100

            comment_count = len((await session.execute(select(Comment.id))).scalars().all())
            assert comment_count >= 30

            wins = (await session.execute(select(Win))).scalars().all()
            assert len(wins) >= 5
            for w in wins:
                assert w.before_image_url is not None
                assert w.after_image_url is not None

            # 3. Check notices and local talk posts
            notices = (await session.execute(select(Notice))).scalars().all()
            assert len(notices) >= 3

            talk_posts = (await session.execute(select(LocalTalkPost))).scalars().all()
            assert len(talk_posts) >= 3
    finally:
        await db.dispose()
