import httpx
from app.features.issues.models import Issue
from app.features.wards.models import Ward
from fastapi import FastAPI
from sqlalchemy import event


async def test_ward_totals_use_exact_aliases_in_one_aggregate_query(
    app: FastAPI, client: httpx.AsyncClient
) -> None:
    async with app.state.database.session_factory() as session:
        for code in (4, 5, 45, *range(100, 117)):
            session.add(
                Ward(
                    name=f"Ward {code}",
                    slug=f"ward-{code}",
                    code=str(code),
                    center_latitude=19.1,
                    center_longitude=72.8,
                )
            )
        for stored_ward, status, hidden, shielded in (
            ("Ward 45", "open", False, False),
            ("45", "resolved", False, False),
            ("ward-45", "forwarded", False, False),
            ("Ward 45", "open", True, False),
            ("Ward 45", "pending_quorum", False, True),
        ):
            session.add(
                Issue(
                    title=f"Example report in {stored_ward}",
                    ward=stored_ward,
                    latitude=19.1,
                    longitude=72.8,
                    status=status,
                    is_hidden=hidden,
                    is_shielded=shielded,
                )
            )
        await session.commit()

    statements = []
    engine = app.state.database.engine.sync_engine

    def count_selects(conn, cursor, statement, parameters, context, executemany):
        if statement.lstrip().upper().startswith("SELECT"):
            statements.append(statement)

    event.listen(engine, "before_cursor_execute", count_selects)
    try:
        response = await client.get("/api/v1/wards")
    finally:
        event.remove(engine, "before_cursor_execute", count_selects)
    assert response.status_code == 200
    items = {ward["code"]: ward for ward in response.json()["items"]}
    assert len(items) == 20
    assert all(item["total_issues"] == 0 for code, item in items.items() if code != "45")
    assert len(statements) == 3
    expected = {
        "total_issues": 3,
        "active_issues": 1,
        "resolved_issues": 1,
        "escalated_issues": 1,
        "resolution_rate_pct": 33.33,
    }
    assert {key: items["45"][key] for key in expected} == expected

    detail = await client.get("/api/v1/wards/ward-45")
    assert detail.status_code == 200
    data = detail.json()
    assert {key: data[key] for key in expected} == expected
    assert len(data["recent_issues"]) == 3
