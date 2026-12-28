from typing import Any

from app.core.database import Base
from sqlalchemy import JSON, Float, ForeignKey, Index, String
from sqlalchemy.orm import Mapped, mapped_column


class CivicWard(Base):
    __tablename__ = "civic_wards"
    __table_args__ = (Index("ix_civic_wards_kind_code", "kind", "code", unique=True),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True)
    kind: Mapped[str] = mapped_column(String(16))
    code: Mapped[str] = mapped_column(String(12))
    name: Mapped[str] = mapped_column(String(100))
    parent_id: Mapped[str | None] = mapped_column(ForeignKey("civic_wards.id"), index=True)
    geometry: Mapped[dict[str, Any] | None] = mapped_column(JSON(none_as_null=True))
    geometry_version: Mapped[str | None] = mapped_column(String(10))
    geometry_source: Mapped[str | None] = mapped_column(String(500))
    geometry_license: Mapped[str | None] = mapped_column(String(500))
    min_lat: Mapped[float | None] = mapped_column(Float)
    max_lat: Mapped[float | None] = mapped_column(Float)
    min_lng: Mapped[float | None] = mapped_column(Float)
    max_lng: Mapped[float | None] = mapped_column(Float)


class CivicOffice(Base):
    __tablename__ = "civic_offices"
    __table_args__ = (Index("ix_civic_offices_issue_scope", "issue_type", "scope"),)

    id: Mapped[str] = mapped_column(String(200), primary_key=True)
    role: Mapped[str] = mapped_column(String(20))
    ward_id: Mapped[str | None] = mapped_column(ForeignKey("civic_wards.id"), index=True)
    name: Mapped[str | None] = mapped_column(String(200))
    title: Mapped[str] = mapped_column(String(200))
    department: Mapped[str] = mapped_column(String(120))
    scope: Mapped[str | None] = mapped_column(String(80))
    issue_type: Mapped[str | None] = mapped_column(String(32))
    source_url: Mapped[str] = mapped_column(String(500))
    as_of: Mapped[str] = mapped_column(String(10))


class IssueCivicTag(Base):
    __tablename__ = "issue_civic_tags"

    issue_id: Mapped[int] = mapped_column(
        ForeignKey("issues.id", ondelete="CASCADE"), primary_key=True
    )
    role: Mapped[str] = mapped_column(String(20), primary_key=True)
    office_id: Mapped[str] = mapped_column(ForeignKey("civic_offices.id"))
    snapshot: Mapped[dict[str, Any]] = mapped_column(JSON)
