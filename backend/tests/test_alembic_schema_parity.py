import os
import subprocess
import sys
from pathlib import Path

import pytest
from sqlalchemy import create_engine, inspect, text

_BACKEND = Path(__file__).resolve().parents[1]


def _alembic(path: Path, *args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-m", "alembic", *args],
        cwd=_BACKEND,
        env={**os.environ, "LOCALLENS_DATABASE_URL": f"sqlite+aiosqlite:///{path}"},
        capture_output=True,
        text=True,
        check=check,
    )


def test_fresh_install_matches_models(tmp_path):
    path = tmp_path / "fresh.db"
    _alembic(path, "upgrade", "head")
    _alembic(path, "upgrade", "head")
    _alembic(path, "check")
    with create_engine(f"sqlite:///{path}").connect() as conn:
        assert conn.execute(text("PRAGMA foreign_key_check")).all() == []
        columns = {column["name"]: column for column in inspect(conn).get_columns("notifications")}
        assert columns["user_id"]["type"].python_type is int


def _add_legacy_notification(conn, owner: str) -> None:
    conn.execute(text("INSERT INTO users (id, phone) VALUES (1, '+919111110000')"))
    conn.exec_driver_sql(
        """CREATE TABLE notifications (
            id VARCHAR(36) PRIMARY KEY NOT NULL,
            user_id VARCHAR(64) NOT NULL REFERENCES users(id),
            title VARCHAR(255) NOT NULL, body TEXT NOT NULL,
            type VARCHAR(64) NOT NULL, reference_id VARCHAR(255),
            is_read BOOLEAN NOT NULL, created_at DATETIME DEFAULT CURRENT_TIMESTAMP NOT NULL
        )"""
    )
    conn.execute(
        text(
            "INSERT INTO notifications(id, user_id, title, body, type, is_read) "
            "VALUES ('legacy', :owner, 'Notice', 'Body', 'system_notice', 1)"
        ),
        {"owner": owner},
    )


@pytest.mark.parametrize("owner", ["1", "01", "missing"])
def test_legacy_notifications_preserved_or_reviewed(tmp_path, owner):
    path = tmp_path / "legacy.db"
    _alembic(path, "upgrade", "8f303c4a26f1")
    with create_engine(f"sqlite:///{path}").begin() as conn:
        _add_legacy_notification(conn, owner)
        conn.exec_driver_sql(
            "INSERT INTO issues (id,title,description,category,status,latitude,longitude,"
            "is_anonymous,reporter_id) VALUES (19,'Existing report','','road','open',19.1,72.8,1,1)"
        )
        conn.exec_driver_sql(
            "INSERT INTO comments (id,issue_id,author_id,anon_id,content) "
            "VALUES ('comment',19,1,'fixture','Existing comment')"
        )
        conn.exec_driver_sql(
            "INSERT INTO media (id,user_id,url,thumbnail_url,is_verified,watermark_label,"
            "derived_hash,is_fuzzed,is_in_app_camera,created_at,issue_id) VALUES "
            "('media','1','/photo.jpg','/thumb.jpg',0,'fixture','fixture',0,0,CURRENT_TIMESTAMP,19)"
        )

    result = _alembic(path, "upgrade", "head", check=False)
    with create_engine(f"sqlite:///{path}").connect() as conn:
        if owner == "1":
            assert result.returncode == 0, result.stderr
            assert conn.execute(text("SELECT user_id,is_read FROM notifications")).one() == (1, 1)
            assert conn.execute(text("SELECT issue_id,content FROM comments")).one() == (
                19,
                "Existing comment",
            )
            assert conn.execute(text("SELECT issue_id FROM media")).scalar_one() == 19
            assert conn.execute(text("PRAGMA foreign_key_check")).all() == []
        else:
            assert result.returncode != 0
            assert "Notification ownership requires review" in result.stderr
            assert conn.execute(text("SELECT user_id FROM notifications")).scalar_one() == owner
            assert not inspect(conn).has_table("representative_profiles")
    if owner == "1":
        _alembic(path, "check")


def test_early_report_survives_upgrade(tmp_path):
    path = tmp_path / "early.db"
    _alembic(path, "upgrade", "4bc740cb655c")
    with create_engine(f"sqlite:///{path}").begin() as conn:
        conn.exec_driver_sql("INSERT INTO users (id, phone) VALUES (1, '+919111110000')")
        conn.exec_driver_sql(
            "INSERT INTO issues (id,title,description,category,status,latitude,longitude,is_anonymous,reporter_id) "
            "VALUES (19,'Existing report','','road','open',19.1,72.8,1,1)"
        )
    _alembic(path, "upgrade", "head")
    with create_engine(f"sqlite:///{path}").connect() as conn:
        assert conn.exec_driver_sql(
            "SELECT title, ward, is_anonymous, is_hidden, reporter_id FROM issues WHERE id = 19"
        ).one() == ("Existing report", "Unmapped ward", 1, 0, 1)
        assert conn.execute(text("PRAGMA foreign_key_check")).all() == []
