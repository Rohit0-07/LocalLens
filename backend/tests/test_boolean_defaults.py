from io import StringIO
from pathlib import Path

from alembic.operations import Operations
from alembic.runtime.migration import MigrationContext
from alembic.script import ScriptDirectory
from app.features.auth.models import User
from app.features.representatives.models import RepresentativeProfile
from sqlalchemy.dialects import postgresql, sqlite
from sqlalchemy.schema import CreateColumn


def test_postgresql_migrations_generate_boolean_defaults():
    scripts = ScriptDirectory(str(Path(__file__).resolve().parents[1] / "alembic"))
    buffer = StringIO()
    context = MigrationContext.configure(
        dialect_name="postgresql", opts={"as_sql": True, "output_buffer": buffer}
    )
    with Operations.context(context):
        for revision in ("3e078a4dc3b1", "3dded8bbe33a"):
            scripts.get_revision(revision).module.upgrade()

    ddl = buffer.getvalue().lower()
    for column in ("is_hidden", "is_admin", "is_banned"):
        assert f"{column} boolean default false" in ddl
    assert "is_verified boolean default true" in ddl


def test_model_ddl_uses_dialect_specific_boolean_literals():
    for column, pg_default, sqlite_default in (
        (User.__table__.c.is_verified, "true", "1"),
        (RepresentativeProfile.__table__.c.is_unclaimed, "false", "0"),
    ):
        ddl = CreateColumn(column)
        assert f"default {pg_default}" in str(ddl.compile(dialect=postgresql.dialect())).lower()
        assert f"default {sqlite_default}" in str(ddl.compile(dialect=sqlite.dialect())).lower()
