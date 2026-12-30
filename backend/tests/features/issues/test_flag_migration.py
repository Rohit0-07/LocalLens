import os
import subprocess
import sys
from pathlib import Path

import pytest
import sqlalchemy as sa
from app.features.issues.models import Flag
from sqlalchemy.exc import IntegrityError


def _upgrade(
    path: Path, target: str = "head", *, check: bool = True
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-m", "alembic", "upgrade", target],
        cwd=Path(__file__).resolve().parents[3],
        env={**os.environ, "LOCALLENS_DATABASE_URL": f"sqlite+aiosqlite:///{path}"},
        capture_output=True,
        text=True,
        check=check,
    )


def test_fresh_flags_match_orm(tmp_path: Path) -> None:
    path = tmp_path / "fresh.db"
    _upgrade(path)
    engine = sa.create_engine(f"sqlite:///{path}")
    inspector = sa.inspect(engine)
    table = Flag.__table__
    assert {c["name"]: c["nullable"] for c in inspector.get_columns("flags")} == {
        column.name: column.nullable for column in table.columns
    }
    assert {idx["name"] for idx in inspector.get_indexes("flags")} == {
        idx.name for idx in table.indexes
    }
    assert {u["name"] for u in inspector.get_unique_constraints("flags")} == {
        "uq_flags_issue_reporter",
        "uq_flags_issue_anon",
    }
    assert {
        fk["referred_table"]: fk["options"]["ondelete"]
        for fk in inspector.get_foreign_keys("flags")
    } == {"users": "SET NULL", "issues": "CASCADE"}
    engine.dispose()


@pytest.mark.parametrize("duplicate", [False, True])
def test_upgrade_preserves_legacy_reports(tmp_path: Path, duplicate: bool) -> None:
    path = tmp_path / "legacy.db"
    _upgrade(path, "e4b7c19a208d")
    engine = sa.create_engine(f"sqlite:///{path}")
    with engine.begin() as conn:
        conn.exec_driver_sql(
            "CREATE TABLE flags (id INTEGER PRIMARY KEY, issue_id INTEGER NOT NULL REFERENCES "
            "issues(id) ON DELETE CASCADE, reporter_id INTEGER REFERENCES users(id) ON DELETE SET NULL, "
            "anon_id VARCHAR(64), category VARCHAR(32) NOT NULL, details VARCHAR(500), "
            "created_at DATETIME DEFAULT CURRENT_TIMESTAMP NOT NULL)"
        )
        conn.exec_driver_sql(
            "INSERT INTO flags(issue_id, reporter_id, anon_id, category, details) "
            "VALUES (1, 12, 'a', 'spam', 'original')"
        )
        if duplicate:
            conn.exec_driver_sql(
                "INSERT INTO flags(issue_id, reporter_id, anon_id, category) VALUES (1, 12, 'b', 'pii')"
            )
    result = _upgrade(path, check=False)
    with engine.connect() as conn:
        assert conn.exec_driver_sql("SELECT details FROM flags WHERE id=1").scalar() == "original"
        if duplicate:
            assert result.returncode != 0 and "duplicate" in result.stderr.lower()
            assert conn.exec_driver_sql("SELECT count(*) FROM flags").scalar() == 2
            assert not sa.inspect(conn).get_indexes("flags")
        else:
            assert result.returncode == 0, result.stderr
            for reporter, anon in [(12, "b"), (13, "a")]:
                with pytest.raises(IntegrityError):
                    conn.exec_driver_sql(
                        "INSERT INTO flags(issue_id,reporter_id,anon_id,category) "
                        "VALUES (1, ?, ?, 'other')",
                        (reporter, anon),
                    )
    engine.dispose()
