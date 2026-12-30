# AND-13 — Mobile UI and UX polish

Status: First pass ready for review

## Summary

The owner requested app-wide polish on one branch, starting with Search and Report an Issue. Use the existing logo blue and high-contrast foreground and surface pairs in both themes. The code review found that clearing
filters competes with the search field for toolbar space, and long filter
labels have limited room. In Report an Issue, publishing sits at the end of
the scrolling form and the anonymity helper uses implementation terminology.
Both flows contain visible English strings outside the localization table.

## Approved direction

| Screen | Change |
|---|---|
| Search | Give the input the toolbar width it needs. Place the active filters and Clear filters below the field, with wrapping labels and accessible, individually removable controls. Keep Officials search visible. |
| Home, Reels, Map and Profile | Use theme foregrounds for selected controls, improve reel text contrast over photos, and improve location and profile control labels and touch targets. |
| Shared layouts | Use accessible field and action colors, and keep empty states scrollable in short viewports. |
| Report an Issue | Keep Publish reachable while scrolling. Give Save as draft a clear label in a secondary position. Explain anonymity in terms of what other people see. Keep the form usable with the keyboard open. |

## Files to touch

- `app/lib/features/search/presentation/search_screen.dart`
- `app/lib/features/compose/presentation/compose_screen.dart`
- `app/lib/core/l10n/app_strings.dart`
- `app/lib/core/theme/app_theme.dart` and `app/test/core/app_theme_contrast_test.dart`
- Targeted widget tests under `app/test/features/search/` and `app/test/features/compose/`
- `app/lib/shared/widgets/empty_state.dart`
- `app/lib/features/feed/presentation/feed_screen.dart`, `app/lib/features/reels/presentation/reels_screen.dart`, `app/lib/features/map/presentation/screens/map_screen.dart` and `app/lib/features/profile/presentation/screens/profile_screen.dart`
- This ticket and the Android backlog

## Out of scope

API changes and new behavior for location permissions
or issue-card metadata. AND-14 and AND-15 cover those defects separately.

## Verify command

```sh
cd app
flutter test --no-pub test/features/search test/features/compose/gallery_disabled_test.dart \
  test/features/compose/drafts_page_test.dart test/features/compose/compose_publish_metadata_test.dart \
  test/core/app_theme_contrast_test.dart test/core/dock_and_notifications_header_test.dart \
  test/features/feed/feed_scope_test.dart test/features/reels test/features/map test/features/profile
```

168 targeted tests passed. The contrast tests verify 4.5:1 for the shared
text and control pairs in both themes. Widget tests cover long filters at
320 logical pixels and the report actions staying in reach while scrolling.
Targeted Flutter analysis completed with informational SDK deprecations.
Graphify was refreshed.

The shared theme applies across the app. Direct screen work in this pass
covered Search, Report an Issue, Home, Reels, Map and Profile. A physical
Android review and a per-screen pass on the remaining flows are pending.
