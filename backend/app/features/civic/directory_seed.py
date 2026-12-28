import json
from pathlib import Path
from typing import Any

from app.features.civic.models import CivicOffice, CivicWard
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession


def load_directory_v1() -> dict[str, list[dict[str, Any]]]:
    path = Path(__file__).with_name("data") / "directory_v1.json"
    with path.open(encoding="utf-8") as file:
        return json.load(file)  # type: ignore[no-any-return]


async def seed_civic_directory(session: AsyncSession) -> None:
    directory = load_directory_v1()
    existing_wards = set(await session.scalars(select(CivicWard.id)))
    existing_offices = set(await session.scalars(select(CivicOffice.id)))
    for kind in ("admin", "electoral"):
        session.add_all(
            CivicWard(**row)
            for row in directory["wards"]
            if row["kind"] == kind and row["id"] not in existing_wards
        )
        await session.flush()
    session.add_all(
        CivicOffice(**row) for row in directory["offices"] if row["id"] not in existing_offices
    )
    await session.commit()
