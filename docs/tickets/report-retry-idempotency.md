# Pilot 05 follow-up — Make report creation safe to retry

Status: Ready for review. Owner approved the schema change.

## Summary

The report and its attachments now commit together. If the phone misses the
success response, retrying a text report can create a second report. A retry
with photos can fail because the original submission already linked them.
Identify retries with a durable key scoped to the report author.

## Files to touch

- This ticket, the pilot review and the archived media visibility ticket.
- `backend/app/features/issues/{models,schemas,service}.py` and a new Alembic revision.
- `backend/tests/features/issues/test_report_retry.py` for replay and concurrency.
- `app/lib/features/compose/{data/offline_outbox_queue,presentation/compose_providers}.dart`
  and `app/lib/features/feed/{domain/feed_repository,data/feed_api}.dart`.
- Flutter test implementations of `FeedRepository.createIssue` and compose and
  outbox regression tests.

## Out of scope

PostgreSQL migration rollout, production data changes and deployment.

## Verify command

Run the backend issue and media suites in isolated SQLite, test Alembic
upgrade and downgrade, and run Ruff and mypy. Run Flutter tests for compose,
offline sync, feed and reels. Refresh Graphify.

## Acceptance checks

Simulate a lost success response and retry with the original draft key.
Verify one saved report and one set of attachment links. Cover queued and
direct submissions, concurrent retries, keys scoped to different accounts,
and a replay after the original report is hidden or deleted.

## Results

The first accepted submission wins for a given author and draft key. Replays
return the original report without applying subsequent payload edits. The
database enforces uniqueness and the API rejects replays of hidden reports
without creating a replacement. Flutter saves the draft key before publishing
and preserves uploaded photos on a network failure when queuing the retry.
An app crash before the outbox write can require uploading the photo again.

150 backend tests passed, including file-backed SQLite concurrency. The
SQLite migration passed upgrade, downgrade and re-upgrade. Ruff and mypy
passed. The broader Flutter run passed 183 tests. The final compose and
offline suite passed 86 tests after preserving legacy queue behavior.
Flutter analysis reported only existing SDK deprecations. Graphify was
refreshed. Live PostgreSQL and physical device verification remain pending.
