# postgres-boolean-migration — Fresh PostgreSQL upgrade fails on a Boolean default

Status: Open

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

- `backend/alembic/versions/3e078a4dc3b1_add_is_hidden_flag_count_comments_count_.py`
  — use portable Boolean server defaults.
- `backend/app/features/representatives/models.py` — use a portable server
  default for `is_unclaimed` when creating tables from models.

## Out of scope

Deployment and moving existing data. Schedule this with the PostgreSQL migration.

## Verify command

Run `alembic upgrade head` on empty, disposable SQLite and PostgreSQL databases.
Inspect the Boolean default and verify that a new issue defaults to visible.
Check the remaining migration chain for similar dialect differences.
