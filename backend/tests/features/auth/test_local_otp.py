import logging

import httpx
import pytest
from app.core.config import Settings
from app.features.auth import service
from fastapi import FastAPI

_CHANNELS = [
    ("phone", "+919876543210", "otp/request", "otp/verify"),
    ("email", "citizen@example.com", "email/request-otp", "email/verify-otp"),
]


@pytest.mark.parametrize(("channel", "recipient", "request_path", "verify_path"), _CHANNELS)
async def test_development_otp_resend_and_verify(
    app: FastAPI,
    client: httpx.AsyncClient,
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
    channel: str,
    recipient: str,
    request_path: str,
    verify_path: str,
) -> None:
    app.state.settings = Settings(environment="development", otp_master_code="000000")
    codes = iter(["123456", "045678"])
    monkeypatch.setattr(service, "generate_otp", lambda: next(codes))
    caplog.set_level(logging.INFO, logger="locallens.auth")
    target = {channel: recipient}
    for code in ("123456", "045678"):
        caplog.clear()
        issued = await client.post(f"/api/v1/auth/{request_path}", json=target)
        assert issued.status_code == 204
        assert issued.content == b""
        messages = [r.message for r in caplog.records if r.name == "locallens.auth"]
        assert len(messages) == 1
        assert code in messages[0] and channel in messages[0]
        assert recipient not in messages[0]

    for code, expected in [("000000", 400), ("123456", 400), ("045678", 200), ("045678", 400)]:
        verified = await client.post(f"/api/v1/auth/{verify_path}", json={**target, "code": code})
        assert verified.status_code == expected


@pytest.mark.parametrize("environment", ["production", "staging", "test"])
async def test_no_otp_logs_outside_development(
    app: FastAPI,
    client: httpx.AsyncClient,
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
    environment: str,
) -> None:
    app.state.settings = Settings(
        environment=environment,
        jwt_secret="a" * 32,
        anon_hmac_secret="b" * 32,
        otp_master_code=None,
    )
    monkeypatch.setattr(service, "generate_otp", lambda: "238491")
    caplog.set_level(logging.DEBUG, logger="locallens.auth")
    for channel, recipient, request_path, _ in _CHANNELS:
        response = await client.post(f"/api/v1/auth/{request_path}", json={channel: recipient})
        assert response.status_code == 204
        assert response.content == b""
    assert "238491" not in caplog.text
    assert not any(record.name == "locallens.auth" for record in caplog.records)


@pytest.mark.parametrize("path", ["otp/verify", "verify-otp", "email/verify-otp"])
async def test_invalid_verification_never_echoes_codes(
    client: httpx.AsyncClient, path: str
) -> None:
    target = (
        {"email": "test@example.com"} if path.startswith("email") else {"phone": "+919876543210"}
    )
    response = await client.post(f"/api/v1/auth/{path}", json={**target, "code": "123456 "})
    assert response.status_code == 422
    assert "123456" not in response.text
