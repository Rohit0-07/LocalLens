# Pilot 06 — Keep automatic outbox sync queued during service outages

Status: Ready for review

## Summary

An online network interface can trigger report uploads while the database
or media storage is unavailable. Check readiness before automatic publishing
and retry the check after a delay without spending draft attempts.

## Files to touch

- `backend/app/api/health.py` and `backend/app/core/storage.py` for separate liveness and bounded readiness checks.
- `backend/tests/test_health.py` for dependency outages, recovery and liveness.
- `app/lib/core/network/offline_sync_worker.dart` for the automatic sync gate and retry timer.
- `app/test/core/offline_sync_onboarding_extended_test.dart` for recovery and stale probe coverage.
- This ticket, the pilot review and the archived atomic report creation ticket.

## Out of scope

Manual publish and retry actions, queue persistence, access rules, schema,
deployment settings and live cloud operations. Check bucket reachability
without modifying stored objects or changing bucket permissions.

## Verify command

```sh
(cd backend && media="$(mktemp -d)" && cp ../seed/media/*.jpg "$media/" &&
  LOCALLENS_MEDIA_DIR="$media" LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  .venv/bin/pytest -q tests/test_health.py tests/features/media &&
  .venv/bin/ruff check app/api/health.py app/core/storage.py tests/test_health.py &&
  .venv/bin/mypy app/api/health.py app/core/storage.py)
(cd app && flutter test --no-pub test/core/offline_sync_worker_test.dart test/core/offline_sync_onboarding_extended_test.dart test/features/compose/offline_outbox_media_test.dart &&
  flutter analyze --no-pub lib/core/network/offline_sync_worker.dart test/core/offline_sync_onboarding_extended_test.dart)
graphify update .
```

## Results

Before the fix the readiness URL returned 404 and the worker dispatched a
queued report during a simulated outage. Now `/api/v1/health` only reports
process liveness. `/api/v1/ready` checks the database and media storage with
a three-second deadline. Concurrent callers share unfinished storage I/O.

Automatic sync checks readiness only for an active owner with pending
drafts. After an unsuccessful check it waits 5, 15, then 60 seconds, then
five minutes between checks. Disconnects invalidate outstanding checks.
The backend endpoint must be available before updating clients.

41 backend tests and 41 Flutter tests passed. Ruff and mypy passed. Flutter
analysis reported one existing Material import deprecation in the test file
and passed with `--no-fatal-infos`. Graphify was refreshed.

The database tests used in-memory SQLite. S3 tests simulated HeadBucket
access. This requires bucket metadata access and does not test upload
permissions. No live cloud, PostgreSQL or device checks were run.
