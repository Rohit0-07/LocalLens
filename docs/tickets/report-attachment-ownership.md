# Pilot 04 — Check attachment ownership when creating reports

Status: Awaiting owner decision

## Summary

Report creation matches uploads by original or thumbnail URL alone. The
authenticated author is available even for publicly anonymous reports.
Keep attachment validation and linking in the report transaction so a
rejected attachment leaves the entire submission unchanged.

## Files to touch

- `backend/app/features/issues/service.py` for attachment validation and linking.
- `backend/tests/features/media/test_media_issue_link.py` for API regressions.
- This ticket, the pilot review and the archived outbox readiness ticket.

## Out of scope

Media retrieval, bucket policy, schema changes, historical report edits,
data cleanup, deployment and the PostgreSQL migration.

## Verify command

```sh
cd backend
media="$(mktemp -d)" && cp ../seed/media/*.jpg "$media/" &&
LOCALLENS_MEDIA_DIR="$media" LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  .venv/bin/pytest -q tests/features/media tests/features/issues tests/features/feed tests/features/auth
.venv/bin/ruff check app/features/issues/service.py tests/features/media/test_media_issue_link.py
.venv/bin/mypy app/features/issues/service.py
```

## Owner decision

Pending confirmation of which URLs new reports may accept, including
the legacy `media_url` and `video_url` fields. Existing API tests exercise
external URLs while the mobile outbox submits server upload URLs.

## Baseline

26 tests covering linking, deletion, feed covers, issue media fields and
profile reports passed on isolated SQLite. The compose and offline paths
both submit the upload response URL. The [database review](database-review-2026-12-23.md)
also notes mismatched owners in historical fixtures. Leave those records
unchanged and keep any backfill separate.
