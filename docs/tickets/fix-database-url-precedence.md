# fix-database-url-precedence · Honor an explicitly selected database

Status: Verified in the working tree. Technical lead approved the database URL precedence fix.

## Summary

The current settings loader lets the bare `DATABASE_URL` override an explicit SQLite URL. That can redirect tests and seed operations to a different database. Restore the documented precedence and test it without opening a connection. See [bug 03](review-bugs-2026-12-22.md).

## Files to touch

- `backend/app/core/config.py` makes the bare alias a fallback for an absent database URL.
- `backend/tests/test_database_url_precedence.py` covers constructor, prefixed configuration, alias and default precedence using dummy settings.

## Implementation plan

1. Fix fallback selection in `config.py`. Preserve URL normalization and support for deployments configured with the unprefixed alias alone.
2. Add regression cases in `test_database_url_precedence.py`. Disable dotenv input and use dummy values so the tests never access an existing database.

## Acceptance criteria

- Constructor input wins over both environment variables. `LOCALLENS_DATABASE_URL` wins over bare `DATABASE_URL`, including when the selected URL is SQLite and the fallback is PostgreSQL.
- The unprefixed alias still works when it is the sole configuration. With all three sources absent, the settings loader still supplies the local SQLite default.
- Existing PostgreSQL driver and SQLite URL normalization still apply.
- A configured URL must be valid. A present but blank selection no longer falls back silently.

## Out of scope

- Running a seed, migration or connection against shared data.
- PostgreSQL schema and migration parity. This ticket only fixes database selection.
- The owner approved requiring an explicit target for seeds that clear PostgreSQL tables. That policy is tracked in [the seed guard ticket](guard-postgres-seed-target.md).

## Verify command

```sh
cd backend
env DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  uv run pytest -q tests/test_database_url_precedence.py tests/test_config_production_guard.py
uv run ruff check app/core/config.py tests/test_database_url_precedence.py
uv run mypy app
```

## Verification and sign-off

The technical lead found no blockers and approved the fix subject to independent verification. GPT-6.2 Sol at medium passed 13 settings tests, Ruff on the two scoped files, and mypy on 64 source files. The tests used dummy URLs and did not construct a database connection.
