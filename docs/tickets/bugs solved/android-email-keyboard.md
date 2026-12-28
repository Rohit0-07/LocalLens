# AND-01 — Refresh the keyboard when switching sign-in modes

Status: Closed after automated verification

## Summary

Switching from Phone to Email can leave the numeric keyboard on Android.
The field already changes its keyboard type. Check that switching a focused
field starts a new Android text-input session with the selected keyboard type.

## Files to touch

- `app/lib/features/auth/presentation/screens/sign_in_screen.dart` — bind the
  input and focus lifecycle to the selected mode.
- `app/test/features/auth/sign_in_screen_test.dart` — inspect the text-input
  channel when a focused user switches both ways.

## Out of scope

OTP-code entry, authentication requests, and backend configuration.

## Verify command

```sh
cd app
flutter test --no-pub test/features/auth
flutter analyze --no-pub lib/features/auth/presentation/screens/sign_in_screen.dart test/features/auth/sign_in_screen_test.dart
```

## Results

The new regression failed before the fix because switching modes reused
the focused text-input client. It passed afterward and verified a new client
with the correct keyboard type in both directions. All 12 Flutter auth tests
passed. A physical Android device was unavailable.
