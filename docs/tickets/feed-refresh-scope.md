# AND-09 — Preserve feed scope when refreshing and paging

Status: Ready for review

## Summary

All Wards remains citywide on refresh. Nearby Wards uses the device's
location and the existing five-kilometre search radius. Every page in a
refreshed feed must use the same scope, filter, and coordinates.

## Files to touch

- `app/lib/features/feed/presentation/feed_providers.dart` — capture
  the first page's query and reuse it for subsequent pages.
- `app/lib/features/feed/presentation/feed_screen.dart` and
  `app/lib/core/l10n/app_strings.dart` — show the radius-based scope and
  make further pages reachable.
- Feed scope and cursor tests, Android backlog, and the merged cache ticket.

## Out of scope

Changing the radius, adding ward polygons, or prefetching pages.

## Verification

Exercise pull-to-refresh and paging with All Wards and Nearby Wards,
including missing GPS, changing coordinates, duplicate page requests, and
a scope switch while a page is in flight.

```sh
cd app
flutter test --no-pub test/features/feed test/core/dock_and_notifications_header_test.dart
cd ../backend
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q tests/features/feed
```

## Results

The original regression sent the first page cursor with coordinates from a
later location lookup. It now uses the first page's coordinates until the
user refreshes or changes scope. Nearby Wards shows a location error when
GPS is unavailable.

All 89 Flutter tests and 17 backend feed tests passed. Flutter exercised
the actual Home pull-to-refresh and Load more controls. A physical Android
location test remains unverified.
