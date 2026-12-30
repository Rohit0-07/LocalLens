import asyncio
import threading
from unittest.mock import Mock

from app.core.storage import S3Storage

from tests.conftest import _TEST_SETTINGS


async def test_health(client):
    response = await client.get("/api/v1/health")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert body["version"] == _TEST_SETTINGS.version


async def test_database_outage_keeps_liveness_but_blocks_readiness(app, client, monkeypatch):
    engine = Mock()
    engine.connect.side_effect = OSError("private database address")
    with monkeypatch.context() as patch:
        patch.setattr(app.state.database, "engine", engine)
        assert (await client.get("/api/v1/health")).status_code == 200
        response = await client.get("/api/v1/ready")
        assert response.status_code == 503
        assert "private database address" not in response.text
        engine.connect.assert_called_once()

    response = await client.get("/api/v1/ready")
    assert response.status_code == 200
    assert response.json() == {"status": "ready"}
    assert response.headers["cache-control"] == "no-store"


async def test_local_storage_unavailable_then_recovers(app, client, tmp_path):
    blocked = tmp_path / "file"
    blocked.touch()
    app.state.settings = _TEST_SETTINGS.model_copy(update={"media_dir": str(blocked)})
    response = await client.get("/api/v1/ready")
    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response.headers["cache-control"] == "no-store"

    app.state.settings = _TEST_SETTINGS.model_copy(update={"media_dir": str(tmp_path)})
    assert (await client.get("/api/v1/ready")).status_code == 200
    assert list(tmp_path.iterdir()) == [blocked]


async def test_s3_readiness_checks_bucket_without_uploading(app, client, monkeypatch):
    bucket = Mock()
    monkeypatch.setattr(S3Storage, "_client_or_raise", lambda self: bucket)
    app.state.settings = _TEST_SETTINGS.model_copy(
        update={"storage_backend": "s3", "s3_bucket": "test-bucket"}
    )
    bucket.head_bucket.side_effect = OSError("unreachable")
    assert (await client.get("/api/v1/ready")).status_code == 503
    bucket.head_bucket.assert_called_once_with(Bucket="test-bucket")
    bucket.head_bucket.side_effect = None
    assert (await client.get("/api/v1/ready")).status_code == 200
    bucket.put_object.assert_not_called()
    bucket.delete_object.assert_not_called()


async def test_slow_dependency_times_out(app, client, monkeypatch):
    class SlowEngine:
        def connect(self):
            return self

        async def __aenter__(self):
            await asyncio.Event().wait()

        async def __aexit__(self, *args):
            pass

    monkeypatch.setattr(app.state.database, "engine", SlowEngine())
    monkeypatch.setattr("app.api.health._READY_TIMEOUT_SECONDS", 0.01)
    async with asyncio.timeout(1):
        assert (await client.get("/api/v1/ready")).status_code == 503


async def test_timed_out_storage_checks_share_unfinished_io(app, client, monkeypatch):
    release = threading.Event()
    check = Mock(side_effect=lambda settings: release.wait(timeout=2))
    monkeypatch.setattr("app.api.health.check_storage_ready", check)
    monkeypatch.setattr("app.api.health._READY_TIMEOUT_SECONDS", 0.1)
    try:
        for _ in range(2):
            assert (await client.get("/api/v1/ready")).status_code == 503
        check.assert_called_once()
    finally:
        release.set()
        await app.state.storage_probe
    assert (await client.get("/api/v1/ready")).status_code == 200
    assert check.call_count == 2
