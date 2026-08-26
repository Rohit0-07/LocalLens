import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/config/app_config.dart';
import 'package:local_lens/core/config/obfuscate.dart';

void main() {
  group('Obfuscation & runtime config', () {
    test('obfuscate round-trip', () {
      const url = 'https://api.example.com/api/v1';
      final enc = obfuscate(url);
      expect(enc, isNot(url));
      expect(enc, isNot(contains('api.example.com')));
      expect(deobfuscate(enc), url);
    });

    test('deobfuscate handles plain fallback', () {
      const plain = 'https://plain.example.com/api/v1';
      expect(deobfuscate(plain), plain);
    });

    test('AppConfig runtime override takes precedence', () {
      const runtime = 'https://runtime.example.com/api/v1';
      // plain runtime
      expect(AppConfig.resolveApiBaseUrl(runtime), runtime);
      // obfuscated runtime
      final enc = obfuscate(runtime);
      expect(AppConfig.resolveApiBaseUrl(enc), runtime);
    });

    test('AppConfig default host is built via codes', () {
      final def = AppConfig.resolveApiBaseUrl();
      expect(def, anyOf(contains('127.0.0.1'), contains('10.0.2.2')));
    });
  });
}
