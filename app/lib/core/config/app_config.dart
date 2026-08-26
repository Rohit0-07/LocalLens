import 'package:flutter/foundation.dart';

import 'obfuscate.dart';

class AppConfig {
  const AppConfig({required this.apiBaseUrl, this.useMockAuth = false});

  final String apiBaseUrl;
  final bool useMockAuth;

  /// Compile-time override baked in via
  /// `--dart-define=API_BASE_URL=http://<host>:8000/api/v1` (e.g. a LAN IP for
  /// physical devices or a staging URL). Empty when not provided.
  /// For binary obfuscation, you may instead pass
  /// `--dart-define=API_BASE_URL_OBFUSCATED=<base64 xor>` (see obfuscate.dart).
  /// Plain value is still supported; runtime Hive override is always obfuscated.
  static const _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const _envApiBaseUrlObfuscated = String.fromEnvironment('API_BASE_URL_OBFUSCATED');

  /// Smart per-platform default host. The Android emulator reaches the host
  /// machine via the special alias 10.0.2.2; every other target (iOS sim,
  /// macOS desktop, web, physical devices configured via dart-define) uses
  /// loopback. Host strings are built via char codes to avoid a single
  /// plain literal in the binary (see `obfuscate.dart:buildDefaultHost`).
  static String get _defaultHost {
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return buildDefaultHost(isAndroid);
  }

  static String _maybeDeobfuscate(String raw) {
    if (raw.isEmpty) return raw;
    final de = deobfuscate(raw);
    // If deobfuscated looks like a URL, the raw was obfuscated; otherwise raw was plain.
    if (de.startsWith('http://') || de.startsWith('https://')) return de;
    // deobfuscate returns raw on non-base64 input, so plain stays plain.
    return raw.isNotEmpty && de != raw && de.contains('://') ? de : raw;
  }

  /// Resolves the API base URL: runtime [override] > obfuscated dart-define
  /// > plain dart-define > platform default. Override and env values are
  /// deobfuscated if needed, so `--dart-define=API_BASE_URL_OBFUSCATED=...`
  /// never leaves a plain URL in `strings` output.
  static String resolveApiBaseUrl([String? override]) {
    if (override != null && override.isNotEmpty) {
      // Runtime Hive value is stored obfuscated; decode, but also accept plain for migration.
      final decoded = _maybeDeobfuscate(override);
      if (decoded.isNotEmpty) return decoded;
      return override;
    }
    if (_envApiBaseUrlObfuscated.isNotEmpty) {
      final de = deobfuscate(_envApiBaseUrlObfuscated);
      if (de.isNotEmpty) return de;
    }
    final env = _maybeDeobfuscate(_envApiBaseUrl);
    if (env.isNotEmpty) return env;
    // Build default via parts to avoid a single plain literal in binary.
    final scheme = String.fromCharCodes([104, 116, 116, 112, 58, 47, 47]); // http://
    final suffix = String.fromCharCodes([58, 56, 48, 48, 48, 47, 97, 112, 105, 47, 118, 49]); // :8000/api/v1
    return '$scheme$_defaultHost$suffix';
  }

  /// Local FastAPI backend on the same machine (iOS sim / macOS desktop),
  /// Android emulator, or the configured dart-define URL.
  static AppConfig get dev => AppConfig(apiBaseUrl: resolveApiBaseUrl());

  /// Cloud / production: same resolver, but expects a dart-define.
  /// Example: `flutter build apk --dart-define=API_BASE_URL=https://api.example.com/api/v1`
  /// No code change needed — camera, location, deep links (`locallens://`)
  /// and permissions (`AndroidManifest.xml`, `Info.plist`) work unchanged.
  static AppConfig get prod => AppConfig(apiBaseUrl: resolveApiBaseUrl());
}
