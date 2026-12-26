# mobile-usb-branding: Restore USB access and update the launcher and Home labels

Status: Ready for review

## Summary

USB forwarding was absent and the installed APK did not contain the local
USB API URL. Add a reconnect target that reuses the normal frontend setup.
Set Android and iOS launcher labels to LocalLens and render the Home icon and
brand name as separate elements.

## Files to touch

- `Makefile` and `README.md` — restore USB forwarding without rebuilding the app.
- `app/android/app/src/main/AndroidManifest.xml` and `app/ios/Runner/Info.plist` — set the native app name.
- `app/pubspec.yaml` and `app/lib/features/feed/presentation/feed_screen.dart` — bundle the existing icon and pair it with live header text.
- `app/test/features/feed/feed_ui_redesign_e2e_test.dart` — check the independent Home icon and label.

## Out of scope

- Feed pagination, ward scope, and backend network exposure.

## Verify command

```sh
make android-usb
cd app
flutter test --no-pub test/features/feed/feed_ui_redesign_e2e_test.dart
flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

All 12 feed widget tests passed. The Android APK exposes the LocalLens
launcher label and embeds the USB API URL. After installing it over the
existing app, the phone displayed the Home wordmark and a live feed item.
The iOS plist label was verified on Linux without building the iOS app.
