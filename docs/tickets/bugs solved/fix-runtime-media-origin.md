# fix-runtime-media-origin: Use the selected API server for media

Status: Done (merged in PR #10)

## Summary

Issue requests follow the runtime API setting, while media requests and
relative media links still use the build default. Bind media uploads and
deletes to the same configuration, and resolve relative links against the
selected server throughout the app.

## Files to touch

- `app/lib/app.dart`, `app/lib/core/utils/media_url.dart` — provide the selected URL to app routes and media previews.
- `app/lib/features/compose/data/media_service.dart` — bind the media client to the active API configuration and session.
- Existing media display call sites in shared widgets, feed, issue detail, profile and Reels — resolve URLs with the route's configuration.
- `app/test/core/runtime_media_origin_test.dart` — verify requests and media display after switching between two local servers.

## Out of scope

- Backend changes, session policy, and rewriting absolute storage URLs.

## Verify command

```sh
cd app && flutter test --no-pub test/core/runtime_media_origin_test.dart test/features/compose test/features/issue_detail test/features/feed test/features/profile test/features/reels
```

See [Bug 11 in the review](../review-bugs-2026-12-22.md#11--a-runtime-server-switch-can-send-media-to-the-old-server).

All 223 targeted Flutter tests passed. The regression verifies that the
first server receives only the initial upload. After the switch, the retry,
issue request, deletion, and relative previews use the second server.
Absolute storage URLs stay intact. Flutter analysis reported no errors or
warnings.
