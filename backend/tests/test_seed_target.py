import sys
from pathlib import Path
from unittest.mock import ANY, AsyncMock, MagicMock, Mock

import pytest
import seed
from app.core.config import Settings

_POSTGRES_URL = "postgresql+asyncpg://implicit.invalid/locallens"
_EXPLICIT_URL = "postgresql+asyncpg://explicit.invalid/locallens"
_DEFAULT_SQLITE_URL = f"sqlite+aiosqlite:///{Path(seed.__file__).with_name('locallens.db')}"


@pytest.fixture(autouse=True)
def seed_env_file(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> Path:
    env_file = tmp_path / ".env"
    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.delenv("LOCALLENS_DATABASE_URL", raising=False)
    monkeypatch.setenv("LOCALLENS_MEDIA_DIR", str(tmp_path))
    monkeypatch.setattr(seed, "Settings", lambda **kwargs: Settings(_env_file=env_file, **kwargs))
    return env_file


@pytest.fixture
def database_constructor(monkeypatch: pytest.MonkeyPatch) -> Mock:
    database = MagicMock()
    database.drop_all = AsyncMock()
    database.create_all = AsyncMock()
    database.dispose = AsyncMock()
    constructor = Mock(return_value=database)
    monkeypatch.setattr(seed, "Database", constructor)
    monkeypatch.setattr(seed, "seed_database", AsyncMock())
    monkeypatch.setattr(seed, "_report", AsyncMock())
    return constructor


@pytest.mark.parametrize(
    ("source", "scheme", "flags"),
    [
        ("LOCALLENS_DATABASE_URL", "postgres://", []),
        ("DATABASE_URL", "postgresql://", ["--clear"]),
        ("dotenv", "postgresql+psycopg://", []),
        ("LOCALLENS_DATABASE_URL", "postgresql+asyncpg://", ["--db", ""]),
    ],
)
def test_implicit_postgresql_clear_requires_explicit_target(
    monkeypatch: pytest.MonkeyPatch,
    seed_env_file: Path,
    database_constructor: Mock,
    source: str,
    scheme: str,
    flags: list[str],
) -> None:
    url = f"{scheme}seed-user:seed-password@implicit.invalid/locallens"
    if source == "dotenv":
        seed_env_file.write_text(f"LOCALLENS_DATABASE_URL={url}\n")
    else:
        monkeypatch.setenv(source, url)
    monkeypatch.setattr(sys, "argv", ["seed.py", *flags])

    with pytest.raises(SystemExit, match=r"--db.*--no-clear") as error:
        seed.main()

    assert "seed-user" not in str(error.value)
    assert "seed-password" not in str(error.value)
    assert "implicit.invalid" not in str(error.value)
    database_constructor.assert_not_called()


@pytest.mark.parametrize(
    ("flags", "implicit_url", "expected_url", "clear"),
    [
        (["--db", _EXPLICIT_URL], _POSTGRES_URL, _EXPLICIT_URL, True),
        (["--no-clear"], _POSTGRES_URL, _POSTGRES_URL, False),
        ([], None, _DEFAULT_SQLITE_URL, True),
    ],
)
def test_allowed_seed_target_preserves_clear_setting(
    monkeypatch: pytest.MonkeyPatch,
    database_constructor: Mock,
    flags: list[str],
    implicit_url: str | None,
    expected_url: str,
    clear: bool,
) -> None:
    if implicit_url is not None:
        monkeypatch.setenv("LOCALLENS_DATABASE_URL", implicit_url)
    monkeypatch.setattr(sys, "argv", ["seed.py", *flags])

    seed.main()

    database_constructor.assert_called_once_with(expected_url)
    database = database_constructor.return_value
    assert database.drop_all.await_count == int(clear)
    database.create_all.assert_awaited_once_with()
    session = database.session_factory.return_value.__aenter__.return_value
    seed.seed_database.assert_awaited_once_with(session, settings=ANY, clear=clear)
    database.dispose.assert_awaited_once_with()
