from pathlib import Path

import pytest
from app.core.config import Settings

_FALLBACK_URL = "postgres://fallback.invalid/locallens"


@pytest.fixture(autouse=True)
def isolate_settings(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.delenv("LOCALLENS_DATABASE_URL", raising=False)
    monkeypatch.setenv("LOCALLENS_MEDIA_DIR", str(tmp_path))


def test_constructor_database_url_wins_over_both_environment_variables(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("LOCALLENS_DATABASE_URL", "postgresql://preferred.invalid/locallens")
    monkeypatch.setenv("DATABASE_URL", _FALLBACK_URL)

    settings = Settings(_env_file=None, database_url="sqlite:///:memory:")

    assert settings.database_url == "sqlite+aiosqlite:///:memory:"


def test_prefixed_database_url_wins_over_unprefixed_alias(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("LOCALLENS_DATABASE_URL", "sqlite:///:memory:")
    monkeypatch.setenv("DATABASE_URL", _FALLBACK_URL)

    assert Settings(_env_file=None).database_url == "sqlite+aiosqlite:///:memory:"


@pytest.mark.parametrize(
    ("url", "expected"),
    [
        (_FALLBACK_URL, "postgresql+asyncpg://fallback.invalid/locallens"),
        (
            "postgresql://fallback.invalid/locallens",
            "postgresql+asyncpg://fallback.invalid/locallens",
        ),
        (
            "postgresql+psycopg://fallback.invalid/locallens",
            "postgresql+psycopg://fallback.invalid/locallens",
        ),
    ],
)
def test_unprefixed_alias_supplies_database_url_when_configured_alone(
    monkeypatch: pytest.MonkeyPatch, url: str, expected: str
) -> None:
    monkeypatch.setenv("DATABASE_URL", url)

    assert Settings(_env_file=None).database_url == expected


def test_database_url_defaults_to_local_sqlite() -> None:
    db_path = Path(__file__).resolve().parents[1] / "locallens.db"

    assert Settings(_env_file=None).database_url == f"sqlite+aiosqlite:///{db_path.as_posix()}"
