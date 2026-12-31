# Pilot 01 — Bring migrated databases in line with the backend models

Status: Ready for review. Owner requested the schema parity fix.

## Scope

Create the ten tables absent from the migration chain and reconcile existing
tables with the models. Keep the notification API's string user IDs and
align its database foreign key with the integer user primary key. Preserve
existing rows and reject ambiguous or orphaned ownership before conversion.

## Files to touch

- `backend/alembic/env.py` and a new, frozen Alembic revision.
- Revision `d5e4694e6dba` for populated early-schema upgrades.
- `backend/app/features/notifications/{models,router,service,schemas}.py`,
  `backend/seed.py` and affected notification tests.
- `backend/tests/test_alembic_schema_parity.py` for fresh and populated migration checks.
- This ticket and links in the pilot and database reviews.

## Verify command

Run Alembic against empty and populated disposable SQLite and PostgreSQL
databases, then compare model metadata to each upgraded database. Run the
notification, report creation and migration tests. Refresh Graphify.

Reconcile issue columns, the comment index, and media/issue foreign keys.
Repair the older populated upgrade that adds required issue fields. Use
the existing unmapped ward label for legacy rows. This branch includes the
Boolean-default prerequisite because its commit was still pending merge.

## Results

All 23 application model tables are present after a fresh Alembic upgrade.
`alembic check` passed on disposable SQLite and PostgreSQL 18.7. Tests
covered an upgrade from an early revision with an existing report and an
upgrade from the previous head with a legacy notification. SQLite tests
also verified that a populated upgrade preserved comment and media links
and rejected ambiguous or orphaned notification owners before editing data.
The PostgreSQL smoke test exercised sign-in, report creation, feed, and
notifications against the freshly migrated schema.

30 backend tests passed. Ruff and mypy passed. Graphify was refreshed, and
the disposable PostgreSQL server was stopped.

Alembic's structural check used the project's comparison settings, which
leave existing server defaults in place. Reverting this reconciliation
requires a pre-upgrade backup because some databases already contained the
feature tables before the revision. No production backup was used.
