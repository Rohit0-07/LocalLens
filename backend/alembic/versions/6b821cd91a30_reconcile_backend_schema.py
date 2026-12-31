"""Reconcile migrations with the backend schema without replacing existing rows."""

import sqlalchemy as sa
from alembic import op

revision = "6b821cd91a30"
down_revision = "8f303c4a26f1"
branch_labels = None
depends_on = None


def _ensure_index(table, index, columns, *, unique):
    if index not in {item["name"] for item in sa.inspect(op.get_bind()).get_indexes(table)}:
        op.create_index(index, table, columns, unique=unique)


def _has_fk(inspector, table, column, target):
    return any(
        fk["constrained_columns"] == [column]
        and fk["referred_table"] == target
        and fk["referred_columns"] == ["id"]
        for fk in inspector.get_foreign_keys(table)
    )


def _preflight(existing, issue_columns):
    bind = op.get_bind()
    if "notifications" in existing and bind.scalar(
        sa.text(
            "SELECT 1 FROM notifications n LEFT JOIN users u "
            "ON CAST(u.id AS TEXT) = CAST(n.user_id AS TEXT) WHERE u.id IS NULL LIMIT 1"
        )
    ):
        raise RuntimeError("Notification ownership requires review before schema reconciliation.")
    if bind.scalar(
        sa.text(
            "SELECT 1 FROM media m LEFT JOIN issues i ON i.id = m.issue_id "
            "WHERE m.issue_id IS NOT NULL AND i.id IS NULL LIMIT 1"
        )
    ):
        raise RuntimeError("Media contain orphaned issue links. Review them before migrating.")
    if "assigned_representative_id" in issue_columns:
        if "representative_profiles" not in existing:
            invalid_assignment = bind.scalar(
                sa.text("SELECT 1 FROM issues WHERE assigned_representative_id IS NOT NULL LIMIT 1")
            )
        else:
            invalid_assignment = bind.scalar(
                sa.text(
                    "SELECT 1 FROM issues i LEFT JOIN representative_profiles r "
                    "ON r.id = i.assigned_representative_id "
                    "WHERE i.assigned_representative_id IS NOT NULL AND r.id IS NULL LIMIT 1"
                )
            )
        if invalid_assignment:
            raise RuntimeError("Issues contain orphaned representative assignments.")


def upgrade() -> None:
    inspector = sa.inspect(op.get_bind())
    existing = set(inspector.get_table_names())
    issue_columns = {column["name"]: column for column in inspector.get_columns("issues")}
    _preflight(existing, issue_columns)

    if "notices" not in existing:
        op.create_table(
            "notices",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("title", sa.String(length=255), nullable=False),
            sa.Column("description", sa.String(length=2000), nullable=False),
            sa.Column("official_header", sa.String(length=255), nullable=False),
            sa.Column("valid_until", sa.DateTime(), nullable=True),
            sa.Column("ward", sa.String(length=64), nullable=False),
            sa.Column("latitude", sa.Float(), nullable=False),
            sa.Column("longitude", sa.Float(), nullable=False),
            sa.Column("geohash", sa.String(length=12), nullable=True),
            sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index("notices", op.f("ix_notices_created_at"), ["created_at"], unique=False)
    _ensure_index("notices", op.f("ix_notices_geohash"), ["geohash"], unique=False)

    if "local_talk_posts" not in existing:
        op.create_table(
            "local_talk_posts",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("ward_slug", sa.String(length=255), nullable=False),
            sa.Column("author_id", sa.Integer(), nullable=False),
            sa.Column("author_name", sa.String(length=100), nullable=False),
            sa.Column("title", sa.String(length=255), nullable=False),
            sa.Column("body", sa.String(length=2000), nullable=False),
            sa.Column("topic", sa.String(length=64), nullable=False),
            sa.Column("replies_count", sa.Integer(), nullable=False),
            sa.Column("latitude", sa.Float(), nullable=True),
            sa.Column("longitude", sa.Float(), nullable=True),
            sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
            sa.ForeignKeyConstraint(
                ["author_id"],
                ["users.id"],
            ),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index(
        "local_talk_posts", op.f("ix_local_talk_posts_author_id"), ["author_id"], unique=False
    )
    _ensure_index(
        "local_talk_posts", op.f("ix_local_talk_posts_created_at"), ["created_at"], unique=False
    )
    _ensure_index(
        "local_talk_posts", op.f("ix_local_talk_posts_ward_slug"), ["ward_slug"], unique=False
    )

    if "notifications" not in existing:
        op.create_table(
            "notifications",
            sa.Column("id", sa.String(length=36), nullable=False),
            sa.Column("user_id", sa.Integer(), nullable=False),
            sa.Column("title", sa.String(length=255), nullable=False),
            sa.Column("body", sa.Text(), nullable=False),
            sa.Column("type", sa.String(length=64), nullable=False),
            sa.Column("reference_id", sa.String(length=255), nullable=True),
            sa.Column("is_read", sa.Boolean(), nullable=False),
            sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
            sa.ForeignKeyConstraint(
                ["user_id"],
                ["users.id"],
            ),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index(
        "notifications", op.f("ix_notifications_created_at"), ["created_at"], unique=False
    )
    _ensure_index("notifications", op.f("ix_notifications_type"), ["type"], unique=False)
    _ensure_index("notifications", op.f("ix_notifications_user_id"), ["user_id"], unique=False)
    _ensure_index(
        "notifications", "ix_notifications_user_id_is_read", ["user_id", "is_read"], unique=False
    )

    if "representative_profiles" not in existing:
        op.create_table(
            "representative_profiles",
            sa.Column("id", sa.String(length=255), nullable=False),
            sa.Column("user_id", sa.Integer(), nullable=False),
            sa.Column("official_name", sa.String(length=255), nullable=False),
            sa.Column("title", sa.String(length=255), nullable=False),
            sa.Column("ward", sa.String(length=255), nullable=False),
            sa.Column(
                "department", sa.String(length=64), server_default=sa.text("'all'"), nullable=True
            ),
            sa.Column("is_unclaimed", sa.Boolean(), server_default=sa.false(), nullable=False),
            sa.Column("contact_email", sa.String(length=255), nullable=True),
            sa.Column("contact_phone", sa.String(length=50), nullable=True),
            sa.Column("verified_at", sa.DateTime(), nullable=False),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index(
        "representative_profiles", op.f("ix_representative_profiles_id"), ["id"], unique=False
    )
    _ensure_index(
        "representative_profiles",
        op.f("ix_representative_profiles_user_id"),
        ["user_id"],
        unique=True,
    )
    _ensure_index(
        "representative_profiles", op.f("ix_representative_profiles_ward"), ["ward"], unique=False
    )

    if "user_badges" not in existing:
        op.create_table(
            "user_badges",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("user_id", sa.Integer(), nullable=False),
            sa.Column("badge_id", sa.String(length=50), nullable=False),
            sa.Column(
                "unlocked_at",
                sa.DateTime(timezone=True),
                server_default=sa.func.now(),
                nullable=False,
            ),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
            sa.UniqueConstraint("user_id", "badge_id", name="uq_user_badge"),
        )
    _ensure_index("user_badges", op.f("ix_user_badges_user_id"), ["user_id"], unique=False)

    if "user_gamifications" not in existing:
        op.create_table(
            "user_gamifications",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("user_id", sa.Integer(), nullable=False),
            sa.Column("streak_days", sa.Integer(), nullable=False),
            sa.Column("last_streak_date", sa.Date(), nullable=True),
            sa.Column("impact_score", sa.Integer(), server_default="0", nullable=False),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                server_default=sa.func.now(),
                nullable=False,
            ),
            sa.Column(
                "updated_at",
                sa.DateTime(timezone=True),
                server_default=sa.func.now(),
                nullable=False,
            ),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index(
        "user_gamifications", op.f("ix_user_gamifications_user_id"), ["user_id"], unique=True
    )

    if "moderation_audits" not in existing:
        op.create_table(
            "moderation_audits",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("issue_id", sa.Integer(), nullable=False),
            sa.Column("action", sa.String(length=32), nullable=False),
            sa.Column("reason", sa.String(length=500), nullable=True),
            sa.Column("moderated_by", sa.Integer(), nullable=False),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                server_default=sa.func.now(),
                nullable=False,
            ),
            sa.ForeignKeyConstraint(["issue_id"], ["issues.id"], ondelete="CASCADE"),
            sa.ForeignKeyConstraint(["moderated_by"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index(
        "moderation_audits", op.f("ix_moderation_audits_issue_id"), ["issue_id"], unique=False
    )
    _ensure_index(
        "moderation_audits",
        op.f("ix_moderation_audits_moderated_by"),
        ["moderated_by"],
        unique=False,
    )

    if "official_responses" not in existing:
        op.create_table(
            "official_responses",
            sa.Column("id", sa.String(length=255), nullable=False),
            sa.Column("issue_id", sa.Integer(), nullable=False),
            sa.Column("representative_id", sa.String(length=255), nullable=False),
            sa.Column("message", sa.String(length=1000), nullable=False),
            sa.Column("estimated_resolution_days", sa.Integer(), nullable=True),
            sa.Column("status_update", sa.String(length=50), nullable=True),
            sa.Column("created_at", sa.DateTime(), nullable=False),
            sa.ForeignKeyConstraint(["issue_id"], ["issues.id"], ondelete="CASCADE"),
            sa.ForeignKeyConstraint(
                ["representative_id"], ["representative_profiles.id"], ondelete="CASCADE"
            ),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index("official_responses", op.f("ix_official_responses_id"), ["id"], unique=False)
    _ensure_index(
        "official_responses", op.f("ix_official_responses_issue_id"), ["issue_id"], unique=False
    )
    _ensure_index(
        "official_responses",
        op.f("ix_official_responses_representative_id"),
        ["representative_id"],
        unique=False,
    )

    if "wins" not in existing:
        op.create_table(
            "wins",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("issue_id", sa.Integer(), nullable=False),
            sa.Column("title", sa.String(length=255), nullable=False),
            sa.Column("description", sa.Text(), nullable=False),
            sa.Column("category", sa.String(length=64), nullable=False),
            sa.Column("ward", sa.String(length=64), nullable=False),
            sa.Column("latitude", sa.Float(), nullable=False),
            sa.Column("longitude", sa.Float(), nullable=False),
            sa.Column("geohash", sa.String(length=12), nullable=True),
            sa.Column("before_image_url", sa.String(length=500), nullable=True),
            sa.Column("after_image_url", sa.String(length=500), nullable=True),
            sa.Column("contributor_credits", sa.Text(), nullable=True),
            sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
            sa.ForeignKeyConstraint(["issue_id"], ["issues.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index("wins", op.f("ix_wins_created_at"), ["created_at"], unique=False)
    _ensure_index("wins", op.f("ix_wins_geohash"), ["geohash"], unique=False)
    _ensure_index("wins", op.f("ix_wins_issue_id"), ["issue_id"], unique=False)

    if "wrong_assignment_reports" not in existing:
        op.create_table(
            "wrong_assignment_reports",
            sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
            sa.Column("issue_id", sa.Integer(), nullable=False),
            sa.Column("user_id", sa.Integer(), nullable=True),
            sa.Column("suggested_ward", sa.String(length=255), nullable=True),
            sa.Column("suggested_category", sa.String(length=64), nullable=True),
            sa.Column("reason", sa.String(length=500), nullable=False),
            sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
            sa.ForeignKeyConstraint(["issue_id"], ["issues.id"], ondelete="CASCADE"),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="SET NULL"),
            sa.PrimaryKeyConstraint("id"),
        )
    _ensure_index(
        "wrong_assignment_reports",
        op.f("ix_wrong_assignment_reports_issue_id"),
        ["issue_id"],
        unique=False,
    )
    _ensure_index(
        "wrong_assignment_reports",
        op.f("ix_wrong_assignment_reports_user_id"),
        ["user_id"],
        unique=False,
    )

    if "notifications" in existing:
        column = next(c for c in inspector.get_columns("notifications") if c["name"] == "user_id")
        with op.batch_alter_table("notifications") as batch:
            if not isinstance(column["type"], sa.Integer):
                batch.alter_column(
                    "user_id",
                    existing_type=column["type"],
                    type_=sa.Integer(),
                    existing_nullable=False,
                    postgresql_using="user_id::integer",
                )
            if not _has_fk(inspector, "notifications", "user_id", "users"):
                batch.create_foreign_key(
                    "fk_notifications_user_id_users", "users", ["user_id"], ["id"]
                )

    with op.batch_alter_table("issues") as batch:
        for name, length in (
            ("assigned_representative_id", 255),
            ("resolved_by", 100),
            ("resolution_type", 32),
        ):
            if name not in issue_columns:
                batch.add_column(sa.Column(name, sa.String(length), nullable=True))
        if not issue_columns["reporter_id"]["nullable"]:
            batch.alter_column("reporter_id", existing_type=sa.Integer(), nullable=True)
        if not _has_fk(
            inspector, "issues", "assigned_representative_id", "representative_profiles"
        ):
            batch.create_foreign_key(
                "fk_issues_assigned_representative_id",
                "representative_profiles",
                ["assigned_representative_id"],
                ["id"],
                ondelete="SET NULL",
            )
    _ensure_index(
        "issues",
        "ix_issues_assigned_representative_id",
        ["assigned_representative_id"],
        unique=False,
    )
    _ensure_index("comments", "ix_comments_created_at", ["created_at"], unique=False)

    if not _has_fk(inspector, "media", "issue_id", "issues"):
        with op.batch_alter_table("media") as batch:
            batch.create_foreign_key("fk_media_issue_id_issues", "issues", ["issue_id"], ["id"])


def downgrade() -> None:
    raise RuntimeError(
        "Restore a verified pre-upgrade backup to revert this data-preserving revision."
    )
