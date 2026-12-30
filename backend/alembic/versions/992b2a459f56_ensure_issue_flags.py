"""Ensure issue flags exist and preserve reports created by development databases."""

import sqlalchemy as sa
from alembic import op

revision = "992b2a459f56"
down_revision = "e4b7c19a208d"
branch_labels = None
depends_on = None

_IDENTITIES = {"reporter_id": "uq_flags_issue_reporter", "anon_id": "uq_flags_issue_anon"}
_INDEXED = ("issue_id", "reporter_id", "anon_id", "category")


def upgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if not inspector.has_table("flags"):
        op.create_table(
            "flags",
            sa.Column("id", sa.Integer(), primary_key=True, autoincrement=True),
            sa.Column(
                "issue_id",
                sa.Integer(),
                sa.ForeignKey("issues.id", ondelete="CASCADE"),
                nullable=False,
            ),
            sa.Column("reporter_id", sa.Integer(), sa.ForeignKey("users.id", ondelete="SET NULL")),
            sa.Column("anon_id", sa.String(64)),
            sa.Column("category", sa.String(32), nullable=False),
            sa.Column("details", sa.String(500)),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                server_default=sa.func.now(),
                nullable=False,
            ),
            *(sa.UniqueConstraint("issue_id", key, name=name) for key, name in _IDENTITIES.items()),
        )
        for column in _INDEXED:
            op.create_index(f"ix_flags_{column}", "flags", [column])
        return

    columns = {column["name"] for column in inspector.get_columns("flags")}
    if not {"id", "details", "created_at", *_INDEXED} <= columns:
        raise RuntimeError("Incompatible flags table. Review its columns before upgrading.")

    indexes = inspector.get_indexes("flags")
    constraints = inspector.get_unique_constraints("flags")
    unique_pairs = {frozenset(c["column_names"]) for c in constraints}
    unique_pairs.update(
        frozenset(i["column_names"])
        for i in indexes
        if i["unique"] and not any(k.endswith("_where") for k in i.get("dialect_options", {}))
    )
    names = {item["name"] for item in [*indexes, *constraints]}
    missing = []
    # Complete every check before SQLite performs any DDL.
    for column, name in _IDENTITIES.items():
        if frozenset(("issue_id", column)) in unique_pairs:
            continue
        if name in names:
            raise RuntimeError(f"Conflicting flags index {name}. Review it before upgrading.")
        conflict = bind.scalar(
            sa.text(
                f"SELECT 1 FROM flags WHERE {column} IS NOT NULL "
                f"GROUP BY issue_id, {column} HAVING COUNT(*) > 1 LIMIT 1"
            )
        )
        if conflict:
            raise RuntimeError(
                f"Found duplicate flags by {column}. Review reports before upgrading."
            )
        missing.append((name, column))

    for name, column in missing:
        # An equivalent unique index avoids rebuilding a populated SQLite table.
        if bind.dialect.name == "sqlite":
            op.create_index(name, "flags", ["issue_id", column], unique=True)
        else:
            op.create_unique_constraint(name, "flags", ["issue_id", column])
    for column in _INDEXED:
        name = f"ix_flags_{column}"
        if name not in names:
            op.create_index(name, "flags", [column])


def downgrade() -> None:
    # There is no safe way to distinguish pre-existing tables and constraints.
    # Keep historical reports and their uniqueness guarantees.
    pass
