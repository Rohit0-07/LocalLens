from datetime import UTC, datetime
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.features.issues import service as issues_service
from app.features.media.models import Media
from app.features.wards import service as wards_service

# Keep the previous merge order for items sharing both timestamp and ID.
_TYPE_PRIORITY = {"issue": 4, "win": 3, "notice": 2, "local_talk": 1}


def _parse_cursor(cursor: str | None) -> tuple[datetime, int, int] | None:
    """Accept ISO dates, legacy ISO|ID cursors, and ISO|ID|type cursors."""
    if not cursor:
        return None
    value, _, suffix = cursor.partition("|")
    raw_id, _, item_type = suffix.partition("|")
    if value.endswith("Z"):
        value = f"{value[:-1]}+00:00"
    try:
        parsed = datetime.fromisoformat(value)
    except ValueError:
        return None
    if parsed.tzinfo is not None:
        parsed = parsed.astimezone(UTC).replace(tzinfo=None)
    try:
        last_id = int(raw_id)
    except ValueError:
        last_id = -1
    return parsed, last_id, _TYPE_PRIORITY.get(item_type, 0)


#: Half the Earth's circumference plus a margin: a radius that no point on
#: Earth exceeds, so geo-scoping with it matches every issue/win/notice/post.
_GLOBAL_RADIUS_KM = 20100.0


async def get_multi_type_feed(
    session: AsyncSession,
    *,
    latitude: float | None = None,
    longitude: float | None = None,
    radius_km: float = 5.0,
    feed_type: str = "all",
    cursor: str | None = None,
    limit: int = 20,
    anon_hmac_secret: str = "secret",
    user_id: int | None = None,
) -> list[dict[str, Any]]:
    # No coordinates means "all wards": scope the query to the whole planet
    # instead of filtering by distance.
    if latitude is None or longitude is None:
        latitude, longitude = 0.0, 0.0
        radius_km = _GLOBAL_RADIUS_KM

    parsed_cursor = _parse_cursor(cursor)
    cursor_dt, cursor_id, cursor_priority = parsed_cursor or (None, None, 0)
    items: list[dict[str, Any]] = []

    # 1. Fetch Issues if type in ("all", "issue")
    if feed_type in ("all", "issue"):
        issues = await issues_service.list_issues_near(
            session,
            latitude=latitude,
            longitude=longitude,
            radius_km=radius_km,
            status_filter=None,
            limit=max(limit * 5, 40),
            offset=0,
            created_before=cursor_dt,
            created_before_id=cursor_id,
            include_created_before_id=_TYPE_PRIORITY["issue"] < cursor_priority,
        )
        user_upvoted_ids = set()
        if user_id is not None and issues:
            user_upvoted_ids = await issues_service.get_user_upvoted_issue_ids(
                session, user_id, [i.id for i in issues]
            )
        for issue in issues:
            issue_out: Any = issues_service.to_issue_out(
                issue,
                anon_hmac_secret,
                user_id=user_id,
                user_upvoted_ids=user_upvoted_ids,
            )
            item_dict = issue_out.model_dump(mode="json")
            item_dict["item_type"] = "issue"
            items.append(item_dict)

    # 2. Fetch Wins if type in ("all", "win")
    if feed_type in ("all", "win"):
        wins = await issues_service.list_wins_near(
            session,
            latitude=latitude,
            longitude=longitude,
            radius_km=radius_km,
            limit=limit,
            offset=0,
            created_before=cursor_dt,
            created_before_id=cursor_id,
            include_created_before_id=_TYPE_PRIORITY["win"] < cursor_priority,
        )
        for win in wins:
            win_out: Any = issues_service.to_win_out(win)
            item_dict = win_out.model_dump(mode="json")
            item_dict["item_type"] = "win"
            items.append(item_dict)

    # 3. Fetch Notices if type in ("all", "notice")
    if feed_type in ("all", "notice"):
        notices = await wards_service.list_notices_near(
            session,
            latitude=latitude,
            longitude=longitude,
            radius_km=radius_km,
            limit=limit,
            offset=0,
            created_before=cursor_dt,
            created_before_id=cursor_id,
            include_created_before_id=_TYPE_PRIORITY["notice"] < cursor_priority,
        )
        for notice in notices:
            notice_out: Any = wards_service.to_notice_out(notice)
            item_dict = notice_out.model_dump(mode="json")
            item_dict["item_type"] = "notice"
            items.append(item_dict)

    # 4. Fetch Local Talk posts if type in ("all", "local_talk")
    if feed_type in ("all", "local_talk"):
        talk_posts = await wards_service.list_all_talk_posts_near(
            session,
            latitude=latitude,
            longitude=longitude,
            radius_km=radius_km,
            limit=limit,
            offset=0,
            created_before=cursor_dt,
            created_before_id=cursor_id,
            include_created_before_id=_TYPE_PRIORITY["local_talk"] < cursor_priority,
        )
        for post in talk_posts:
            post_out: Any = wards_service.to_local_talk_post_out(post)
            item_dict = post_out.model_dump(mode="json")
            item_dict["item_type"] = "local_talk"
            items.append(item_dict)

    # Sort items by created_at descending
    _SORT_MIN = datetime.min

    def get_sort_key(item: dict[str, Any]) -> datetime:
        val = item.get("created_at")
        if not isinstance(val, str):
            return _SORT_MIN
        try:
            parsed = datetime.fromisoformat(val.replace("Z", "+00:00"))
        except ValueError:
            return _SORT_MIN
        if parsed.tzinfo is not None:
            parsed = parsed.astimezone(UTC).replace(tzinfo=None)
        return parsed

    def _get_sort_tuple(item: dict[str, Any]) -> tuple[datetime, int, int]:
        return (get_sort_key(item), int(item["id"]), _TYPE_PRIORITY[item["item_type"]])

    items.sort(key=_get_sort_tuple, reverse=True)

    # Match the per-type boundaries after merging the rows.
    if parsed_cursor is not None:
        items = [item for item in items if _get_sort_tuple(item) < parsed_cursor]

    page = items[:limit]
    posts = [
        (row, row["id"] if row["item_type"] == "issue" else row["issue_id"])
        for row in page
        if row["item_type"] in ("issue", "win")
    ]
    summaries = await issues_service.flag_summaries(
        session, {issue_id for _, issue_id in posts}, user_id, anon_hmac_secret
    )
    for row, issue_id in posts:
        row["flag_summary"] = summaries[issue_id].model_dump()

    if feed_type == "issue":
        # Reels uses only the first photo. Seeded uploads can lack an issue link.
        photos = {row["id"]: row["media_urls"][0] for row in page if row.get("media_urls")}
        if photos:
            covers = await session.execute(
                select(Media.issue_id, Media.url, Media.thumbnail_url).where(
                    Media.deleted_at.is_(None),
                    Media.issue_id.in_(photos.keys()) | Media.issue_id.is_(None),
                    Media.url.in_(photos.values()),
                    Media.thumbnail_url != Media.url,
                )
            )
            by_photo = {(issue_id, url): thumb for issue_id, url, thumb in covers}
            for row in page:
                url = photos.get(row["id"])
                cover = by_photo.get((row["id"], url)) or by_photo.get((None, url))
                if cover:
                    row["thumbnail_url"] = cover
    return page
