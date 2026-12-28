from datetime import date

import httpx
import pytest
import pytest_asyncio
from app.features.civic.directory_seed import seed_civic_directory
from app.features.civic.geometry import contains_point
from app.features.civic.import_geometry import import_layer
from app.features.civic.models import CivicWard
from fastapi import FastAPI

_RING = [[72.8, 19.05], [72.9, 19.05], [72.9, 19.15], [72.8, 19.15], [72.8, 19.05]]


@pytest_asyncio.fixture
async def directory(app: FastAPI) -> FastAPI:
    async with app.state.database.session_factory() as session:
        await seed_civic_directory(session)
        await seed_civic_directory(session)
    return app


async def _add_test_boundary(app: FastAPI, ward_id: str) -> None:
    async with app.state.database.session_factory() as session:
        ward = await session.get(CivicWard, ward_id)
        assert ward is not None
        ward.geometry = {"type": "Polygon", "coordinates": [_RING]}
        ward.geometry_version = "2025-10-03"
        ward.min_lat, ward.max_lat, ward.min_lng, ward.max_lng = 19.05, 19.15, 72.8, 72.9
        await session.commit()


async def test_directory_lists_both_ward_types_and_filters_officials(
    directory: FastAPI,
    client: httpx.AsyncClient,
) -> None:
    for kind, count in (("admin", 26), ("electoral", 227)):
        wards = (await client.get("/api/v1/search/officials/wards", params={"kind": kind})).json()
        assert len(wards) == count and all(not row["mapped"] for row in wards)

    officials = (await client.get("/api/v1/search/officials", params={"q": "pothole"})).json()
    assert len(officials) == 4 and {office["issue_type"] for office in officials} == {"road"}

    exact = (await client.get("/api/v1/search/officials", params={"ward": "electoral:1"})).json()
    assert {office["ward_id"] for office in exact if office["role"] == "electoral"} == {
        "electoral:1"
    }
    assert all("mobile" not in office and "email" not in office for office in exact)
    name = next(office["name"] for office in exact if office["role"] == "electoral")
    response = await client.get("/api/v1/search/officials", params={"q": name, "limit": 1})
    assert response.json()[0]["name"] == name


async def test_tags_use_both_layers_and_preserve_visibility(
    directory: FastAPI,
    client: httpx.AsyncClient,
    auth_headers: dict[str, str],
) -> None:
    await _add_test_boundary(directory, "admin:K/E")
    await _add_test_boundary(directory, "electoral:45")
    created = await client.post(
        "/api/v1/issues",
        headers=auth_headers,
        json={
            "title": "Water main leaking beside the crossing",
            "category": "water",
            "latitude": 19.1,
            "longitude": 72.85,
        },
    )
    assert created.status_code == 201, created.text
    assert created.json()["ward"] == "Electoral Ward 45"
    issue_id = created.json()["id"]
    tags = (await client.get(f"/api/v1/issues/{issue_id}/officials")).json()
    assert [tag["role"] for tag in tags] == ["administrative", "electoral", "department"]
    assert tags[0]["assigned_ward_id"] == "admin:K/E"
    assert tags[1]["assigned_ward_id"] == "electoral:45"
    assert tags[2]["issue_type"] == "water_supply"
    assert tags[2]["scope"] == "Western Suburbs"

    restricted = await client.post(
        "/api/v1/issues",
        headers=auth_headers,
        json={
            "title": "Shielded water leak near the pavement",
            "category": "water",
            "latitude": 19.1,
            "longitude": 72.85,
            "is_shielded": True,
        },
    )
    assert restricted.status_code == 201, restricted.text
    path = f"/api/v1/issues/{restricted.json()['id']}/officials"
    assert (await client.get(path)).status_code == 404
    assert len((await client.get(path, headers=auth_headers)).json()) == 3


async def test_unmapped_and_overlapping_wards_do_not_guess_an_office(
    directory: FastAPI,
    client: httpx.AsyncClient,
    auth_headers: dict[str, str],
) -> None:
    for ward_id in ("admin:K/E", "admin:K/N"):
        await _add_test_boundary(directory, ward_id)
    created = await client.post(
        "/api/v1/issues",
        headers=auth_headers,
        json={
            "title": "Road surface eroding near the crossing",
            "category": "road",
            "latitude": 19.1,
            "longitude": 72.85,
        },
    )
    assert created.status_code == 201, created.text
    assert created.json()["ward"] == "Unmapped ward"
    assert (await client.get(f"/api/v1/issues/{created.json()['id']}/officials")).json() == []


async def test_import_rejects_an_incomplete_layer(directory: FastAPI) -> None:
    layer = {
        "type": "FeatureCollection",
        "features": [
            {
                "properties": {"code": "K/E"},
                "geometry": {"type": "Polygon", "coordinates": [_RING]},
            }
        ],
    }
    async with directory.state.database.session_factory() as session:
        with pytest.raises(ValueError, match="Incomplete layer"):
            await import_layer(
                session,
                layer,
                kind="admin",
                code_property="code",
                version=date(2026, 1, 1),
                source_url="https://example.invalid/wards",
                license_name="Synthetic test fixture",
            )
        ward = await session.get(CivicWard, "admin:K/E")
        assert ward is not None and ward.geometry is None


def test_geometry_hole_and_edge_are_not_matches() -> None:
    hole = [[72.83, 19.07], [72.86, 19.07], [72.86, 19.12], [72.83, 19.12], [72.83, 19.07]]
    shape = {"type": "MultiPolygon", "coordinates": [[_RING, hole]]}
    assert contains_point(shape, 72.81, 19.1) is True
    assert contains_point(shape, 72.85, 19.1) is False
    assert contains_point(shape, 72.8, 19.1) is None
