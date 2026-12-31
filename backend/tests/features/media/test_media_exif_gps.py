"""Feature F-A (backend): EXIF GPS embedding + captured_at echo.

Covers:
  - unit round-trip: the embedder writes GPSInfo (tag 34853) with coordinates
    within 1e-6 of the input,
  - ``POST /api/v1/media/upload`` with ``captured_lat``/``captured_lng`` stores
    a file whose served bytes contain GPSInfo,
  - fuzzed uploads write rounded GPS metadata on every request and keep it
    out of thumbnails,
  - uploads without coordinates carry no GPSInfo,
  - ``captured_at`` is echoed back in the upload response.
"""

import base64
from datetime import datetime
from io import BytesIO

import httpx
import pytest
from PIL import Image
from PIL.ExifTags import GPS, IFD, Base
from PIL.TiffImagePlugin import IFDRational

pytestmark = pytest.mark.asyncio


def _make_jpeg_bytes(exif: Image.Exif | None = None) -> bytes:
    """Return a tiny, valid JPEG so PIL can round-trip EXIF data."""
    buffer = BytesIO()
    Image.new("RGB", (64, 64), color=(120, 80, 40)).save(
        buffer, format="JPEG", exif=exif if exif is not None else b""
    )
    return buffer.getvalue()


@pytest.fixture
def jpeg_with_gps() -> bytes:
    exif = Image.Exif()
    exif[IFD.GPSInfo] = {
        GPS.GPSLatitudeRef: "S",
        GPS.GPSLatitude: (IFDRational(33), IFDRational(51), IFDRational(37, 2)),
        GPS.GPSLongitudeRef: "E",
        GPS.GPSLongitude: (IFDRational(151), IFDRational(12), IFDRational(39, 2)),
        GPS.GPSAltitude: IFDRational(42),
    }
    jpeg = _make_jpeg_bytes(exif)
    with Image.open(BytesIO(jpeg)) as image:
        assert GPS.GPSAltitude in image.getexif().get_ifd(IFD.GPSInfo)
    return jpeg


def _as_float(value):
    """Normalize a PIL rational / IFDRational / DMS tuple to a float."""
    if isinstance(value, tuple):
        if len(value) == 3:  # DMS: (deg, minutes, seconds)
            deg, minutes, seconds = value
            return (
                _as_float(deg)
                + _as_float(minutes) / 60.0
                + _as_float(seconds) / 3600.0
            )
        if len(value) == 2:  # single rational (numerator, denominator)
            return _as_float(value[0]) / _as_float(value[1])
    return float(value)


def _gps_to_decimal(gps_ifd):
    """Extract (lat, lng) decimal degrees from a PIL GPSInfo IFD dict."""
    lat = _as_float(gps_ifd[2])
    lng = _as_float(gps_ifd[4])
    if str(gps_ifd.get(1, "")).upper() == "S":
        lat = -lat
    if str(gps_ifd.get(3, "")).upper() == "W":
        lng = -lng
    return lat, lng


async def test_embed_exif_gps_writes_gpsinfo():
    """Unit: EXIF GPS embedding writes GPSInfo (tag 34853) with input coords.

    Function name/signature follow the F-A plan §4 EXIF GPS embedding contract:
    ``embed_exif_gps(image_bytes, lat, lng) -> image_bytes``. If the interface
    contract names this function differently, only the import below changes.
    """
    from app.features.media.service import embed_exif_gps

    jpeg_bytes = _make_jpeg_bytes()
    embedded = embed_exif_gps(jpeg_bytes, lat=19.11, lng=72.87)

    exif = Image.open(BytesIO(embedded)).getexif()
    assert 34853 in exif  # GPSInfo IFD present

    gps = exif.get_ifd(IFD.GPSInfo)
    lat, lng = _gps_to_decimal(gps)
    assert abs(lat - 19.11) < 1e-6
    assert abs(lng - 72.87) < 1e-6


async def test_upload_with_coords_embeds_gps_exif(
    client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    """Uploading with captured_lat/captured_lng stores a file with GPSInfo."""
    b64 = base64.b64encode(_make_jpeg_bytes()).decode("utf-8")
    res = await client.post(
        "/api/v1/media/upload",
        json={
            "base64_payload": b64,
            "is_in_app_camera": True,
            "captured_lat": 19.113617,
            "captured_lng": 72.869756,
        },
        headers=auth_headers,
    )
    assert res.status_code == 201, res.text
    data = res.json()
    assert (data["latitude"], data["longitude"]) == (19.113617, 72.869756)

    file_res = await client.get(data["url"], headers=auth_headers)
    assert file_res.status_code == 200

    exif = Image.open(BytesIO(file_res.content)).getexif()
    assert 34853 in exif
    assert _gps_to_decimal(exif.get_ifd(IFD.GPSInfo)) == pytest.approx(
        (19.113617, 72.869756), abs=1e-6
    )


async def test_fuzzed_upload_replaces_gps_exif_on_each_request(
    client: httpx.AsyncClient, auth_headers: dict[str, str], jpeg_with_gps: bytes
) -> None:
    payload = {
        "base64_payload": base64.b64encode(jpeg_with_gps).decode("utf-8"),
        "is_in_app_camera": True,
        "captured_lat": 19.113617,
        "captured_lng": -72.869756,
        "captured_at": "2026-08-19T10:30:40+00:00",
        "is_fuzzed": True,
    }

    for _ in range(2):
        response = await client.post("/api/v1/media/upload", json=payload, headers=auth_headers)
        assert response.status_code == 201, response.text
        data = response.json()
        assert data["is_fuzzed"] is True
        assert (data["latitude"], data["longitude"]) == (19.11, -72.87)
        assert data["is_verified"] is True
        assert data["watermark_label"] == "LocalLens Verified"
        assert datetime.fromisoformat(data["captured_at"]) == datetime(2026, 8, 19, 10, 30, 40)

        full_size = await client.get(data["url"], headers=auth_headers)
        assert full_size.status_code == 200
        with Image.open(BytesIO(full_size.content)) as image:
            exif = image.getexif()
            gps = exif.get_ifd(IFD.GPSInfo)
            assert _gps_to_decimal(gps) == pytest.approx((19.11, -72.87), abs=1e-6)
            assert GPS.GPSAltitude not in gps
            assert gps[GPS.GPSTimeStamp] == (10, 30, 40)
            assert exif[Base.DateTime] == "2026:08:19 10:30:40"

        thumbnail = await client.get(data["thumbnail_url"], headers=auth_headers)
        assert thumbnail.status_code == 200
        with Image.open(BytesIO(thumbnail.content)) as image:
            assert IFD.GPSInfo not in image.getexif()


async def test_upload_without_coords_has_no_gps_exif(
    client: httpx.AsyncClient, auth_headers: dict[str, str], jpeg_with_gps: bytes
) -> None:
    """Uploading without coordinates produces a file with no GPSInfo."""
    b64 = base64.b64encode(jpeg_with_gps).decode("utf-8")
    res = await client.post(
        "/api/v1/media/upload",
        json={"base64_payload": b64, "is_in_app_camera": True},
        headers=auth_headers,
    )
    assert res.status_code == 201, res.text

    file_res = await client.get(res.json()["url"], headers=auth_headers)
    assert file_res.status_code == 200

    exif = Image.open(BytesIO(file_res.content)).getexif()
    assert 34853 not in exif


async def test_captured_at_echoed_in_response(
    client: httpx.AsyncClient, auth_headers: dict[str, str]
) -> None:
    """Uploading with captured_at echoes the ISO timestamp in the response."""
    b64 = base64.b64encode(_make_jpeg_bytes()).decode("utf-8")
    captured_at = "2026-08-19T10:30:00"
    res = await client.post(
        "/api/v1/media/upload",
        json={
            "base64_payload": b64,
            "is_in_app_camera": True,
            "captured_lat": 19.11,
            "captured_lng": 72.87,
            "captured_at": captured_at,
        },
        headers=auth_headers,
    )
    assert res.status_code == 201, res.text
    echoed = res.json().get("captured_at")
    assert echoed is not None
    assert datetime.fromisoformat(echoed.replace("Z", "+00:00")) == datetime.fromisoformat(
        captured_at
    )
