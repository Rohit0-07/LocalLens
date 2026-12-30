# AND-15 — Fit issue-card metadata on narrow screens

Status: Ready for review

## Summary

The category and timestamp have fixed space in a single metadata row.
At 320 logical pixels they can overflow the row before the ward receives
space. Keep category, ward and timestamp legible with larger system text.

## Files to touch

- `app/lib/features/feed/presentation/widgets/issue_card.dart`
- `app/test/features/feed/feed_ui_redesign_e2e_test.dart`
- Android backlog and the merged AND-14 ticket

## Out of scope

Changing date formatting, ward names, theme, or issue actions.

## Verify command

```sh
cd app
flutter test --no-pub test/features/feed test/features/search test/features/issues
```

## Results

The new tests reproduced overflows of 48 and 120 logical pixels with the
Flutter test font at 1.0× and 1.5× text scaling. Both pass after allowing
the metadata groups to wrap and the ward name to use multiple lines.

154 Feed, Search and Issues tests passed. Targeted analysis reported only
informational SDK deprecations. Graphify was refreshed. The layout has yet
to be checked with a physical Android device's font.
