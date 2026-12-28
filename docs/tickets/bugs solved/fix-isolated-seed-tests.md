# fix-isolated-seed-tests: Isolate media and quorum seed checks

Status: Done (merged in PR #12)

## Summary

The media and quorum seed checks open the development database and depend
on its current rows. Use the suite's in-memory app and seed only the database
fixture used by those checks. Reuse the isolated API client for media requests.

## Files to touch

- `backend/tests/features/media/test_media_seed_and_demo.py` — replace the shared database and use the real database seed routine in the test fixture.

## Out of scope

- Application code, seed content, local data, and changes to filesystem asset expectations.

## Verify command

```sh
cd backend
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q \
  tests/features/media/test_media_seed_and_demo.py -k 'database_seeded_media_and_wins or quorum_votes_and_official_responses_consistency'
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q
```

Both checks failed against empty SQLite before the fix and passed in isolation
with the seeded fixture. All 424 backend tests passed with the default database
pointed at in-memory SQLite. Ruff lint and formatting passed.
