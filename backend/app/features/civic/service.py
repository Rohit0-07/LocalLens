from app.features.civic.geometry import contains_point
from app.features.civic.models import CivicOffice, CivicWard, IssueCivicTag
from app.features.civic.schemas import (
    CivicBoundaryLayerOut,
    CivicBoundaryOut,
    CivicOfficeOut,
    CivicTagOut,
    CivicWardOut,
)
from sqlalchemy import case, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

_CATEGORY_ALIASES = {
    "pothole": "road",
    "roads": "road",
    "water": "water_supply",
    "waterlogging": "storm_drain",
    "sewage": "sewer",
    "waste": "garbage",
    "lighting": "street_light",
}
_REGIONS = {
    **dict.fromkeys("ABCDEFG", "City"),
    **dict.fromkeys("HKPR", "Western Suburbs"),
    **dict.fromkeys("LMNST", "Eastern Suburbs"),
}


def issue_type(value: str) -> str:
    normalized = "_".join(value.casefold().replace("-", " ").split())
    return _CATEGORY_ALIASES.get(normalized, normalized)


def _region(admin_code: str) -> str | None:
    return _REGIONS.get(admin_code.split("/")[0])


def _office_out(office: CivicOffice) -> CivicOfficeOut:
    return CivicOfficeOut.model_validate(office, from_attributes=True)


async def has_directory(session: AsyncSession) -> bool:
    return await session.scalar(select(CivicWard.id).limit(1)) is not None


async def list_boundaries(session: AsyncSession, kind: str) -> CivicBoundaryLayerOut:
    rows = (
        await session.execute(
            select(CivicWard.code, CivicWard.geometry).where(
                CivicWard.kind == kind,
            )
        )
    ).all()
    return CivicBoundaryLayerOut(
        directory_available=bool(rows),
        boundaries=[
            CivicBoundaryOut(code=code, geometry=geometry)
            for code, geometry in rows
            if geometry is not None
        ],
    )


async def list_wards(session: AsyncSession, kind: str) -> list[CivicWardOut]:
    wards = await session.scalars(select(CivicWard).where(CivicWard.kind == kind))
    rows = sorted(wards, key=lambda ward: int(ward.code) if kind == "electoral" else ward.code)
    return [
        CivicWardOut(
            id=ward.id,
            kind=ward.kind,
            code=ward.code,
            name=ward.name,
            parent_id=ward.parent_id,
            mapped=ward.geometry_version is not None,
            geometry_version=ward.geometry_version,
        )
        for ward in rows
    ]


async def search_offices(
    session: AsyncSession,
    *,
    query: str,
    ward: str | None,
    category: str | None,
    limit: int,
    offset: int,
) -> list[CivicOfficeOut]:
    statement = select(CivicOffice).outerjoin(CivicWard, CivicOffice.ward_id == CivicWard.id)
    ward_matches = None
    if ward:
        key = ward.strip().casefold()
        ward_id = key if key.isdecimal() else key.upper()
        if ":" in key:
            kind, code = key.split(":", 1)
            ward_id = f"{kind}:{code.upper()}"
        selected = await session.scalar(
            select(CivicWard)
            .where(or_(CivicWard.id == ward_id, CivicWard.code == ward_id))
            .limit(1)
        )
        if selected is None:
            return []
        admin_id = selected.parent_id if selected.kind == "electoral" else selected.id
        region = _region(admin_id.removeprefix("admin:")) if admin_id else None
        ward_matches = or_(
            CivicOffice.ward_id.in_([value for value in (selected.id, admin_id) if value]),
            CivicWard.parent_id == selected.id,
        )
        statement = statement.where(
            or_(
                ward_matches,
                (CivicOffice.role == "department")
                & CivicOffice.scope.in_(["Mumbai", region] if region else ["Mumbai"]),
            )
        )
    if category:
        matches_category = CivicOffice.issue_type == issue_type(category)
        statement = statement.where(
            or_(matches_category, ward_matches) if ward_matches is not None else matches_category
        )
    if query:
        full_issue_type = issue_type(query)
        for term in query.split():
            statement = statement.where(
                or_(
                    CivicOffice.name.icontains(term, autoescape=True),
                    CivicOffice.title.icontains(term, autoescape=True),
                    CivicOffice.department.icontains(term, autoescape=True),
                    CivicWard.name.icontains(term, autoescape=True),
                    CivicWard.code.icontains(term, autoescape=True),
                    CivicOffice.issue_type == full_issue_type,
                    CivicOffice.issue_type == issue_type(term),
                )
            )
    role_order = case({"administrative": 0, "electoral": 1}, value=CivicOffice.role, else_=2)
    offices = await session.scalars(
        statement.order_by(role_order, CivicOffice.id).offset(offset).limit(limit)
    )
    return [_office_out(office) for office in offices]


async def resolve_wards(session: AsyncSession, lat: float, lng: float) -> dict[str, CivicWard]:
    candidates = await session.scalars(
        select(CivicWard).where(
            CivicWard.min_lat <= lat,
            CivicWard.max_lat >= lat,
            CivicWard.min_lng <= lng,
            CivicWard.max_lng >= lng,
        )
    )
    matches: dict[str, CivicWard] = {}
    uncertain: set[str] = set()
    for candidate in candidates:
        if candidate.geometry is None or candidate.geometry_version is None:
            continue
        match = contains_point(candidate.geometry, lng, lat)
        if match is None or (match and candidate.kind in matches):
            uncertain.add(candidate.kind)
        elif match:
            matches[candidate.kind] = candidate
    return {kind: ward for kind, ward in matches.items() if kind not in uncertain}


async def _department_office(session: AsyncSession, code: str, category: str) -> CivicOffice | None:
    matching = list(
        await session.scalars(
            select(CivicOffice).where(
                CivicOffice.role == "department",
                CivicOffice.issue_type == issue_type(category),
            )
        )
    )
    regional = [office for office in matching if office.scope == _region(code)]
    if regional:
        return regional[0] if len(regional) == 1 else None
    citywide = [office for office in matching if office.scope == "Mumbai"]
    if issue_type(category) == "garbage":
        citywide = [office for office in citywide if "(Operations)" in office.title]
    return citywide[0] if len(citywide) == 1 else None


async def assign_tags(
    session: AsyncSession,
    wards: dict[str, CivicWard],
    category: str,
) -> list[CivicTagOut]:
    tags = []
    for kind, role in (
        ("admin", "administrative"),
        ("electoral", "electoral"),
        ("admin", "department"),
    ):
        ward = wards.get(kind)
        if ward is None or ward.geometry_version is None:
            continue
        office = (
            await _department_office(session, ward.code, category)
            if role == "department"
            else await session.get(CivicOffice, ward.id)
        )
        if office is not None:
            tags.append(
                CivicTagOut(
                    **_office_out(office).model_dump(),
                    assigned_ward_id=ward.id,
                    geometry_version=ward.geometry_version,
                )
            )
    return tags


async def issue_tags(session: AsyncSession, issue_id: int) -> list[CivicTagOut]:
    rows = await session.scalars(select(IssueCivicTag).where(IssueCivicTag.issue_id == issue_id))
    order = {"administrative": 0, "electoral": 1, "department": 2}
    return [
        CivicTagOut.model_validate(row.snapshot)
        for row in sorted(rows, key=lambda r: order[r.role])
    ]
