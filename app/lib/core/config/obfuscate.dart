import 'dart:convert';

/// Lightweight anti-`strings` obfuscation — NOT crypto.
///
/// Purpose: avoid plain `https://api.example.com` literals being
/// trivially greppable in the compiled binary / Hive dump.
/// Real secrets (JWT, HMAC) never ship to the client; this just
/// scrambles the only client-visible config (API base URL) at rest.
///
/// Uses XOR with a fixed byte key (split into parts to avoid a
/// single key literal) + Base64. Decode is O(n).
int _k1() => 0x5A;
int _k2() => 0xA5;
int _k3() => 0x3C;

int _key() => _k1() ^ _k2() ^ _k3(); // 0x83

String obfuscate(String plain) {
  if (plain.isEmpty) return '';
  final key = _key();
  final bytes = utf8.encode(plain);
  final xored = bytes.map((b) => b ^ key).toList();
  return base64Encode(xored);
}

String deobfuscate(String encoded) {
  if (encoded.isEmpty) return '';
  try {
    final key = _key();
    final bytes = base64Decode(encoded);
    final plain = bytes.map((b) => b ^ key).toList();
    return utf8.decode(plain);
  } catch (_) {
    // If value was stored pre-obfuscation (plain), return as-is for migration.
    return encoded;
  }
}

/// Splits a literal into char codes to avoid a single plain string
/// in the binary. Used for the default host fallback.
String buildDefaultHost(bool isAndroid) {
  // "10.0.2.2" vs "127.0.0.1" assembled via codes, not a single literal.
  final androidCodes = [49, 48, 46, 48, 46, 50, 46, 50]; // 10.0.2.2
  final localCodes = [49, 50, 55, 46, 48, 46, 48, 46, 49]; // 127.0.0.1
  final codes = isAndroid ? androidCodes : localCodes;
  return String.fromCharCodes(codes);
}
