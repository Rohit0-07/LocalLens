import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run tool/obfuscate.dart <url>');
    exit(1);
  }
  final plain = args.join(' ');
  // Mirror lib/core/config/obfuscate.dart key (0x83)
  const key = 0x5A ^ 0xA5 ^ 0x3C;
  final xored = utf8.encode(plain).map((b) => b ^ key).toList();
  final enc = base64Encode(xored);
  stdout.writeln(enc);
  stderr.writeln('Pass to build: --dart-define=API_BASE_URL_OBFUSCATED=$enc');
}
