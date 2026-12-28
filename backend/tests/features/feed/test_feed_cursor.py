import datetime

import httpx
import pytest
from app.features.issues.models import Issue, Win
from app.features.wards.models import LocalTalkPost, Notice
from sqlalchemy import update

pytestmark = pytest.mark.asyncio

_ISSUE_PAYLOAD = {
    "title": "Cursor test issue",
    "description": "Same timestamp test",
    "category": "road",
    "latitude": 19.1136,
    "longitude": 72.8697,
    "is_anonymous": False,
}


async def _create_issue(client: httpx.AsyncClient, headers, idx: int) -> dict:
    payload = {**_ISSUE_PAYLOAD, "title": f"Cursor test issue {idx}"}
    resp = await client.post("/api/v1/issues", json=payload, headers=headers)
    assert resp.status_code == 201, resp.text
    return resp.json()


async def test_feed_keyset_does_not_drop_same_timestamp_items(
    app, client: httpx.AsyncClient, auth_headers: dict[str, str]
):
    """3 issues with identical created_at must paginate without loss via (created_at,id) keyset."""
    # Create 3 issues
    ids = []
    for i in range(3):
        data = await _create_issue(client, auth_headers, i)
        ids.append(data["id"])

    # Force identical created_at via DB
    fixed_dt = datetime.datetime(2026, 1, 1, 12, 0, 0)
    async with app.state.database.session_factory() as session:
        await session.execute(update(Issue).where(Issue.id.in_(ids)).values(created_at=fixed_dt))
        await session.commit()

    # Fetch feed page by page using cursor "<iso>|<id>"
    # First page limit=1
    first = await client.get("/api/v1/feed", params={"type": "issue", "limit": 1})
    assert first.status_code == 200, first.text
    first_items = first.json()
    assert len(first_items) == 1
    first_id = first_items[0]["id"]
    first_created = first_items[0]["created_at"]

    # Second page using cursor from first
    cursor1 = f"{first_created}|{first_id}"
    second = await client.get("/api/v1/feed", params={"type": "issue", "limit": 1, "cursor": cursor1})
    assert second.status_code == 200
    second_items = second.json()
    assert len(second_items) == 1
    second_id = second_items[0]["id"]
    assert second_id != first_id

    # Third page
    second_created = second_items[0]["created_at"]
    cursor2 = f"{second_created}|{second_id}"
    third = await client.get("/api/v1/feed", params={"type": "issue", "limit": 1, "cursor": cursor2})
    assert third.status_code == 200
    third_items = third.json()
    assert len(third_items) == 1
    third_id = third_items[0]["id"]
    assert third_id not in (first_id, second_id)

    all_three = {first_id, second_id, third_id}
    assert all_three == set(ids)

    # Bare ISO cursor (no id) should still return items strictly before timestamp (i.e. none in this setup, since all share same ts)
    # So using only iso should return 0 because all items are at same ts and strict < excludes them
    bare = await client.get("/api/v1/feed", params={"type": "issue", "limit": 10, "cursor": first_created})
    assert bare.status_code == 200
    # bare cursor with no id should not include any of the 3 (since they are all at same ts)
    bare_ids = {i["id"] for i in bare.json()}
    assert bare_ids.isdisjoint(set(ids)) or len(bare_ids) == 0  # no same-ts items returned


async def test_list_issues_near_keyset_directly(app, client: httpx.AsyncClient, auth_headers):
    """Direct service level: list_issues_near with created_before_id tie-breaker."""
    from app.features.issues.service import list_issues_near

    # Create 3 issues and force same timestamp
    ids = []
    for i in range(3):
        data = await _create_issue(client, auth_headers, 10 + i)
        ids.append(data["id"])
    fixed_dt = datetime.datetime(2026, 1, 2, 12, 0, 0)
    async with app.state.database.session_factory() as session:
        await session.execute(update(Issue).where(Issue.id.in_(ids)).values(created_at=fixed_dt))
        await session.commit()

    async with app.state.database.session_factory() as session:
        # First fetch: no cursor -> gets all 3 ordered desc (id desc)
        all_items = await list_issues_near(
            session, latitude=19.1136, longitude=72.8697, radius_km=5, status_filter=None, limit=10, offset=0
        )
        # Filter to only our 3 ids (other seeded issues may exist but have different ts)
        our = [it for it in all_items if it.id in ids]
        assert len(our) == 3
        # They should be ordered by id desc since same timestamp
        assert our[0].id == max(ids)
        # Now fetch page after first item using keyset
        first = our[0]
        page2 = await list_issues_near(
            session,
            latitude=19.1136,
            longitude=72.8697,
            radius_km=5,
            status_filter=None,
            limit=10,
            offset=0,
            created_before=first.created_at,
            created_before_id=first.id,
        )
        page2_our = [it for it in page2 if it.id in ids]
        assert len(page2_our) == 2
        assert first.id not in {it.id for it in page2_our}
        # Ensure no duplicate
        assert len({it.id for it in page2_our}) == 2


async def test_feed_cursor_preserves_items_with_identical_keys_across_types(
    app, client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    data = await _create_issue(client, auth_headers, 1)
    item_id = data["id"]
    timestamp = datetime.datetime(2026, 1, 1, 12)
    async with app.state.database.session_factory() as session:
        issue = await session.get(Issue, item_id)
        assert issue is not None and issue.reporter_id is not None
        issue.created_at = timestamp
        common = {
            "id": item_id,
            "created_at": timestamp,
            "latitude": issue.latitude,
            "longitude": issue.longitude,
        }
        session.add_all([
            Win(**common, issue_id=item_id, title="Test win"),
            Notice(**common, title="Test notice", description="Test notice description"),
            LocalTalkPost(
                **common,
                ward_slug="test-ward",
                author_id=issue.reporter_id,
                title="Test talk",
                body="Test talk body",
            ),
        ])
        await session.commit()

    cursor = None
    for expected_type in ("issue", "win", "notice", "local_talk"):
        params = {"limit": "1"}
        if cursor is not None:
            params["cursor"] = cursor
        response = await client.get("/api/v1/feed", params=params)
        assert response.status_code == 200, response.text
        items = response.json()
        assert len(items) == 1
        item = items[0]
        assert (item["id"], item["item_type"]) == (item_id, expected_type)
        cursor = f"{item['created_at']}|{item['id']}|{item['item_type']}"

    end = await client.get("/api/v1/feed", params={"limit": 1, "cursor": cursor})
    assert end.status_code == 200
    assert end.json() == []


@pytest.mark.parametrize("feed_type", ["notice", "local_talk", "win"])
async def test_scoped_feed_pages_past_newer_distant_items(
    feed_type: str, app, client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    issue = await _create_issue(client, auth_headers, 1)
    timestamp = datetime.datetime(2026, 1, 1)
    async with app.state.database.session_factory() as session:
        db_issue = await session.get(Issue, issue["id"])
        assert db_issue is not None and db_issue.reporter_id is not None
        for i in range(243):
            nearby = i < 3
            fields = {
                "title": f"Item {i}",
                "created_at": timestamp if nearby else timestamp + datetime.timedelta(days=1),
                "latitude": 19.1136 if nearby else 19.15,
                "longitude": 72.8697 if nearby else 72.91,
            }
            if feed_type == "notice":
                item = Notice(**fields, description="Notice")
            elif feed_type == "local_talk":
                item = LocalTalkPost(
                    **fields, ward_slug="test-ward", author_id=db_issue.reporter_id, body="Post"
                )
            else:
                item = Win(**fields, issue_id=db_issue.id)
            session.add(item)
        await session.commit()

    params = {"type": feed_type, "latitude": 19.1136, "longitude": 72.8697, "radius_km": 5}
    expected = ["Item 2", "Item 1", "Item 0"]
    for limit in (1, 10):
        titles: list[str] = []
        cursor = None
        for _ in range(4):
            page_params = {**params, "limit": limit}
            if cursor:
                page_params["cursor"] = cursor
            response = await client.get("/api/v1/feed", params=page_params)
            assert response.status_code == 200, response.text
            page = response.json()
            if not page:
                break
            titles.extend(row["title"] for row in page)
            last = page[-1]
            cursor = f"{last['created_at']}|{last['id']}|{last['item_type']}"
        assert not page
        assert titles == expected
