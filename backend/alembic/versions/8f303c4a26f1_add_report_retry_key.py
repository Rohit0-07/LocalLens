"""Add an optional author-scoped key for report creation retries."""

import sqlalchemy as sa
from alembic import op

revision = "8f303c4a26f1"
down_revision = "992b2a459f56"
branch_labels = None
depends_on = None


def upgrade() -> None:
    inspector = sa.inspect(op.get_bind())
    if "client_draft_id" not in {column["name"] for column in inspector.get_columns("issues")}:
        op.add_column("issues", sa.Column("client_draft_id", sa.String(64), nullable=True))
    if "uq_issues_reporter_draft" not in {
        index["name"] for index in inspector.get_indexes("issues")
    }:
        op.create_index(
            "uq_issues_reporter_draft", "issues", ["reporter_id", "client_draft_id"], unique=True
        )


def downgrade() -> None:
    op.drop_index("uq_issues_reporter_draft", table_name="issues")
    op.drop_column("issues", "client_draft_id")
