# postgres-boolean-migration — Fresh PostgreSQL upgrade fails on a Boolean default

Status: Ready for review

Priority: P0 for PostgreSQL deployment

## Summary

On an empty PostgreSQL 18.7 database, `alembic upgrade head` stops at
revision `3e078a4dc3b1`. PostgreSQL rejects the integer default in
`ALTER TABLE issues ADD COLUMN is_hidden BOOLEAN DEFAULT 0 NOT NULL`.
The SQLite upgrade accepts it. A fresh PostgreSQL deployment cannot reach
the current schema through the migration chain.

The SQLAlchemy model schema has the same problem when it creates
`representative_profiles.is_unclaimed` with `BOOLEAN DEFAULT 0`.
The [database review](database-review-2026-12-23.md) also tracks the
incompatible notification user foreign key, which was reproduced on 18.7.

## Files to touch

- Alembic revisions `3e078a4dc3b1` and `3dded8bbe33a` for Boolean defaults.
- `backend/app/features/{auth,representatives}/models.py` for matching model defaults.
- `backend/tests/test_boolean_defaults.py` for SQL generation checks.
- This ticket, the archived quorum ticket and its link in `FIX_NEED.md`.

## Out of scope

Schema parity, notification identity types, moving data, and deployment.

## Verify command

Run `.venv/bin/pytest -q tests/test_boolean_defaults.py` from `backend`.
Run `.venv/bin/alembic upgrade head` against empty disposable SQLite and
PostgreSQL databases. Insert rows while omitting the affected Boolean
columns and verify the defaults. Record any failure at a later revision.

## Results

Disposable PostgreSQL 18.7 reproduced the failure before the fix.
Fresh PostgreSQL and SQLite databases now reach Alembic head. Inserts into
both migrated schemas confirmed that issues default to visible, users
default to verified and non-admin, and users default to unbanned. An isolated
model-table check on both engines confirmed that representative profiles
default to claimed. The PostgreSQL instance was stopped after verification.

69 backend tests passed. Ruff and mypy passed. Graphify was refreshed.

Both migrated databases still lack ten tables present in the models.
See pilot finding 01 for the schema parity work that remains before deployment.
