import base64
from io import BytesIO
from unittest.mock import Mock

import pytest
from app.core.storage import S3Storage
from PIL import Image

pytestmark = pytest.mark.asyncio


async def upload(client, headers):
    data = BytesIO()
    Image.new("RGB", (32, 32)).save(data, format="JPEG")
    result = await client.post(
        "/api/v1/media/upload",
        headers=headers,
        json={"base64_payload": base64.b64encode(data.getvalue()).decode()},
    )
    assert result.status_code == 201
    return result.json()


async def test_unlinked_upload_and_unknown_file(
    app, client, auth_headers, create_user_headers, tmp_path
):
    app.state.settings = app.state.settings.model_copy(update={"media_dir": str(tmp_path)})
    other = await create_user_headers("+919876540004")
    photo = await upload(client, auth_headers)
    for url in (photo["url"], photo["thumbnail_url"]):
        for headers in ({}, other):
            assert (await client.get(url, headers=headers)).status_code == 404
        assert (await client.get(url, headers=auth_headers)).status_code == 200
    (tmp_path / "private.jpg").write_bytes(b"not registered")
    assert (
        await client.get("/api/v1/media/files/private.jpg", headers=auth_headers)
    ).status_code == 404


async def test_bucket_upload_is_private_and_authorized_before_read(
    app, client, auth_headers, monkeypatch
):
    app.state.settings = app.state.settings.model_copy(
        update={"storage_backend": "s3", "s3_bucket": "private-test"}
    )
    bucket = Mock()
    monkeypatch.setattr(S3Storage, "_client_or_raise", lambda self: bucket)
    photo = await upload(client, auth_headers)
    assert bucket.put_object.call_count == 2
    for call in bucket.put_object.call_args_list:
        assert "ACL" not in call.kwargs
    for url in (photo["url"], photo["thumbnail_url"]):
        assert url.startswith("/api/v1/media/files/")
        bucket.reset_mock()
        denied = await client.get(url)
        assert denied.status_code == 404 and "location" not in denied.headers
        bucket.get_object.assert_not_called()
        body = BytesIO(b"image bytes")
        bucket.get_object.return_value = {"Body": body}
        allowed = await client.get(url, headers=auth_headers)
        assert allowed.status_code == 200 and allowed.content == b"image bytes"
        assert "location" not in allowed.headers
        assert body.closed
        bucket.get_object.assert_called_once_with(Bucket="private-test", Key=url.split("/")[-1])


async def test_resolution_upload_follows_issue_and_replacement(
    client, auth_headers, create_user_headers
):
    other = await create_user_headers("+919876540004")
    created = await client.post(
        "/api/v1/issues",
        headers=auth_headers,
        json={
            "title": "Broken road",
            "latitude": 19.11,
            "longitude": 72.87,
        },
    )
    endpoint = f"/api/v1/issues/{created.json()['id']}/resolve"
    foreign = await upload(client, other)
    refused = await client.post(
        endpoint, headers=auth_headers, json={"resolution_proof": foreign["url"]}
    )
    assert refused.status_code == 422
    assert (await client.get(foreign["url"])).status_code == 404
    first = await upload(client, auth_headers)
    second = await upload(client, auth_headers)
    for photo in (first, second):
        response = await client.post(
            endpoint, headers=auth_headers, json={"resolution_proof": photo["url"]}
        )
        assert response.status_code == 200, response.text
        assert (await client.get(photo["thumbnail_url"])).status_code == 200
    assert (await client.get(first["url"])).status_code == 404
