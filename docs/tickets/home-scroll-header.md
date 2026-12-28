# AND-02 — Smooth Home scrolling and compact the header

Status: Ready for review

## Summary

The [Android feedback](android-device-bug-backlog.md) reports jumps as the
Home header hides and returns. Make it follow the vertical scroll, keep
visible cards steady during the transition and reduce header height.

## Files to touch

- `app/lib/features/feed/presentation/feed_screen.dart` — header layout and scrolling.
- `app/lib/features/geo/presentation/widgets/ward_location_chip.dart` — compact location display in the Home toolbar.
- `app/test/features/feed/feed_header_scroll_test.dart` — measure header and card movement with a loaded feed.
- `app/test/features/feed/feed_ui_redesign_e2e_test.dart` and
  `app/test/features/feed/multi_feed_talk_extended_test.dart` — target the Home scroll view for end-of-feed checks.
- `docs/tickets/android-device-bug-backlog.md` — link the fix.

## Out of scope

Backend requests, caching policy, Reels and feed card design.

## Verify command

```sh
cd app
flutter test --no-pub test/features/feed test/features/geo test/features/search/search_screen_test.dart test/core/dock_and_notifications_header_test.dart
flutter analyze --no-pub --no-fatal-infos
```

## Notes

Keep the branding, location, scopes, filters, refresh, pagination, outbox
and notification controls accessible. Test the transition mid-drag as well
as after scrolling settles.

## Results

Before the fix, a short drag moved the first card 56 logical pixels while
the title stayed in place. The floating header now follows the drag within
one pixel. A short reverse drag restores it without moving the card when
the animation settles. The two-row header fits within 108 logical pixels
on the 320-wide test viewport.

The affected Flutter tests passed. Analysis reported informational messages
only. The phone was disconnected, so frame timing on Android is unverified.
AND-15 records a separate issue-card overflow seen with the test font.
