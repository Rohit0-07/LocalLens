"""Add Mumbai civic directory and issue tags.

Revision ID: a4c65f2daa19
Revises: f0a1b2c3d4e5
"""

import sqlalchemy as sa
from alembic import context, op
from app.features.civic.directory_seed import load_directory_v1

revision = "a4c65f2daa19"
down_revision = "f0a1b2c3d4e5"
branch_labels = None
depends_on = None


def upgrade() -> None:
    if not context.is_offline_mode():
        connection = op.get_bind()
        inspector = sa.inspect(connection)
        if all(
            inspector.has_table(table)
            for table in ("civic_wards", "civic_offices", "issue_civic_tags")
        ):
            # Some development databases already have these tables from create_all().
            metadata = sa.MetaData()
            wards = sa.Table("civic_wards", metadata, autoload_with=connection)
            offices = sa.Table("civic_offices", metadata, autoload_with=connection)
            _insert_directory(wards, offices, connection)
            return

    wards = op.create_table(
        "civic_wards",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("kind", sa.String(16), nullable=False),
        sa.Column("code", sa.String(12), nullable=False),
        sa.Column("name", sa.String(100), nullable=False),
        sa.Column("parent_id", sa.String(32), sa.ForeignKey("civic_wards.id")),
        sa.Column("geometry", sa.JSON(none_as_null=True)),
        sa.Column("geometry_version", sa.String(10)),
        sa.Column("geometry_source", sa.String(500)),
        sa.Column("geometry_license", sa.String(500)),
        sa.Column("min_lat", sa.Float()),
        sa.Column("max_lat", sa.Float()),
        sa.Column("min_lng", sa.Float()),
        sa.Column("max_lng", sa.Float()),
    )
    op.create_index("ix_civic_wards_kind_code", "civic_wards", ["kind", "code"], unique=True)
    op.create_index("ix_civic_wards_parent_id", "civic_wards", ["parent_id"])

    offices = op.create_table(
        "civic_offices",
        sa.Column("id", sa.String(200), primary_key=True),
        sa.Column("role", sa.String(20), nullable=False),
        sa.Column("ward_id", sa.String(32), sa.ForeignKey("civic_wards.id")),
        sa.Column("name", sa.String(200)),
        sa.Column("title", sa.String(200), nullable=False),
        sa.Column("department", sa.String(120), nullable=False),
        sa.Column("scope", sa.String(80)),
        sa.Column("issue_type", sa.String(32)),
        sa.Column("source_url", sa.String(500), nullable=False),
        sa.Column("as_of", sa.String(10), nullable=False),
    )
    op.create_index("ix_civic_offices_ward_id", "civic_offices", ["ward_id"])
    op.create_index("ix_civic_offices_issue_scope", "civic_offices", ["issue_type", "scope"])
    op.create_table(
        "issue_civic_tags",
        sa.Column(
            "issue_id",
            sa.Integer(),
            sa.ForeignKey("issues.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("role", sa.String(20), primary_key=True),
        sa.Column("office_id", sa.String(200), sa.ForeignKey("civic_offices.id"), nullable=False),
        sa.Column("snapshot", sa.JSON(), nullable=False),
    )
    _insert_directory(wards, offices)


def _insert_directory(
    wards: sa.Table,
    offices: sa.Table,
    connection: sa.Connection | None = None,
) -> None:
    directory = load_directory_v1()
    existing_wards = set() if connection is None else set(connection.scalars(sa.select(wards.c.id)))
    existing_offices = (
        set() if connection is None else set(connection.scalars(sa.select(offices.c.id)))
    )
    for kind in ("admin", "electoral"):
        ward_rows = [
            row
            for row in directory["wards"]
            if row["kind"] == kind and row["id"] not in existing_wards
        ]
        if ward_rows:
            op.bulk_insert(wards, ward_rows)
    office_rows = [row for row in directory["offices"] if row["id"] not in existing_offices]
    if office_rows:
        op.bulk_insert(offices, office_rows)


def downgrade() -> None:
    op.drop_table("issue_civic_tags")
    op.drop_table("civic_offices")
    op.drop_table("civic_wards")
