import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/storage_providers.dart';
import 'app_config.dart';

/// Runtime override held in Hive (obfuscated). Null means use dart-define/default.
final runtimeApiBaseUrlProvider = StateProvider<String?>((ref) {
  final store = ref.watch(localStoreProvider);
  try {
    return (store as dynamic).restoreApiBaseUrl() as String?;
  } catch (_) {
    return null;
  }
});

final appConfigProvider = Provider<AppConfig>((ref) {
  final runtime = ref.watch(runtimeApiBaseUrlProvider);
  // Runtime Hive override > compile-time dart-define > platform default
  final baseUrl = AppConfig.resolveApiBaseUrl(runtime);
  return AppConfig(apiBaseUrl: baseUrl);
});
