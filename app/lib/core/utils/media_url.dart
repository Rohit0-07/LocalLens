import 'dart:collection';

import 'package:flutter/widgets.dart';

import '../config/app_config.dart';

class MediaUrlScope extends InheritedWidget {
  const MediaUrlScope({
    super.key,
    required this.apiBaseUrl,
    this.accessToken,
    required super.child,
  });

  final String apiBaseUrl;
  final String? accessToken;

  @override
  bool updateShouldNotify(MediaUrlScope oldWidget) =>
      apiBaseUrl != oldWidget.apiBaseUrl ||
      accessToken != oldWidget.accessToken;
}

/// Resolves a possibly-relative media URL (e.g. `/api/v1/media/files/x.jpg`)
/// returned by the backend into a fully-qualified URL usable by Flutter.
///
/// The backend stores media paths relative to the API root, so every URL
/// must be absolutized against the API origin before it can be loaded over
/// the network.
String resolveMediaUrl(BuildContext context, String? url) {
  if (url == null || url.isEmpty) return '';
  final trimmed = url.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('/')) {
    final base =
        context
            .dependOnInheritedWidgetOfExactType<MediaUrlScope>()
            ?.apiBaseUrl ??
        AppConfig.dev.apiBaseUrl;
    final uri = Uri.tryParse(base);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      final origin = Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
      ).toString();
      return '$origin$trimmed';
    }
    if (base.endsWith('/')) {
      return '${base.substring(0, base.length - 1)}$trimmed';
    }
    return '$base$trimmed';
  }
  return trimmed;
}

// NetworkImage includes its headers in cache keys and diagnostic strings.
class _MediaHeaders extends UnmodifiableMapView<String, String> {
  _MediaHeaders(String token) : super({'Authorization': 'Bearer $token'});

  @override
  String toString() => '{Authorization: [redacted]}';
}

final _filePath = RegExp(
  r'^/api/v1/media/files/[a-zA-Z0-9_-]+[.][a-zA-Z0-9]+$',
);

/// Only the configured API's file endpoint may receive the current credential.
NetworkImage mediaImage(BuildContext context, String url) {
  final scope = context.dependOnInheritedWidgetOfExactType<MediaUrlScope>();
  final token = scope?.accessToken;
  if (scope == null || token == null || token.isEmpty) return NetworkImage(url);
  final api = Uri.tryParse(scope.apiBaseUrl);
  final image = Uri.tryParse(url);
  if (api == null ||
      image == null ||
      (api.scheme != 'http' && api.scheme != 'https') ||
      api.host.isEmpty ||
      image.scheme != api.scheme ||
      image.host != api.host ||
      image.port != api.port ||
      image.userInfo.isNotEmpty ||
      image.hasQuery ||
      image.hasFragment ||
      !_filePath.hasMatch(image.path)) {
    return NetworkImage(url);
  }
  return NetworkImage(url, headers: _MediaHeaders(token));
}
