# run-android-over-usb: Launch LocalLens on a USB-connected Android phone

Status: Open

## Summary

Provide a `make frontend` target for a USB-connected Android device. Use ADB
reverse forwarding so the app reaches the local backend on port 8000.

## Files to touch

- `Makefile` — add the USB launch target.
- `README.md` — document the two-terminal USB workflow.
- `app/android/settings.gradle.kts` and `app/android/gradle/wrapper/gradle-wrapper.properties` — meet the installed Flutter SDK's Android build requirements.
- `app/android/gradle.properties` — keep the debug build within the development machine's memory budget.

## Out of scope

- Production networking, emulator behavior, and app data changes.

## Verify command

```sh
make backend   # terminal 1
make frontend  # terminal 2, with one authorized Android phone connected
```

Confirm the app opens and reaches the local API.
