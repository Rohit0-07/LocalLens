"""Import an authorized, complete WGS84 ward layer into an explicit database."""

import argparse
import asyncio
import json
from datetime import date
from itertools import pairwise
from pathlib import Path
from typing import Any

from app.core.config import Settings
from app.core.database import Database
from app.features.civic.models import CivicWard
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession


def _geometry(feature: dict[str, Any]) -> tuple[dict[str, Any], tuple[float, float, float, float]]:
    shape = feature.get("geometry")
    if not isinstance(shape, dict) or shape.get("type") not in ("Polygon", "MultiPolygon"):
        raise ValueError("Each ward must have Polygon or MultiPolygon geometry")
    polygons = shape.get("coordinates")
    if shape["type"] == "Polygon":
        polygons = [polygons]
    points = []
    if not isinstance(polygons, list) or not polygons:
        raise ValueError("Ward geometry cannot be empty")
    for polygon in polygons:
        if not isinstance(polygon, list) or not polygon:
            raise ValueError("Polygon must have an outer ring")
        for ring in polygon:
            if not isinstance(ring, list) or len(ring) < 4 or ring[0] != ring[-1]:
                raise ValueError("Polygon rings must be closed and contain at least four positions")
            for point in ring:
                if not isinstance(point, list) or len(point) != 2:
                    raise ValueError("Expected [longitude, latitude] positions")
                lng, lat = point
                if (
                    type(lng) not in (int, float)
                    or type(lat) not in (int, float)
                    or not 72.70 <= lng <= 73.15
                    or not 18.80 <= lat <= 19.40
                ):
                    raise ValueError("Ward coordinates must be WGS84 positions in Mumbai")
                points.append((lng, lat))
            area = sum(x1 * y2 - x2 * y1 for (x1, y1), (x2, y2) in pairwise(ring))
            if abs(area) <= 1e-12:
                raise ValueError("Ward ring has zero area")
    longitudes, latitudes = zip(*points, strict=True)
    return shape, (min(latitudes), max(latitudes), min(longitudes), max(longitudes))


async def import_layer(
    session: AsyncSession,
    collection: dict[str, Any],
    *,
    kind: str,
    code_property: str,
    version: date,
    source_url: str,
    license_name: str,
) -> int:
    if kind not in ("admin", "electoral") or collection.get("type") != "FeatureCollection":
        raise ValueError("Expected a FeatureCollection for one of the two ward types")
    if not source_url.startswith("https://") or not license_name.strip():
        raise ValueError("An HTTPS source URL and reuse authorization are required")
    if kind == "electoral" and version < date(2025, 10, 3):
        raise ValueError("Electoral geometry predates the October 2025 final delimitation")

    wards = {
        ward.code: ward
        for ward in await session.scalars(select(CivicWard).where(CivicWard.kind == kind))
    }
    if len(wards) != (26 if kind == "admin" else 227):
        raise ValueError("Load the complete civic directory first")
    iso_version = version.isoformat()
    if any(
        ward.geometry_version and ward.geometry_version > iso_version for ward in wards.values()
    ):
        raise ValueError("Cannot overwrite a newer boundary layer")

    parsed = {}
    features = collection.get("features")
    if not isinstance(features, list):
        raise ValueError("FeatureCollection must have a features list")
    for feature in features:
        if not isinstance(feature, dict) or not isinstance(feature.get("properties"), dict):
            raise ValueError("Ward feature needs a properties object")
        code = str(feature["properties"].get(code_property, "")).strip().upper()
        if kind == "electoral" and code.isdecimal():
            code = str(int(code))
        if code in parsed or code not in wards:
            raise ValueError(f"Unexpected or duplicate ward code {code!r}")
        parsed[code] = _geometry(feature)
    if parsed.keys() != wards.keys():
        raise ValueError(
            f"Incomplete layer; missing ward codes: {', '.join(sorted(wards.keys() - parsed.keys()))}"
        )

    for code, (shape, bounds) in parsed.items():
        ward = wards[code]
        ward.geometry = shape
        ward.min_lat, ward.max_lat, ward.min_lng, ward.max_lng = bounds
        ward.geometry_version = iso_version
        ward.geometry_source = source_url
        ward.geometry_license = license_name
    await session.commit()
    return len(parsed)


async def _run(args: argparse.Namespace) -> None:
    settings = Settings(database_url=args.database_url)
    database = Database(settings.database_url)
    try:
        collection = json.loads(args.geojson.read_text(encoding="utf-8"))
        async with database.session_factory() as session:
            count = await import_layer(
                session,
                collection,
                kind=args.kind,
                code_property=args.code_property,
                version=args.version,
                source_url=args.source_url,
                license_name=args.license,
            )
        print(f"Imported {count} {args.kind} ward boundaries")
    finally:
        await database.dispose()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("geojson", type=Path)
    parser.add_argument("--database-url", required=True)
    parser.add_argument("--kind", choices=("admin", "electoral"), required=True)
    parser.add_argument("--code-property", default="code")
    parser.add_argument("--version", type=date.fromisoformat, required=True)
    parser.add_argument("--source-url", required=True)
    parser.add_argument("--license", required=True, help="Reuse license or authorization reference")
    asyncio.run(_run(parser.parse_args()))


if __name__ == "__main__":
    main()
