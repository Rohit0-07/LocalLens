"""Schema reflection, drift detection, and auto-default system for LocalLens seed data.

Ensures that when models evolve (e.g. new fields or tables are added), seed data:
1. Automatically populates sensible defaults during seeding so migrations/tests never crash.
2. Emits loud developer warnings/reminders to update seed/data/*.json.
3. Provides CLI tools to audit or auto-update seed JSON files.
"""

from __future__ import annotations

import datetime
import importlib
import inspect
import json
import logging
from pathlib import Path
from typing import Any

from sqlalchemy import Boolean, Date, DateTime, Float, Integer, String, Text
from sqlalchemy.inspection import inspect as sa_inspect

logger = logging.getLogger("locallens.seed_schema")

# Canonical mapping of model name -> seed file name in seed/data/
MODEL_TO_SEED_FILE: dict[str, str] = {
    "User": "users",
    "OtpCode": "otp_codes",
    "Ward": "wards",
    "Issue": "issues",
    "Media": "media",
    "Comment": "comments",
    "Upvote": "upvotes",
    "Notification": "notifications",
    "Flag": "flags",
    "ModerationAudit": "moderation_audits",
    "UserGamification": "gamification",
    "UserBadge": "gamification_badges",
    "RepresentativeProfile": "representatives",
    "OfficialResponse": "official_responses",
    "QuorumVote": "quorum_votes",
    "Win": "wins",
    "LocalTalkPost": "local_talk",
    "Notice": "notices",
}


def get_all_models() -> dict[str, type[Any]]:
    """Discover all SQLAlchemy models defined under app.features."""
    models: dict[str, type[Any]] = {}
    feature_modules = [
        "app.features.auth.models",
        "app.features.gamification.models",
        "app.features.issues.models",
        "app.features.media.models",
        "app.features.notifications.models",
        "app.features.representatives.models",
        "app.features.wards.models",
    ]
    for mod_path in feature_modules:
        try:
            mod = importlib.import_module(mod_path)
            for name, obj in inspect.getmembers(mod, inspect.isclass):
                if hasattr(obj, "__tablename__") and obj.__tablename__:
                    models[name] = obj
        except ImportError as e:
            logger.debug("Could not import %s: %e", mod_path, e)
    return models


def get_column_default(col: Any) -> Any:
    """Derive a sensible default value for a SQLAlchemy column."""
    if col.default is not None:
        arg = col.default.arg
        if callable(arg):
            try:
                return arg()
            except Exception:
                pass
        else:
            return arg

    if col.nullable:
        return None

    col_type = col.type
    if isinstance(col_type, Boolean):
        return False
    elif isinstance(col_type, Integer):
        return 0
    elif isinstance(col_type, Float):
        return 0.0
    elif isinstance(col_type, (String, Text)):
        return ""
    elif isinstance(col_type, DateTime):
        return datetime.datetime.now(datetime.UTC).isoformat()
    elif isinstance(col_type, Date):
        return datetime.date.today().isoformat()
    return None


#: Columns automatically derived or computed by the seeder engine or database triggers
DERIVED_COLUMNS: set[str] = {
    "geohash",
    "anon_id",
    "search_blob",
    "upvotes_count",
    "comments_count",
    "flag_count",
    "confirmations_count",
    "disputes_count",
    "created_at",
    "updated_at",
}

#: Models generated dynamically by seeder from parents or transient tables
GENERATED_MODELS: set[str] = {
    "Win",
    "OtpCode",
    "UpvoteRateLimit",
    "WrongAssignmentReport",
}


def inspect_schema_drift(data_dir: Path) -> dict[str, Any]:
    """Compare discovered SQLAlchemy models against JSON seed data files.

    Returns a report detailing:
    - unseeded_models: newly created models with no seed representation
    - missing_fields: model business columns missing in seed rows
    - extra_fields: seed row keys not present in model columns
    - derived_fields: fields auto-derived/computed by seeder
    """
    models = get_all_models()
    report: dict[str, Any] = {
        "total_models": len(models),
        "unseeded_models": [],
        "missing_fields": {},
        "extra_fields": {},
        "derived_fields": {},
        "synced": True,
    }

    for model_name, model_cls in models.items():
        if model_name in GENERATED_MODELS:
            continue

        seed_name = MODEL_TO_SEED_FILE.get(model_name)
        if not seed_name:
            report["unseeded_models"].append(model_name)
            report["synced"] = False
            continue

        json_path = data_dir / f"{seed_name}.json"
        if not json_path.exists():
            if seed_name == "gamification_badges":
                continue
            report["unseeded_models"].append(f"{model_name} (file {seed_name}.json missing)")
            report["synced"] = False
            continue

        try:
            with json_path.open(encoding="utf-8") as fh:
                rows = json.load(fh)
        except Exception:
            continue

        if not isinstance(rows, list) or not rows:
            continue

        mapper = sa_inspect(model_cls)
        model_cols = {col.key: col for col in mapper.columns}

        # Check for missing fields across rows
        first_row = rows[0]
        missing_business = []
        derived = []
        for k in model_cols:
            if k not in first_row and k != "id":
                if k in DERIVED_COLUMNS:
                    derived.append(k)
                elif not model_cols[k].nullable and model_cols[k].default is None:
                    missing_business.append(k)
                else:
                    # Nullable optional field
                    derived.append(k)

        extra = [k for k in first_row if k not in model_cols]

        if missing_business:
            report["missing_fields"][model_name] = {
                "file": f"{seed_name}.json",
                "missing_columns": missing_business,
            }
            report["synced"] = False

        if derived:
            report["derived_fields"][model_name] = derived

        if extra:
            report["extra_fields"][model_name] = {
                "file": f"{seed_name}.json",
                "extra_keys": extra,
            }

    return report


def apply_seed_defaults_with_reminders(
    model_cls: type[Any],
    row_data: dict[str, Any],
    seed_filename: str = "",
) -> dict[str, Any]:
    """Auto-fill any model columns missing from row_data and emit reminder warnings."""
    mapper = sa_inspect(model_cls)
    filled = dict(row_data)

    for col in mapper.columns:
        col_key = col.key
        if col_key not in filled:
            default_val = get_column_default(col)
            filled[col_key] = default_val
            if not col.nullable and col_key not in DERIVED_COLUMNS:
                logger.warning(
                    "[SEED DRIFT REMINDER] Model '%s' has non-nullable field '%s' which is missing in seed data (%s). "
                    "Auto-populated with default: %r. Please update the seed dataset!",
                    model_cls.__name__,
                    col_key,
                    seed_filename,
                    default_val,
                )

    return filled
