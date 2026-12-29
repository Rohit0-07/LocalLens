"""Store the explicitly selected display name on new comments."""

import sqlalchemy as sa
from alembic import op

revision = "e4b7c19a208d"
down_revision = "a4c65f2daa19"
branch_labels = None
depends_on = None


def upgrade() -> None:
    inspector = sa.inspect(op.get_bind())
    if inspector.has_table("comments"):
        if "author_display_name" not in {
            column["name"] for column in inspector.get_columns("comments")
        }:
            op.add_column(
                "comments", sa.Column("author_display_name", sa.String(120), nullable=True)
            )
        return

    # Earlier migrations assumed that development's create_all() created comments.
    op.create_table(
        "comments",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("issue_id", sa.Integer(), sa.ForeignKey("issues.id"), nullable=False),
        sa.Column("parent_id", sa.String(36), sa.ForeignKey("comments.id")),
        sa.Column("author_id", sa.Integer(), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("anon_id", sa.String(64), nullable=False),
        sa.Column("content", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("author_display_name", sa.String(120), nullable=True),
    )
    op.create_index("ix_comments_issue_id", "comments", ["issue_id"])
    op.create_index("ix_comments_parent_id", "comments", ["parent_id"])
    op.create_index("ix_comments_author_id", "comments", ["author_id"])
    op.create_index("ix_comments_author_id_created_at", "comments", ["author_id", "created_at"])


def downgrade() -> None:
    # Retain the legacy table and its comments on downgrade.
    op.drop_column("comments", "author_display_name")
