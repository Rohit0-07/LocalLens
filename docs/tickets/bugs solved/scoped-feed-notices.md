# scoped-feed-notices — Keep nearby feed items visible in busy wards

Status: Done (merged in PR #14)

## Summary

Bug 14 in [the December bug review](../review-bugs-2026-12-22.md) occurs when
newer distant notices fill the candidate window before the radius filter
runs. Local Talk and Wins use the same pattern. Filter by exact distance in
the query before applying the page size or offset.

## Files to touch

- `backend/app/features/issues/geo.py` — share an exact distance predicate.
- `backend/app/features/wards/service.py` — apply it to Notices and Local Talk.
- `backend/app/features/issues/service.py` — apply it to Wins.
- `backend/app/features/feed/service.py` — request only one page for those types.
- `backend/tests/features/feed/test_feed_cursor.py` — cover busy wards and pagination.

## Out of scope

Changing issue visibility, cursor formats, the schema, or the location policy
for Local Talk posts that lack coordinates.

## Verify command

```sh
cd backend
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q \
  tests/features/feed tests/features/wards tests/features/issues
.venv/bin/ruff check .
.venv/bin/mypy app
```

## Notes

Keep descending timestamp and ID ordering. The coordinate-free feed and
older cursor formats still work. Use the existing spherical distance
calculation with matching SQLite and PostgreSQL expressions.

## Verification results

- The three scoped-feed cases failed before the fix. The full affected suite
  passed afterward with 115 tests on in-memory SQLite.
- All six cursor tests passed on PostgreSQL 18.7 using the same API and
  test cases. The disposable PostgreSQL schema used portable Boolean defaults
  and omitted the unrelated notifications table. Existing bootstrap problems
  are tracked in the [migration ticket](../postgres-boolean-migration.md) and
  [database review](../database-review-2026-12-23.md).
- Ruff and strict mypy passed.
