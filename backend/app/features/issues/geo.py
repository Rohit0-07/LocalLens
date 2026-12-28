import math

from sqlalchemy import ColumnElement, Select, SQLColumnExpression, func, select, true
from sqlalchemy.orm import selectinload

from app.features.issues.models import Issue

_EARTH_RADIUS_KM = 6371.0


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    d_lat = math.radians(lat2 - lat1)
    d_lng = math.radians(lng2 - lng1)
    a = (
        math.sin(d_lat / 2) ** 2
        + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(d_lng / 2) ** 2
    )
    return _EARTH_RADIUS_KM * 2 * math.asin(math.sqrt(a))


def within_radius(
    row_latitude: SQLColumnExpression[float] | SQLColumnExpression[float | None],
    row_longitude: SQLColumnExpression[float] | SQLColumnExpression[float | None],
    latitude: float,
    longitude: float,
    radius_km: float,
) -> ColumnElement[bool]:
    """Compare haversine terms in SQL so pagination only sees matching rows."""
    angular_radius = radius_km / _EARTH_RADIUS_KM
    if angular_radius >= math.pi:
        return true()

    latitude_delta = math.degrees(angular_radius)
    lat_sine = func.sin(func.radians(row_latitude - latitude) / 2)
    lng_sine = func.sin(func.radians(row_longitude - longitude) / 2)
    longitude_weight = math.cos(math.radians(latitude)) * func.cos(func.radians(row_latitude))
    distance_term = lat_sine * lat_sine + longitude_weight * lng_sine * lng_sine
    return row_latitude.between(latitude - latitude_delta, latitude + latitude_delta) & (
        distance_term <= math.sin(angular_radius / 2) ** 2
    )


async def bbox_statement(
    latitude: float, longitude: float, radius_km: float
) -> Select[tuple[Issue]]:
    delta_lat = radius_km / 111.0
    delta_lng = radius_km / (111.0 * math.cos(math.radians(latitude))) if latitude != 90 else 0.0
    return (
        select(Issue)
        .options(selectinload(Issue.reporter))
        .where(
            Issue.latitude.between(latitude - delta_lat, latitude + delta_lat),
            Issue.longitude.between(longitude - delta_lng, longitude + delta_lng),
        )
    )
