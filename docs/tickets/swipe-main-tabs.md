# swipe-main-tabs: Navigate the main tabs with horizontal swipes

Status: Ready for review

## Summary

Swipe right to move Home → Map → Reels → Profile and left to reverse that
order. Stop at each end and keep the center `+` as a tap-only action.
Preserve each tab's existing navigation state and let interactive content
handle its own drags. The dock provides a swipe surface on every tab.

## Files to touch

- `app/lib/core/router/app_router.dart` — handle horizontal gestures at the app shell.
- `app/test/core/dock_and_notifications_header_test.dart` — verify the order, endpoints, and create action.

## Out of scope

- System Back behavior, navigation history, and changing map or media controls.

## Verify command

```sh
cd app && flutter test --no-pub test/core/dock_and_notifications_header_test.dart test/core/router_test.dart
```

All four tests passed. The swipe regression covers both directions, the end
tabs, map panning, and opening the Create menu with a tap.
