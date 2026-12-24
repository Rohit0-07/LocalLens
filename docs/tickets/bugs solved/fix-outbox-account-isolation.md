# fix-outbox-account-isolation · Keep pending reports with their authors

Status: Done. Technical lead approved the implementation after independent verification.

## Summary

Offline reports, retry counts, and cached uploads currently share device-wide storage. A new session can see or publish the previous account's work. Scope the outbox to the signed-in account and configured API origin. See [bug 04](../review-bugs-2026-12-22.md).

## Files to touch

- `app/lib/features/compose/data/offline_outbox_queue.dart` scopes stored state and checks the captured session between network operations.
- `app/lib/features/compose/presentation/compose_providers.dart` binds the outbox to the active session and API origin and captures ownership at the start of submission.
- `app/lib/features/compose/presentation/compose_screen.dart` preserves that session boundary across the asynchronous duplicate check and confirmation dialog.
- `app/lib/features/outbox/presentation/outbox_screen.dart` binds callbacks to the queue that supplied the rendered items.
- `app/lib/core/network/offline_sync_worker.dart` suppresses an old account's completion notification after a session change.
- `app/lib/core/storage/local_store.dart` updates or clears the saved token and account together.
- `app/lib/core/network/api_client.dart` captures the active token when dispatch begins and ignores unauthorized responses from superseded credentials.
- `app/pubspec.yaml` and `app/pubspec.lock` declare the already locked `crypto` package directly so account and origin keys fit Hive's key length limit.
- `app/test/features/compose/offline_outbox_media_test.dart`, `app/test/features/compose/compose_outbox_fuzz_shield_test.dart`, `app/test/features/compose/compose_publish_metadata_test.dart`, and `app/test/core/offline_sync_onboarding_extended_test.dart` cover owner isolation, interrupted retries and existing authenticated flows.
- `app/test/core/api_client_session_test.dart` covers dispatch and late unauthorized responses against a local test server or adapter.

## Implementation plan

1. Give each authenticated account and API origin its own queue, attempt and upload keys. Keep tokens out of storage keys and leave the unowned legacy queue untouched.
2. Capture ownership and credentials before any asynchronous work. Guard uploads, publish, and upload cleanup across session changes. Preserve interrupted drafts for their original owner and retire confirmed submissions in that owner's queue.
3. Verify account changes during network requests, UI and worker behavior, and compatibility with existing authenticated outbox flows.

## Acceptance criteria

- The second account sees and syncs only its own drafts. The original account can recover its drafts when it returns. The same user ID on another API origin cannot see the first origin's outbox state.
- Guest and signed-out sessions cannot dispatch or claim queued reports. Entries without recorded ownership are retained in their existing keys and excluded from ordinary reads and sync.
- A session change during an upload stops subsequent uploads, publication, and cleanup under the new account. Already dispatched requests retain the original credentials. Late unauthorized responses cannot sign out the new account. Invalidate the old queue when a session ends, even if the same account signs in again with the same token.
- A confirmed publish is retired in the original account's queue. A stale screen callback cannot delete an entry from the new account's queue.
- Sync completion notifications do not carry counts from a previous account into the new session.

## Out of scope

- Recovery or deletion of legacy unowned drafts, other saved draft stores, and changing sign-in policy.
- Draft ID collisions, same-account queue write races, 4xx retry policy, and alignment of all media transport with runtime origin switches. Those remain separate bug tickets.
- Server-side request or schema changes, PostgreSQL migration, and deployment.

## Pre-launch follow-up

The outbox separates storage for accounts on one configured server and for separately signed-in sessions on different servers. Before enabling the runtime server switch or shipping a build that changes the endpoint while retaining local data, bug 11 must bind saved credentials to the server that issued them. Verify that switching to a server with an existing queue for the same numeric user ID requires a fresh sign-in before reading or sending drafts, including after restart.

## Verify command

```sh
cd app
../.tooling/flutterw analyze --no-pub
../.tooling/flutterw test --no-pub \
  test/features/compose test/core test/features/profile test/features/feed
```

## Verification and sign-off

Independent verification passed all 247 scoped Flutter tests. Flutter analysis found no issues, and `git diff --check` passed. The lockfile declares the existing `crypto` version as a direct dependency.

Regression coverage includes account isolation, preservation of unowned legacy entries, original-owner recovery after an interrupted upload, old-queue invalidation after same-token sign-in, stale UI callbacks, and sync completion notifications. API tests verify that late unauthorized responses using absent or superseded credentials leave the current session intact. Runtime server switching and concurrent writes by the same account remain separate tickets.
