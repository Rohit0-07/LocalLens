# AND-04 — Make Like and Comment visible on Reels

Status: Done (merged in PR #18)

## Summary

Reels shows a small like count but has no direct Like or Comment control.
Add labeled actions with readable backgrounds and remove the page number.

## Files to touch

- `app/lib/features/reels/presentation/reels_screen.dart` and `reels_providers.dart` — display controls and update the reel after a vote.
- `app/lib/core/l10n/app_strings.dart` — localize the Like label.
- `app/lib/features/feed/presentation/widgets/issue_card.dart` and `app/lib/features/issue_detail/presentation/widgets/comments_section.dart` — share the current comments sheet.
- `app/test/features/reels/reels_banner_scroll_test.dart` — verify action targets, voting, and opening comments.
- `docs/tickets/android-device-bug-backlog.md` — link the work.

## Verify command

```sh
cd app
flutter test --no-pub test/features/reels test/features/feed test/features/issue_detail
```

## Results

All 102 affected Flutter tests passed. The Reels regression verifies both
48-pixel touch targets, adding and removing a like, opening the comments
sheet for the current issue, and removal of the page number. The buttons
use opaque backgrounds. Their appearance over media on a physical Android
device is unverified.
