# fix-feed-cross-type-cursor: Preserve mixed feed items at page boundaries

Status: Done (merged in PR #11)

## Summary

Feed IDs are unique within each source table. When an issue, Win, notice,
or local talk post shares the same timestamp and ID, the next feed page
can skip items. Include the type in the pagination key while preserving
the existing display order and accepting older cursors.

## Files to touch

- `backend/app/features/feed/service.py` — order and compare by timestamp, ID and type.
- `backend/app/features/issues/service.py`, `backend/app/features/wards/service.py` — support an inclusive boundary ID where a type sorts after the cursor.
- `app/lib/features/feed/domain/feed_item.dart` — emit the typed cursor.
- `backend/tests/features/feed/test_feed_cursor.py`, `app/test/features/feed/feed_cursor_test.dart` — verify the four-type collision and Flutter cursor generation.

## Out of scope

- Reels pagination, ranking, and database migrations.

## Verify command

```sh
cd backend && .venv/bin/pytest -q tests/features/feed tests/features/issues tests/features/wards
cd ../app && flutter test --no-pub test/features/feed test/features/reels
```

The four-type collision reproduced before the fix. It now returns every
item exactly once at page size one. All 112 targeted backend tests, 80
Flutter tests, Ruff and mypy passed. The backend accepts the older cursor
formats, so deploy the backend before releasing the typed-cursor app.
