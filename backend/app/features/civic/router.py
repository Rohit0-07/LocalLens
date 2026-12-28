from typing import Annotated

from app.api.deps import OptionalUser, SessionDep
from app.features.civic import service
from app.features.civic.schemas import CivicOfficeOut, CivicTagOut, CivicWardKind, CivicWardOut
from app.features.issues.visibility import require_visible_issue
from app.features.search.router import _rate_limit_search
from fastapi import APIRouter, Depends, Query

router = APIRouter(tags=["civic directory"])


@router.get("/search/officials", response_model=list[CivicOfficeOut])
async def list_officials(
    session: SessionDep,
    _rate_limited: Annotated[None, Depends(_rate_limit_search)],
    q: Annotated[str, Query(max_length=100)] = "",
    ward: Annotated[str | None, Query(max_length=32)] = None,
    category: Annotated[str | None, Query(max_length=32)] = None,
    limit: Annotated[int, Query(ge=1, le=50)] = 20,
    offset: Annotated[int, Query(ge=0, le=300)] = 0,
) -> list[CivicOfficeOut]:
    return await service.search_offices(
        session,
        query=q.strip(),
        ward=ward,
        category=category,
        limit=limit,
        offset=offset,
    )


@router.get("/search/officials/wards", response_model=list[CivicWardOut])
async def list_civic_wards(
    session: SessionDep,
    _rate_limited: Annotated[None, Depends(_rate_limit_search)],
    kind: CivicWardKind = "electoral",
) -> list[CivicWardOut]:
    return await service.list_wards(session, kind)


@router.get("/issues/{issue_id}/officials", response_model=list[CivicTagOut])
async def list_issue_officials(
    issue_id: int,
    session: SessionDep,
    user: OptionalUser = None,
) -> list[CivicTagOut]:
    await require_visible_issue(session, issue_id, user)
    return await service.issue_tags(session, issue_id)
