from sqlalchemy import ColumnElement, and_, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.exceptions import AppError
from app.features.auth.models import User
from app.features.issues.models import Issue
from app.features.representatives.models import RepresentativeProfile


def _published() -> ColumnElement[bool]:
    return or_(Issue.is_shielded.is_(False), Issue.status == "resolved")


def public_issue_filter() -> ColumnElement[bool]:
    return and_(Issue.is_hidden.is_(False), _published())


def can_moderate(user: User) -> bool:
    return user.is_admin or user.role in ("admin", "moderator")


def visible_issue_filter(
    viewer: User | None, *, reopening_shielded: bool = False
) -> ColumnElement[bool]:
    visible = Issue.is_hidden.is_(False)
    public = Issue.is_shielded.is_(False) if reopening_shielded else _published()
    if (
        viewer is None
        or getattr(viewer, "is_guest", False)
        or viewer.is_banned
        or not isinstance(viewer.id, int)
    ):
        return and_(visible, public)

    if can_moderate(viewer):
        return visible

    assigned_to_viewer = (
        select(RepresentativeProfile.id)
        .where(
            RepresentativeProfile.user_id == viewer.id,
            RepresentativeProfile.id == Issue.assigned_representative_id,
            RepresentativeProfile.ward == Issue.ward,
            RepresentativeProfile.is_unclaimed.is_(False),
        )
        .exists()
    )
    return and_(visible, or_(public, Issue.reporter_id == viewer.id, assigned_to_viewer))


async def load_visible_issue(
    session: AsyncSession,
    issue_id: int,
    viewer: User | None,
    *,
    for_update: bool = False,
    reopening_shielded: bool = False,
) -> Issue | None:
    stmt = select(Issue).where(
        Issue.id == issue_id, visible_issue_filter(viewer, reopening_shielded=reopening_shielded)
    )
    if for_update:
        stmt = stmt.with_for_update()
    return (await session.execute(stmt)).scalar_one_or_none()


async def require_visible_issue(
    session: AsyncSession,
    issue_id: int,
    viewer: User | None,
    *,
    for_update: bool = False,
) -> Issue:
    issue = await load_visible_issue(session, issue_id, viewer, for_update=for_update)
    if issue is None:
        raise AppError("Issue not found", status_code=404, code="not_found")
    return issue
