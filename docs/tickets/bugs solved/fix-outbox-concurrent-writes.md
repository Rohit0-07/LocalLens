# fix-outbox-concurrent-writes · Keep changes made during sync

Status: Done. Technical lead signed off after independent verification on the topic branch.

## Summary

An outbox flush used to replace stored queue and retry state with a snapshot it held during network calls. This could lose a new report or restore one the user already removed. Flushing from two queue instances for the same account could also dispatch the same report twice. See [bug 06](../review-bugs-2026-12-22.md).

## Files to touch

- `app/lib/features/compose/data/offline_outbox_queue.dart` coordinates flushes and storage updates per account and API origin.
- `app/lib/features/outbox/presentation/outbox_screen.dart` targets the report on the rendered card when removing it.
- `app/test/features/compose/offline_outbox_media_test.dart` covers paused uploads, queue edits, and a refreshed queue for the same account.

## Implementation plan

1. Serialize short storage updates and separately serialize flushes across instances for the same stored account and origin. Keep network awaits outside the storage sequence.
2. Merge each flush outcome into current state by stable draft ID. Skip removed reports before subsequent network calls and keep writes for unrelated reports. Bind deletion to the item the user selected.
3. Verify enqueue, deletion, and failure while sync is paused, including after reopening the queue.

## Acceptance criteria

- Users can enqueue and remove pending reports while another report is uploading. New entries survive a successful or failed flush. Removed entries and their retry state stay removed.
- Removing a draft before its issue request is sent prevents that request. A request already sent can finish. Its completion cannot recreate local state for the removed draft.
- A report re-enqueued with an ID still held by a flush gets a fresh ID. The old flush cannot remove or update the new entry.
- If sync repairs a legacy draft ID after the card renders, deleting that card still targets the original report.
- Two queue instances over the same store, account, and origin cannot concurrently flush the same draft. A different account's storage and network work stay separate.
- The fix preserves existing retry behavior, stable IDs, and account-switch protections.

## Out of scope

- Changes to retryable HTTP errors, migration of unowned device-wide drafts, or undoing requests already sent.
- Server-side idempotency, schema changes, load testing, and deployment.

## Verify command

```sh
cd app
../.tooling/flutterw analyze --no-pub
../.tooling/flutterw test --no-pub test/features/compose test/core
```

## Verification and sign-off

The initial implementation passed 127 independent compose and core tests. The tester found a case where background sync could repair a legacy ID after its card rendered. The final amendment tracks the repaired row for that card, including when two legacy reports had matching contents.

The final topic branch passed all 129 scoped tests, including both new legacy-card regressions, and Flutter analysis found no issues. The tests verify that a stale card can delete its own repaired report before issue dispatch and cannot delete another report with identical contents.
