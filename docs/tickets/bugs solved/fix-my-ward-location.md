# fix-my-ward-location: Wait for device location before loading My Ward

Status: Done (merged in PR #8)

## Summary

My Ward reads an incomplete location result and sends a feed request using
Mumbai coordinates. Wait for the existing location lookup. All Wards must
continue to load without GPS, including on refresh.

## Files to touch

- `app/lib/features/feed/presentation/feed_providers.dart` — await location for scoped queries and use the resolved location for pagination.
- `app/lib/features/feed/presentation/feed_screen.dart` — remove the duplicate location invalidation from the Home title action.
- `app/test/features/feed/feed_scope_test.dart` — reproduce delayed GPS, refresh, pagination, denied location, and All Wards behavior.

## Out of scope

- Location polling, platform prompts, backend filtering, and changing the existing fallback when location is unavailable.

## Verify command

```sh
cd app && flutter test --no-pub test/features/feed test/features/reels
```

See [Bug 10](../review-bugs-2026-12-22.md#10--my-ward-can-show-the-fallback-location-while-gps-is-loading)
and [AND-14](../android-device-bug-backlog.md).

The feed and Reels suites passed 80 tests, including refresh during delayed
GPS, pagination blocked during refresh, and fallback after a denied lookup.
Flutter analysis reported no errors or warnings and retained informational
notices from the installed SDK.
