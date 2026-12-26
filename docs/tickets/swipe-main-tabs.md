# swipe-main-tabs: Navigate the main tabs with horizontal swipes

Status: Ready for review

## Summary

Swipe left to move Home → Map → Reels → Profile and right to reverse that
order. Stop at each end and keep the center `+` as a tap-only action.
Preserve each tab's existing navigation state and let interactive content
handle its own drags. The dock provides a swipe surface on every tab.

When a USB Android phone is already connected and authorized, `make app`
should use the same launch path as `make frontend` so the installed app
receives the USB backend URL as well as the port forwarding.

## Files to touch

- `app/lib/core/router/app_router.dart` — handle horizontal gestures at the app shell.
- `app/test/core/dock_and_notifications_header_test.dart` — verify the order, endpoints, and create action.
- `Makefile` and `README.md` — select and document the USB launch path when an authorized phone is connected.

## Out of scope

- System Back behavior, navigation history, and changing map or media controls.

## Verify command

```sh
cd app && flutter test --no-pub test/core/dock_and_notifications_header_test.dart test/core/router_test.dart
```

From the repository root, run `make -n app` with an authorized USB Android
phone connected and check the port forwarding and API URL. With no USB device,
check that `make -n app` still uses normal Flutter device selection.

All four Flutter tests passed. Both Make launch paths were checked. The
rebuilt APK includes the USB API URL, and a live feed item was visible after
installing it on the connected phone.
