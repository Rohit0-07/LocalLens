"""F-08 Search — backend contract tests (code-blind, contract-driven)."""

import httpx
from app.features.auth.models import User
from sqlalchemy import select, update

DEFAULT_LAT = 19.1136
DEFAULT_LNG = 72.8697


async def _create_issue(
    client: httpx.AsyncClient,
    headers: dict[str, str],
    *,
    title: str,
    description: str = "",
    category: str = "other",
    latitude: float = DEFAULT_LAT,
    longitude: float = DEFAULT_LNG,
    is_shielded: bool = False,
) -> dict:
    payload = {
        "title": title,
        "description": description,
        "category": category,
        "latitude": latitude,
        "longitude": longitude,
        "is_anonymous": False,
        "fuzz_location": False,
        "is_fuzzed": False,
        "is_shielded": is_shielded,
    }
    response = await client.post("/api/v1/issues", json=payload, headers=headers)
    assert response.status_code == 201, response.text
    return response.json()


async def _search(
    client: httpx.AsyncClient,
    q: str,
    headers: dict[str, str] | None = None,
    **params,
) -> httpx.Response:
    return await client.get("/api/v1/search", params={"q": q, **params}, headers=headers)


def _titles(response: httpx.Response) -> list[str]:
    return [issue["title"] for issue in response.json()]


async def test_title_keyword_match(client, create_user_headers):
    headers = await create_user_headers("+919000000001")
    await _create_issue(client, headers, title="Pothole on Main St")
    await _create_issue(client, headers, title="Graffiti near the park")
    for q in ("pothole", "poth", "POTHOLE", "Pothole on Main St"):
        response = await _search(client, q=q, headers=headers)
        assert response.status_code == 200
        titles = _titles(response)
        assert "Pothole on Main St" in titles
        assert "Graffiti near the park" not in titles


async def test_category_match_and_category_filter(client, create_user_headers):
    headers = await create_user_headers("+919000000002")
    await _create_issue(client, headers, title="Pothole on Main St", category="Roads")
    response = await _search(client, q="roads", headers=headers)
    assert response.status_code == 200
    assert "Pothole on Main St" in _titles(response)
    response = await _search(client, q="pothole", category="Roads", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == ["Pothole on Main St"]
    response = await _search(client, q="pothole", category="Parks", headers=headers)
    assert response.status_code == 200
    assert response.json() == []


async def test_ward_match(client, create_user_headers):
    headers = await create_user_headers("+919000000003")
    await _create_issue(client, headers, title="Pothole on Main St")
    response = await _search(client, q="Ward 45", headers=headers)
    assert response.status_code == 200
    assert "Pothole on Main St" in _titles(response)
    assert response.json()[0]["ward"] == "Ward 45, Urban Central"


async def test_ward_filter(client, create_user_headers, app):
    async with app.state.database.session_factory() as session:
        from app.features.wards.models import Ward

        session.add(
            Ward(
                name="Ward 45, Urban Central",
                slug="ward-45-urban-central",
                code="W-45",
                center_latitude=19.1136,
                center_longitude=72.8697,
            )
        )
        await session.commit()

    headers = await create_user_headers("+919000000010")
    await _create_issue(client, headers, title="Sewage overflow near temple")
    await _create_issue(client, headers, title="Streetlight flicker on boulevard")

    for ward_param in (
        "Ward 45, Urban Central",
        "ward-45-urban-central",
        "W-45",
        "ward 45",
    ):
        response = await _search(client, q="other", ward=ward_param, headers=headers)
        assert response.status_code == 200, response.text
        titles = _titles(response)
        assert "Sewage overflow near temple" in titles
        assert "Streetlight flicker on boulevard" in titles

    response = await _search(client, q="other", ward="ward-99-nonexistent", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == []

    response = await _search(
        client, q="sewage", ward="ward-45-urban-central", headers=headers
    )
    assert response.status_code == 200
    assert _titles(response) == ["Sewage overflow near temple"]


async def test_unicode_description_match(client, create_user_headers):
    headers = await create_user_headers("+919000000004")
    await _create_issue(
        client, headers, title="Streetlight", description="café lights on the promenade"
    )
    response = await _search(client, q="café", headers=headers)
    assert response.status_code == 200
    assert "Streetlight" in _titles(response)


async def test_proximity_radius_and_global_set(client, create_user_headers):
    near = "anchor at mumbai hub"
    far = "anchor at delhi corner"
    mid = "anchor one km away"
    headers = await create_user_headers("+919000000005")
    await _create_issue(client, headers, title=near)
    await _create_issue(client, headers, title=far, latitude=28.6139, longitude=77.2090)
    await _create_issue(client, headers, title=mid, latitude=19.1226, longitude=72.8697)

    response = await _search(
        client,
        q="anchor",
        latitude=19.1136,
        longitude=72.8697,
        radius_km=5.0,
        headers=headers,
    )
    assert response.status_code == 200
    titles = _titles(response)
    assert near in titles
    assert mid in titles
    assert far not in titles

    response = await _search(client, q="anchor", headers=headers)
    assert response.status_code == 200
    assert {near, mid, far} <= set(_titles(response))

    response = await _search(
        client, q="anchor", latitude=19.1136, longitude=72.8697, headers=headers
    )
    assert response.status_code == 200
    assert mid in _titles(response)

    response = await _search(
        client,
        q="anchor",
        latitude=19.1136,
        longitude=72.8697,
        radius_km=0.5,
        headers=headers,
    )
    assert response.status_code == 200
    titles = _titles(response)
    assert near in titles
    assert mid not in titles


async def test_status_filter(client, create_user_headers):
    headers = await create_user_headers("+919000000006")
    await _create_issue(client, headers, title="Pothole on Main St")
    response = await _search(client, q="pothole", status="unacknowledged", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == ["Pothole on Main St"]
    response = await _search(client, q="pothole", status="resolved", headers=headers)
    assert response.status_code == 200
    assert response.json() == []


async def test_pagination_limit_offset(client, create_user_headers):
    headers = await create_user_headers("+919000000007")
    for number in range(1, 6):
        await _create_issue(client, headers, title=f"Streetlight flickering {number}")
    full = (await _search(client, q="streetlight", limit=50, headers=headers)).json()
    assert len(full) == 5
    expected_ids = [issue["id"] for issue in full[2:4]]
    response = await _search(client, q="streetlight", limit=2, offset=2, headers=headers)
    assert response.status_code == 200
    assert [issue["id"] for issue in response.json()] == expected_ids


async def test_shielded_privacy(client, create_user_headers):
    headers = await create_user_headers("+919000000008")
    await _create_issue(client, headers, title="Hidden pothole marker", is_shielded=True)
    await _create_issue(client, headers, title="Hidden pothole marker")
    response = await _search(client, q="hidden", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == ["Hidden pothole marker"]
    assert response.json()[0]["is_shielded"] is False


async def test_sqli_probes_safe(client, create_user_headers):
    headers = await create_user_headers("+919000000009")
    await _create_issue(client, headers, title="Pothole on Main St")
    probes = ["%' OR 1=1 --", "pothole%' --"]
    for q in probes:
        response = await _search(client, q=q, headers=headers)
        assert response.status_code == 200
        assert response.json() == []


async def test_whitespace_only_q_422(client, create_user_headers):
    headers = await create_user_headers("+919000000010")
    for q in ("", "  "):
        response = await _search(client, q=q, headers=headers)
        assert response.status_code == 422
        assert response.json()["detail"]


async def test_single_coordinate_400(client, create_user_headers):
    headers = await create_user_headers("+919000000011")
    for params in ({"latitude": 40.0}, {"longitude": -74.0}):
        response = await _search(client, q="k", headers=headers, **params)
        assert response.status_code == 400
        assert response.json()["code"] == "both_coordinates_required"


async def test_out_of_range_coordinates_422(client, create_user_headers):
    headers = await create_user_headers("+919000000012")
    cases = (
        {"latitude": 91, "longitude": 0},
        {"latitude": -91, "longitude": 0},
        {"latitude": 0, "longitude": 181},
        {"latitude": 0, "longitude": -181},
    )
    for params in cases:
        response = await _search(client, q="k", headers=headers, **params)
        assert response.status_code == 422


async def test_invalid_and_valid_status(client, create_user_headers):
    headers = await create_user_headers("+919000000013")
    for status in ("invalid", "Resolved"):
        response = await _search(client, q="k", status=status, headers=headers)
        assert response.status_code == 422
    valid = (
        "unacknowledged",
        "open",
        "under_review",
        "acknowledged",
        "escalating",
        "forwarded",
        "pending_quorum",
        "resolved",
        "disputed",
    )
    for status in valid:
        response = await _search(client, q="k", status=status, headers=headers)
        assert response.status_code == 200


async def test_rate_limit_isolation(client, create_user_headers):
    headers = await create_user_headers("+919000000014")
    for _ in range(60):
        response = await _search(client, q="pothole", headers=headers)
        assert response.status_code == 200
    response = await _search(client, q="pothole", headers=headers)
    assert response.status_code == 429
    assert response.json()["code"] == "rate_limited"
    await _create_issue(client, headers, title="Post rate limit issue")
    other_headers = await create_user_headers("+919000000015")
    response = await _search(client, q="pothole", headers=other_headers)
    assert response.status_code == 200


async def test_guest_can_search(client, create_user_headers):
    user_headers = await create_user_headers("+919000000016")
    await _create_issue(client, user_headers, title="Pothole on Main St")
    guest_response = await client.post("/api/v1/auth/guest")
    assert guest_response.status_code == 200
    token = guest_response.json()["access_token"]
    guest_headers = {"Authorization": f"Bearer {token}"}
    response = await _search(client, q="pothole", headers=guest_headers)
    assert response.status_code == 200
    assert response.json()


async def test_q_length_bounds(client, create_user_headers):
    headers = await create_user_headers("+919000000017")
    response = await _search(client, q="k" * 100, headers=headers)
    assert response.status_code == 200
    response = await _search(client, q="k" * 101, headers=headers)
    assert response.status_code == 422


async def test_radius_km_bounds(client, create_user_headers):
    headers = await create_user_headers("+919000000018")
    for radius in (0.05, 60.0):
        response = await _search(
            client,
            q="k",
            latitude=19.1136,
            longitude=72.8697,
            radius_km=radius,
            headers=headers,
        )
        assert response.status_code == 422
    for radius in (0.1, 50.0):
        response = await _search(
            client,
            q="k",
            latitude=19.1136,
            longitude=72.8697,
            radius_km=radius,
            headers=headers,
        )
        assert response.status_code == 200


async def test_category_limit_offset_bounds(client, create_user_headers):
    headers = await create_user_headers("+919000000019")
    response = await _search(client, q="k", category="a" * 33, headers=headers)
    assert response.status_code == 422
    response = await _search(client, q="k", category="a" * 32, headers=headers)
    assert response.status_code == 200
    for limit in (0, 51):
        response = await _search(client, q="k", limit=limit, headers=headers)
        assert response.status_code == 422
    for limit in (1, 50):
        response = await _search(client, q="k", limit=limit, headers=headers)
        assert response.status_code == 200
    response = await _search(client, q="k", offset=-1, headers=headers)
    assert response.status_code == 422
    response = await _search(client, q="k", offset=0, headers=headers)
    assert response.status_code == 200


async def test_float_precision_proximity(client, create_user_headers):
    headers = await create_user_headers("+919000000020")
    await _create_issue(
        client, headers, title="Precision anchor", latitude=40.7128, longitude=-74.0060
    )
    await _create_issue(
        client, headers, title="Precision far", latitude=40.7143, longitude=-74.0060
    )
    response = await _search(
        client,
        q="precision",
        latitude=40.7128,
        longitude=-74.006,
        radius_km=0.1,
        headers=headers,
    )
    assert response.status_code == 200
    titles = _titles(response)
    assert "Precision anchor" in titles
    assert "Precision far" not in titles


async def test_search_result_schema(client, create_user_headers):
    required = {
        "id",
        "title",
        "description",
        "category",
        "status",
        "latitude",
        "longitude",
        "geohash",
        "ward",
        "is_anonymous",
        "fuzz_location",
        "is_fuzzed",
        "is_shielded",
        "reporter_label",
        "reporter_name",
        "reporter_photo_url",
        "anonymous_identity",
        "created_at",
        "acknowledged_at",
        "resolved_at",
        "upvotes_count",
        "comments_count",
        "confirmations_count",
        "disputes_count",
        "resolution_proof",
        "resolution_notes",
        "has_upvoted",
        "has_official_response",
        "reporter_id",
        "media_url",
        "video_url",
        "media_urls",
        "assigned_representative",
        "resolved_by",
        "resolution_type",
    }
    headers = await create_user_headers("+919000000021")
    await _create_issue(client, headers, title="Pothole on Main St")
    response = await _search(client, q="pothole", headers=headers)
    assert response.status_code == 200
    issues = response.json()
    assert isinstance(issues, list)
    assert issues
    for field in required:
        assert field in issues[0]
    assert set(issues[0]) == required


async def test_literal_wildcard_security_probes(client, create_user_headers):
    headers = await create_user_headers("+919000000022")
    await _create_issue(client, headers, title="progress is 100% done")
    await _create_issue(client, headers, title="progress is 100XX done")
    await _create_issue(client, headers, title="a_b literal")
    await _create_issue(client, headers, title="aXb wildcard")
    await _create_issue(client, headers, title="back\\slash literal")
    await _create_issue(client, headers, title="backslash plain")

    response = await _search(client, q="100%", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == ["progress is 100% done"]

    response = await _search(client, q="a_b", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == ["a_b literal"]

    response = await _search(client, q="back\\slash", headers=headers)
    assert response.status_code == 200
    assert _titles(response) == ["back\\slash literal"]


async def test_shielded_resolved_passes_through(client, create_user_headers, app):
    headers = await create_user_headers("+919000000023")
    issue = await _create_issue(client, headers, title="shielded resolved marker", is_shielded=True)
    response = await client.post(
        f"/api/v1/issues/{issue['id']}/resolve",
        json={"resolution_proof": "https://proof.example/x", "notes": "done"},
        headers=headers,
    )
    assert response.status_code == 200, response.text
    assert response.json()["status"] == "pending_quorum"

    phones = ("+919000000024", "+919000000025", "+919000000026")
    moderator_headers = [await create_user_headers(phone) for phone in phones]
    async with app.state.database.session_factory() as session:
        await session.execute(update(User).where(User.phone.in_(phones)).values(role="moderator"))
        await session.commit()

    vote_payload = {"vote": "confirm", "latitude": DEFAULT_LAT, "longitude": DEFAULT_LNG}
    for voter_headers in moderator_headers:
        response = await client.post(
            f"/api/v1/issues/{issue['id']}/quorum-vote",
            json=vote_payload,
            headers=voter_headers,
        )
        assert response.status_code == 200, response.text
    assert response.json()["status"] == "resolved"

    response = await _search(client, q="shielded", headers=headers)
    assert response.status_code == 200
    titles = _titles(response)
    assert "shielded resolved marker" in titles
    assert response.json()[0]["is_shielded"] is True


async def test_search_runs_escalation_for_both_statuses(client, create_user_headers):
    headers = await create_user_headers("+919000000027")
    open_issue = await _create_issue(client, headers, title="Escalation open probe")
    await _create_issue(client, headers, title="Escalation acknowledged probe")
    await client.post(f"/api/v1/issues/{open_issue['id']}/acknowledge", headers=headers)

    response = await _search(client, q="escalation", status="unacknowledged", headers=headers)
    assert response.status_code == 200
    assert "Escalation acknowledged probe" in _titles(response)

    response = await _search(client, q="escalation", headers=headers)
    assert response.status_code == 200
    titles = _titles(response)
    assert "Escalation acknowledged probe" in titles
    assert "Escalation open probe" in titles


async def test_two_guest_tokens_pool_on_anon_key(client, create_user_headers):
    user_headers = await create_user_headers("+919000000028")
    await _create_issue(client, user_headers, title="Pothole on Main St")

    guest_1 = (await client.post("/api/v1/auth/guest")).json()["access_token"]
    guest_2 = (await client.post("/api/v1/auth/guest")).json()["access_token"]
    headers_1 = {"Authorization": f"Bearer {guest_1}"}
    headers_2 = {"Authorization": f"Bearer {guest_2}"}

    for _ in range(60):
        response = await _search(client, q="pothole", headers=headers_1)
        assert response.status_code == 200

    response = await _search(client, q="pothole", headers=headers_2)
    assert response.status_code == 429
    assert response.json()["code"] == "rate_limited"


async def test_missing_q_422(client):
    response = await client.get("/api/v1/search")
    assert response.status_code == 422


async def test_ward_length_bounds(client, create_user_headers):
    # F-E: ward param is bounded at 64 chars — 65 chars must be rejected with
    # the typed `invalid_ward` code, 64 chars must be accepted.
    headers = await create_user_headers("+919000000029")
    response = await _search(client, q="k", ward="w" * 65, headers=headers)
    assert response.status_code == 422
    assert response.json()["code"] == "invalid_ward"
    response = await _search(client, q="k", ward="w" * 64, headers=headers)
    assert response.status_code == 200


async def _hide_issue(app, issue_id: int) -> None:
    async with app.state.database.session_factory() as session:
        from app.features.issues.models import Issue

        await session.execute(update(Issue).where(Issue.id == issue_id).values(is_hidden=True))
        await session.commit()


async def _make_admin(app, phone: str) -> None:
    async with app.state.database.session_factory() as session:
        from app.features.auth.models import User

        row = await session.scalar(select(User).where(User.phone == phone))
        assert row is not None
        row.is_admin = True
        await session.commit()


async def test_full_pages_with_hidden_interleaved(client, create_user_headers, app):
    # Hidden rows must be filtered in SQL so limit/offset pages stay full.
    headers = await create_user_headers("+919000000030")
    created = [
        await _create_issue(client, headers, title=f"pagemaker item {number}")
        for number in range(1, 9)
    ]
    for issue in created[::2]:
        await _hide_issue(app, issue["id"])

    page_1 = await _search(client, q="pagemaker", limit=2, offset=0, headers=headers)
    page_2 = await _search(client, q="pagemaker", limit=2, offset=2, headers=headers)
    assert page_1.status_code == page_2.status_code == 200
    hidden_ids = {issue["id"] for issue in created[::2]}
    ids_page_1 = [issue["id"] for issue in page_1.json()]
    ids_page_2 = [issue["id"] for issue in page_2.json()]
    # Newest-first ordering over the visible rows only; pages are full and
    # never contain a hidden row.
    visible_newest_first = [issue["id"] for issue in reversed(created[1::2])]
    assert len(ids_page_1) == len(ids_page_2) == 2
    assert not (set(ids_page_1) & hidden_ids)
    assert not (set(ids_page_2) & hidden_ids)
    assert ids_page_1 + ids_page_2 == visible_newest_first[:4]


async def test_full_pages_with_shielded_unresolved_interleaved(
    client, create_user_headers
):
    headers = await create_user_headers("+919000000031")
    for number in range(1, 7):
        await _create_issue(
            client,
            headers,
            title=f"shieldpage item {number}",
            is_shielded=number % 2 == 0,
        )
    page = await _search(client, q="shieldpage", limit=3, offset=0, headers=headers)
    assert page.status_code == 200
    titles = _titles(page)
    assert len(titles) == 3
    assert all("item 1" in t or "item 3" in t or "item 5" in t for t in titles)


async def test_radius_filter_applies_before_pagination(client, create_user_headers):
    # Points inside the bbox but outside the radius circle must not consume
    # pagination slots.
    headers = await create_user_headers("+919000000032")
    center = (19.1136, 72.8697)
    corner = (center[0] + 4.0 / 111.0, center[1] + 4.0 / (111.0 * 0.934))
    titles_in_circle = []
    for number in range(1, 5):
        title = f"circleprobe near {number}"
        await _create_issue(client, headers, title=title, latitude=center[0], longitude=center[1])
        titles_in_circle.append(title)
    for number in range(1, 4):
        await _create_issue(
            client,
            headers,
            title=f"circleprobe corner {number}",
            latitude=corner[0],
            longitude=corner[1],
        )

    first_page = await _search(
        client,
        q="circleprobe",
        latitude=center[0],
        longitude=center[1],
        radius_km=1.0,
        limit=3,
        offset=0,
        headers=headers,
    )
    second_page = await _search(
        client,
        q="circleprobe",
        latitude=center[0],
        longitude=center[1],
        radius_km=1.0,
        limit=3,
        offset=3,
        headers=headers,
    )
    assert first_page.status_code == second_page.status_code == 200
    combined = _titles(first_page) + _titles(second_page)
    assert sorted(combined) == sorted(titles_in_circle)


async def test_search_blob_matches_after_admin_reassign(
    client, create_user_headers, app
):
    headers = await create_user_headers("+919000000033")
    admin_headers = await create_user_headers("+919000000034")
    await _make_admin(app, "+919000000034")
    issue = await _create_issue(client, headers, title="reassign probe")

    response = await client.post(
        "/api/v1/admin/issues/{}/reassign".format(issue["id"]),
        json={"category": "drainage", "reason": "wrong bucket"},
        headers=admin_headers,
    )
    assert response.status_code == 200, response.text

    response = await _search(client, q="drainage", headers=headers)
    assert response.status_code == 200
    assert "reassign probe" in _titles(response)
