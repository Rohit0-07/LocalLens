# logo-blue-theme: Apply the new blue LocalLens identity

Status: Ready for review

## Summary

Use the supplied blue icon for mobile launchers and the larger Home mark.
Use the blue sampled from the new wordmark for Lens and the app theme, with
a lighter shade for contrast in dark mode.

## Files to touch

- `app/assets/branding/` — use the supplied icon and update both wordmark sizes.
- Android launcher mipmaps and iOS AppIcon catalog images — generate their existing sizes from the new icon.
- `app/lib/core/theme/app_colors.dart` and `app/lib/core/theme/app_theme.dart` — update the brand palette and theme controls.
- `app/lib/features/feed/presentation/feed_screen.dart` and its existing widget test — enlarge the icon and color the separate Lens span.

## Out of scope

- Desktop icons, splash screens, feature behavior, and semantic status colors.

## Verify command

```sh
cd app
flutter test --no-pub test/features/feed/feed_ui_redesign_e2e_test.dart test/features/auth test/core/guest_signin_redirect_regression_test.dart
flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

All 25 targeted Flutter tests passed. The Android APK contains the new
launcher icon, both wordmark sizes, and the USB API URL. The 19 iOS asset
catalog entries were validated on Linux without building the iOS app.
