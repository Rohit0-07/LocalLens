# fix-outbox-draft-ids · Give each pending report a stable unique ID

Status: Done. Technical lead signed off after independent verification.

## Summary

A new compose draft starts with an empty ID. The outbox uses that ID to store cached uploads and count retries. Two pending reports with the same ID can share the same photo or retry budget. See [bug 05](../review-bugs-2026-12-22.md).

## Files to touch

- `app/lib/features/compose/data/offline_outbox_queue.dart` assigns an unused ID before storing a new draft or its uploaded-media cache and repairs ambiguous IDs in the existing account-scoped queue before dispatch.
- `app/test/features/compose/offline_outbox_media_test.dart` covers distinct reports, failed publication, and restoring the queue from stored state.

## Implementation plan

1. Preserve existing unique IDs. Allocate a fresh ID for blank or occupied IDs when enqueueing, and use it for both the queued report and any already uploaded photos. Reserve IDs held by the queue, attempt counts, or uploads, including orphaned cache entries.
2. Repair every blank or duplicate entry in an old queue before dispatch or deletion. Persist replacement IDs before using them. Preserve local media, and retire ambiguous retry counts and uploaded URLs without deleting remote files.
3. Verify unique ownership of photos and retry counts across a failed publish and restart.

## Acceptance criteria

- Two never-saved reports with different photos get distinct IDs, and retrying one cannot reuse the other's photos or attempt count.
- Reports and their assigned IDs survive creating a new queue instance from the same stored state.
- For an already persisted blank or duplicate ID, preserve each remaining report and its local photos, even if another colliding item is removed first. Reset ambiguous counters and upload references without deleting remote files. Keep state for valid unique IDs.
- Legacy device-wide storage stays outside the account-scoped queue.

## Out of scope

- Same-account concurrent queue writes, changes to which responses should retry, or remote cleanup of unlinked uploads.
- Media ownership, server-side schema, PostgreSQL migrations and load testing.

## Verify command

```sh
cd app
../.tooling/flutterw analyze --no-pub
../.tooling/flutterw test --no-pub test/features/compose test/core
```

## Verification and sign-off

Independent Flutter analysis found no issues, all 121 compose and core tests passed, and `git diff --check` passed. The four new cases cover separate media and retry state after restart, reserved IDs and preserved pre-uploaded media, and repair before dispatch or deletion. The focused outbox suite also passed all 11 tests. Concurrent writes by the same account remain tracked under bug 06.
