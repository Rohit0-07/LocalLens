# guard-postgres-seed-target · Require an explicit target for destructive PostgreSQL seeds

Status: Verified in the working tree. Owner approved the policy and the technical lead signed off on the fix.

## Summary

The seed command clears tables by default. Even after fixing URL precedence, a developer can still run the command with a PostgreSQL URL inherited from the environment. The owner approved requiring `--db` when clearing a PostgreSQL database. [Related database selection fix](fix-database-url-precedence.md)

## Files to touch

- `backend/seed.py` checks the resolved database dialect before constructing a database connection and documents the requirement in CLI help.
- `backend/tests/test_seed_target.py` tests the CLI entry path with fake settings and a mocked database.

## Implementation plan

1. Reject a PostgreSQL clear when no `--db` was supplied. Use SQLAlchemy URL parsing to recognize the PostgreSQL dialect independently of its driver. Put the guard before constructing `Database` and give a clear error without printing the URL.
2. Cover rejection for each supported PostgreSQL configuration path and verify that `--no-clear`, explicit PostgreSQL targets and local SQLite retain their existing behavior.

## Acceptance criteria

- A default or explicit clear of an implicitly configured PostgreSQL target exits before database construction. An empty `--db` value counts as implicit.
- A named PostgreSQL target, an implicit PostgreSQL `--no-clear` invocation, and the existing SQLite default proceed according to their original clear settings.
- The error explains how to select a target or retain existing rows without disclosing credentials.
- Tests use mock database objects and synthetic URLs. No data is changed.

## Out of scope

- Executing live seed commands, changing credentials, or changing non-seed commands.
- Expanding PostgreSQL schema support or changing what data the seeder inserts.

## Verify command

```sh
cd backend
test_media_dir="$(mktemp -d)"
env DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_MEDIA_DIR="$test_media_dir" uv run pytest -q \
  tests/test_seed_target.py tests/test_database_url_precedence.py tests/test_config_production_guard.py
uv run ruff check seed.py tests/test_seed_target.py
uv run mypy app
```

## Verification and sign-off

The technical lead reviewed the guard and approved advancing after independent verification. GPT-6.2 Sol at medium passed 20 scoped tests, including seven mocked seed CLI cases, Ruff on both changed files, mypy across 64 application source files, and `git diff --check`. The accepted and rejected seed paths were tested without opening a database connection.
