# LocalLens App

Flutter client (Riverpod + go_router). `AppConfig` resolves the API URL with
zero code changes for cloud.

## Cloud deploy — point the app at your hosted backend

No code edit needed. Supply `--dart-define=API_BASE_URL` at build/run:

```sh
# Local (default — no dart-define needed):
flutter run  # -> http://127.0.0.1:8000/api/v1 (iOS sim/macOS/web)
             # Android emulator auto-uses 10.0.2.2:8000

# Cloud / staging:
flutter run --dart-define=API_BASE_URL=https://api.example.com/api/v1
flutter build apk --dart-define=API_BASE_URL=https://api.example.com/api/v1
flutter build ios --dart-define=API_BASE_URL=https://api.example.com/api/v1
```

`lib/core/config/app_config.dart:resolveApiBaseUrl` precedence:
**runtime Hive override** > `--dart-define=API_BASE_URL` (or `API_BASE_URL_OBFUSCATED`)
> platform default. `Dio` (`core/network/api_client.dart`) handles `https://` unchanged.

### Runtime server switch (no rebuild)

1. **Build once**, then change server at runtime via Hive:
   ```dart
   await LocalStore.instance.saveApiBaseUrl('https://api.example.com/api/v1');
   ref.read(runtimeApiBaseUrlProvider.notifier).state = 'https://api.example.com/api/v1';
   ref.invalidate(appConfigProvider); // ApiClient rebuilds
   ```
   Or expose via Settings UI -> persists obfuscated (XOR+Base64, `core/config/obfuscate.dart`)
   so `strings` on the binary never shows a plain URL. Restart picks up stored value.
2. **Obfuscated build** (anti-`strings`): encode URL before build:
   ```sh
   dart run tool/obfuscate.dart https://api.example.com/api/v1
   # -> <base64>
   flutter build apk --dart-define=API_BASE_URL_OBFUSCATED=<base64>
   ```
   `AppConfig` auto-deobfuscates `API_BASE_URL_OBFUSCATED` and runtime Hive values.
   Real secrets (JWT/HMAC) never ship to client — only `API_BASE_URL` is bundled, and
   only in obfuscated form when using `_OBFUSCATED`.

## Permissions & services (already configured)

- **Android** `android/app/src/main/AndroidManifest.xml`: `INTERNET`, `CAMERA`,
  `ACCESS_FINE_LOCATION`/`COARSE`, `READ_MEDIA_IMAGES`/`READ_EXTERNAL_STORAGE`.
  `usesCleartextTraffic=true` stays for local `http`; `https` cloud URLs work without change.
- **iOS** `ios/Runner/Info.plist`: `NSCameraUsageDescription`, `NSLocationWhenInUseUsageDescription`,
  `NSPhotoLibraryUsageDescription`, `NSAppTransportSecurity.allowsLocalNetworking`.
- **Camera / gallery**: `image_picker` + `camera` plugins verified; no cloud-specific change.
- **Location**: `geolocator` via `core/services/location_service.dart` — same flow local or cloud.

## Getting Started (local)

```sh
flutter pub get
dart run build_runner build
flutter run
```

See `../README.md` and `../backend/README.md` for backend cloud env.
