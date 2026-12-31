# Pilot 04 — Check attachment ownership when creating reports

Status: Ready for review

## Summary

Report creation matches uploads by original or thumbnail URL alone. The
authenticated author is available even for publicly anonymous reports.
Keep attachment validation and linking in the report transaction so a
rejected attachment leaves the entire submission unchanged.

## Files to touch

- `backend/app/features/issues/service.py` for attachment validation and linking.
- `backend/app/features/media/service.py` to serialize attachment and deletion decisions.
- `backend/tests/features/media/test_media_issue_link.py` for API regressions.
- `backend/tests/conftest.py`, `backend/tests/features/issues/test_upvote_and_media_expansion.py`,
  `backend/tests/features/auth/test_user_public_profile_and_my_issues.py` and
  `backend/tests/features/feed/test_feed_covers.py` for owned uploads and historical fixtures.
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
.venv/bin/ruff check app/features/{issues,media}/service.py tests/conftest.py tests/features/{media/test_media_issue_link,issues/test_upvote_and_media_expansion,auth/test_user_public_profile_and_my_issues,feed/test_feed_covers}.py
.venv/bin/mypy app/features/{issues,media}/service.py
```

## Owner decision

Owner approved on 2026-12-31. All new reports, including anonymous reports,
may use only the authenticated author's unused, undeleted uploads. Apply
the same rule to `media_urls`, `media_url` and `video_url`. Reject unregistered
external URLs. Existing reports and seed data remain unchanged.

## Baseline

26 tests covering linking, deletion, feed covers, issue media fields and
profile reports passed on isolated SQLite. The compose and offline paths
both submit the upload response URL. The [database review](database-review-2026-12-23.md)
also notes mismatched owners in historical fixtures. Leave those records
unchanged and keep any backfill separate.

## Results

Seven regression cases returned 201 before the fix. New submissions now
return a generic 422 for unavailable or ambiguous attachments and roll back
the entire report. Tests cover original and thumbnail URLs, mixed lists,
anonymous authors, both legacy fields and historical feed records.

206 tests passed using in-memory SQLite with 18 existing datetime warnings.
Ruff and mypy passed. Graphify was refreshed. In a separate file-backed
SQLite check, concurrent submissions referencing one original and its
thumbnail produced one saved report and one rejection. PostgreSQL row
locking still needs live verification during the migration work.
