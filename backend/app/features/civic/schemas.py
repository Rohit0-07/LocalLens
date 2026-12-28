from typing import Any, Literal

from pydantic import BaseModel


class CivicWardOut(BaseModel):
    id: str
    kind: str
    code: str
    name: str
    parent_id: str | None
    mapped: bool
    geometry_version: str | None


class CivicOfficeOut(BaseModel):
    id: str
    role: str
    ward_id: str | None
    name: str | None
    title: str
    department: str
    scope: str | None
    issue_type: str | None
    source_url: str
    as_of: str


class CivicTagOut(CivicOfficeOut):
    assigned_ward_id: str
    geometry_version: str


CivicWardKind = Literal["admin", "electoral"]


class CivicBoundaryOut(BaseModel):
    code: str
    geometry: dict[str, Any]


class CivicBoundaryLayerOut(BaseModel):
    directory_available: bool
    boundaries: list[CivicBoundaryOut]
