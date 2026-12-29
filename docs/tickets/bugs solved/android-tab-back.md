# AND-03 — Restore tab history with Android Back

Status: Done (merged in PR #17)

## Summary

Android Back exits from a main tab because tab changes select another branch
without creating a route to pop. Track tab visits in the shell and let Back
restore them through the existing indexed stack.

## Files to touch

- `app/lib/core/router/app_router.dart` — record and restore tab visits.
- `app/test/core/dock_and_notifications_header_test.dart` — exercise Android Back through the router.
- `docs/tickets/android-device-bug-backlog.md` — link the implementation ticket.

## Verify command

```sh
cd app
flutter test --no-pub test/core
flutter analyze --no-pub --no-fatal-infos lib/core/router/app_router.dart test/core/dock_and_notifications_header_test.dart
```

## Results

All 75 core tests passed. The regression opens Profile and Map from the
dock, swipes to Reels, then confirms Back closes the Create sheet and
returns through Map, Profile, and Home. The Home filter is retained and
the feed makes no additional fetch. History lasts for the mounted app
shell. Physical Android Back gestures were not tested.
