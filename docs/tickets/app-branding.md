# app-branding: Use the supplied LocalLens icon and logo

Status: Ready for review

## Summary

Use the supplied square icon for Android and iOS launchers and the two
wordmark sizes for sign-in and the Home header. Let Flutter select the
resolution variant for the device.

## Files to touch

- `app/assets/branding/` and `app/pubspec.yaml` — organize and register the supplied assets.
- `app/lib/shared/widgets/locallens_logo.dart` and the sign-in and feed screens — render the wordmark with accessible labels.
- Android launcher mipmaps and the iOS AppIcon catalog images — generate each platform's existing sizes from the supplied icon.
- `app/test/core/guest_signin_redirect_regression_test.dart` — verify arrival at the sign-in screen independently of the wordmark.

## Out of scope

- Desktop icons, splash screens, and broader Home header redesign.

## Verify command

```sh
cd app
flutter test --no-pub test/core/guest_signin_redirect_regression_test.dart test/features/auth test/features/feed
flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

The 89 targeted Flutter tests passed. The Android APK contains both wordmark
sizes and launcher icons at all five densities. All 19 iOS catalog entries
reference files with the expected dimensions and opaque color. The iOS app
build was outside this Linux verification.
