from collections.abc import Sequence
from itertools import pairwise
from typing import Any


def _ring_contains(ring: Sequence[Sequence[float]], lng: float, lat: float) -> bool | None:
    """Return None on the ring edge, so boundaries never select an office."""
    inside = False
    for (x1, y1), (x2, y2) in pairwise(ring):
        cross = (lng - x1) * (y2 - y1) - (lat - y1) * (x2 - x1)
        if (
            abs(cross) <= 1e-12
            and min(x1, x2) <= lng <= max(x1, x2)
            and min(y1, y2) <= lat <= max(y1, y2)
        ):
            return None
        if (y1 > lat) != (y2 > lat) and lng < (x2 - x1) * (lat - y1) / (y2 - y1) + x1:
            inside = not inside
    return inside


def contains_point(geometry: dict[str, Any], lng: float, lat: float) -> bool | None:
    polygons = geometry["coordinates"]
    if geometry["type"] == "Polygon":
        polygons = [polygons]
    matches = 0
    for polygon in polygons:
        shell, *holes = polygon
        outer = _ring_contains(shell, lng, lat)
        if outer is None:
            return None
        if outer:
            inner = [_ring_contains(hole, lng, lat) for hole in holes]
            if None in inner:
                return None
            matches += not any(inner)
    return None if matches > 1 else matches == 1
