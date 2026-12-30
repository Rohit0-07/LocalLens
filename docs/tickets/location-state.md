# AND-14 — Share device location and report failures accurately

Status: Ready for review

## Summary

Map starts two location reads and continues polling pins while offscreen.
The ward and feed use a second GPS implementation that can return a default
coordinate as if it came from GPS. Several messages imply location services
are off for every failure.

## Files to touch

- `app/lib/core/services/location_service.dart` and `app/lib/features/geo/domain/device_location_service.dart` for a shared location request, short reuse window and typed failures.
- `app/lib/features/{geo/presentation/providers/geo_providers,feed/presentation/feed_providers,feed/presentation/feed_screen,compose/presentation/compose_screen}.dart` for truthful location states and the explicit report location action.
- `app/lib/features/map/presentation/{controllers/map_controller,screens/map_screen}.dart` for one initial fix and visible-only pin polling.
- `app/lib/core/l10n/app_strings.dart` for messages in all five languages.
- `app/test/core/location_service_test.dart`, `app/test/features/map/map_heatmap_boundaries_test.dart`, `app/test/features/feed/feed_scope_test.dart` and Android backlog.

## Verify command

```sh
cd app
flutter test --no-pub test/core/location_service_test.dart test/features/geo \
  test/features/feed/feed_scope_test.dart test/features/map test/features/reels \
  test/features/compose/gallery_disabled_test.dart test/core/dock_and_notifications_header_test.dart
```

Test request sharing, cache expiry, disabled services, denied permission, a
slow fix, timeout and inactive Map. On-device verification remains separate.


## Results

73 Flutter tests passed. Static analysis reported only SDK deprecations.
Graphify was refreshed. A successful fix is reused for up to 30 seconds after
rechecking device services and permission, and concurrent callers share the
same request while the platform resolves it. The tests cover a slow result,
expiry, timeout, denied permission and the visible-only map poll.

Nearby Wards and the explicit report location button now require a real fix.
The existing publishing fallback for reports without a location lock or GPS
media remains in place. Device tests are still pending.
