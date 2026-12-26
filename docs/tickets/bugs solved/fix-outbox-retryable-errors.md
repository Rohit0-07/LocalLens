# fix-outbox-retryable-errors · Keep reports after session expiry or throttling

Status: Done. Technical lead approved after independent verification on the topic branch.

## Summary

An HTTP 401 or 429 used to remove reports from compose or the outbox because those responses were classified as permanent validation failures. The report, its photos, and retry state now stay available to the original account. See [bug 07](../review-bugs-2026-12-22.md).

## Files to touch

- `app/lib/core/network/api_exceptions.dart` classifies HTTP responses that should pause submission.
- `app/lib/features/compose/data/media_service.dart` keeps those statuses out of permanent upload validation.
- `app/lib/features/compose/presentation/compose_providers.dart` preserves direct submissions and their existing upload references when they must wait.
- `app/lib/features/compose/data/offline_outbox_queue.dart` keeps paused drafts and media state, leaves the retry budget unchanged, and stops dispatching that flush.
- `app/test/features/compose/compose_publish_metadata_test.dart` and `app/test/features/compose/offline_outbox_media_test.dart` verify the direct and queued paths.

## Implementation plan

1. Classify 401 and 429 consistently for upload and issue creation. Preserve the existing handling of definite validation errors.
2. Save paused submissions under the original account. Retain already uploaded media, skip cleanup and retry counting for that response, and stop sending later reports in the same flush.
3. Verify preservation and retry after sign-in or a later sync. Cover both network steps and genuine invalid media.

## Acceptance criteria

- A 401 or 429 during upload or issue creation keeps report text and local photos. Any completed uploads remain available to the original account.
- A paused outbox flush leaves its draft and retry budget intact and sends no later drafts in that batch. When an authenticated, later sync succeeds, the report leaves the queue.
- Genuinely invalid uploads still follow existing validation handling. Older account and queue concurrency regressions continue to pass.

## Out of scope

- New retry scheduling, changes to session policy, backend migrations, and deployment.

## Verify command

```sh
cd app
../.tooling/flutterw analyze --no-pub
../.tooling/flutterw test --no-pub test/features/compose test/core
```

## Verification

Independent Flutter analysis found no issues and all 139 compose and core tests passed with the committed dependency lockfile. Tests cover both response codes during upload and issue creation, preserving completed uploads and retry counts, retrying successfully later, and keeping the original validation behavior for invalid images.
