# Save reports, civic tags and attachment links in one transaction

Status: Ready for review

## Summary

The report insert commits before the media linker runs. A failure can leave
a visible report with partial attachment state, and retrying after that error
can create a duplicate. Finish database writes and load the response data
before committing report creation.

## Files to touch

- `backend/app/features/issues/service.py` to move the commit to the end of report creation.
- `backend/tests/features/media/test_media_issue_link.py` for an isolated database regression.
- The pilot review, Android backlog and merged AND-15 ticket.

## Out of scope

Attachment access policy, media storage changes, schema changes and replay
after a response is lost following a successful commit. The latter requires
a separate idempotency contract.

## Verify command

```sh
cd backend
report_test_media="$(mktemp -d /tmp/locallens-atomic-media.XXXXXX)"
LOCALLENS_MEDIA_DIR="$report_test_media" LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  .venv/bin/pytest -q tests/features/media/test_media_issue_link.py tests/features/issues tests/features/civic tests/features/feed
.venv/bin/ruff check app/features/issues/service.py tests/features/media/test_media_issue_link.py
.venv/bin/mypy app/features/issues/service.py
```

## Results

Both injected failures originally left a report in the database. The
regression now verifies that a failed request leaves the upload unlinked
and saves no issue. A subsequent successful request saves one report and
links the original upload.

125 tests passed with in-memory SQLite and isolated local media storage.
Ruff and mypy passed. Graphify was refreshed. A live PostgreSQL instance
was outside this verification run.
