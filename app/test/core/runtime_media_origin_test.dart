import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/config/app_config_provider.dart';
import 'package:local_lens/core/network/network_providers.dart';
import 'package:local_lens/core/storage/local_store.dart';
import 'package:local_lens/core/utils/media_url.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/compose/data/media_service.dart';
import 'package:local_lens/shared/widgets/media_preview_widget.dart';

const _token = 'test-session-token';
const _relativePhoto = '/api/v1/media/files/proof.jpg';
const _cdnPhoto = 'https://cdn.example.invalid/proof.jpg';

class _TestSessionController extends SessionController {
  @override
  Session? build() => const Session(accessToken: _token, userId: 1);
}

class _TestStore implements LocalStore {
  @override
  String? restoreApiBaseUrl() => null;

  @override
  String? restoreAccessToken() => _token;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoopbackHttpOverrides extends HttpOverrides {}

typedef _Request = ({String method, String path, String? auth});

Future<HttpServer> _recordRequests(
  List<_Request> requests, {
  required bool failUpload,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    requests.add((
      method: request.method,
      path: request.uri.path,
      auth: request.headers.value(HttpHeaders.authorizationHeader),
    ));
    await request.drain<void>();
    final response = request.response;
    response.headers.contentType = ContentType.json;
    if (request.uri.path.endsWith('/media/upload')) {
      if (failUpload) {
        response.statusCode = 503;
        response.write(jsonEncode({'detail': 'Try again'}));
      } else {
        response.statusCode = 201;
        response.write(
          jsonEncode({
            'id': 'media-test',
            'url': _relativePhoto,
            'thumbnail_url': _relativePhoto,
            'created_at': '2026-12-28T00:00:00Z',
          }),
        );
      }
    } else if (request.method == 'DELETE') {
      response.statusCode = 204;
    } else {
      response.statusCode = 201;
      response.write(jsonEncode({'id': 1}));
    }
    await response.close();
  });
  return server;
}

void main() {
  test(
    'media retry, issue creation and deletion follow the selected server',
    () async {
      final firstRequests = <_Request>[];
      final secondRequests = <_Request>[];
      final first = await _recordRequests(firstRequests, failUpload: true);
      addTearDown(() => first.close(force: true));
      final second = await _recordRequests(secondRequests, failUpload: false);
      addTearDown(() => second.close(force: true));

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(_TestStore()),
          sessionProvider.overrideWith(_TestSessionController.new),
        ],
      );
      addTearDown(container.dispose);
      final runtime = container.read(runtimeApiBaseUrlProvider.notifier);
      Future<MediaUploadResult> upload() => container
          .read(mediaServiceProvider)
          .uploadMedia(bytes: Uint8List.fromList([1]), isInAppCamera: true);

      await HttpOverrides.runWithHttpOverrides(() async {
        runtime.state = 'http://127.0.0.1:${first.port}/api/v1';
        await expectLater(
          upload(),
          throwsA(
            isA<MediaUploadException>().having(
              (error) => error.statusCode,
              'statusCode',
              503,
            ),
          ),
        );

        runtime.state = 'http://127.0.0.1:${second.port}/api/v1';
        final media = await upload();
        await container
            .read(apiClientProvider)
            .postJson(
              '/issues',
              body: {
                'media_urls': [media.url],
              },
            );
        await container.read(mediaServiceProvider).deleteMedia(media.id);
      }, _LoopbackHttpOverrides());

      expect(firstRequests, [
        (method: 'POST', path: '/api/v1/media/upload', auth: 'Bearer $_token'),
      ]);
      expect(secondRequests, [
        (method: 'POST', path: '/api/v1/media/upload', auth: 'Bearer $_token'),
        (method: 'POST', path: '/api/v1/issues', auth: 'Bearer $_token'),
        (
          method: 'DELETE',
          path: '/api/v1/media/media-test',
          auth: 'Bearer $_token',
        ),
      ]);
    },
  );

  testWidgets('file previews isolate credentials and cache entries by session', (tester) async {
    const base = 'https://local.test:8443';
    const app = MaterialApp(
      home: Scaffold(body: MediaPreviewWidget(mediaUrls: [_relativePhoto, _cdnPhoto])),
    );
    Future<NetworkImage> preview(String? token) async {
      await tester.pumpWidget(MediaUrlScope(
        apiBaseUrl: '$base/api/v1',
        accessToken: token,
        child: app,
      ));
      final sources = tester.widgetList<Image>(find.byType(Image))
          .map((image) => (image.image as ResizeImage).imageProvider as NetworkImage);
      expect(sources.singleWhere((p) => p.url == _cdnPhoto).headers, isNull);
      return sources.singleWhere((p) => p.url == '$base$_relativePhoto');
    }

    final first = await preview(_token);
    expect(first.headers?['Authorization'], 'Bearer $_token');
    expect(first.toString(), isNot(contains(_token)));
    final context = tester.element(find.byType(MediaPreviewWidget));
    for (final url in [
      'https://local.test$_relativePhoto',
      'http://local.test:8443$_relativePhoto',
      'https://local.test.evil.invalid:8443$_relativePhoto',
      '$base/api/v1/other',
      '$base$_relativePhoto?other=1',
    ]) {
      expect(mediaImage(context, url).headers, isNull);
    }
    final second = await preview('second-account');
    expect(second, isNot(first));
    expect(second.headers?['Authorization'], 'Bearer second-account');
    final signedOut = await preview(null);
    expect(signedOut.headers, isNull);
    expect(signedOut, isNot(second));
  });

  testWidgets('relative previews update while absolute URLs are preserved', (
    tester,
  ) async {
    const app = MaterialApp(
      home: Scaffold(
        body: MediaPreviewWidget(mediaUrls: [_relativePhoto, _cdnPhoto]),
      ),
    );

    Iterable<String> imageUrls() => tester
        .widgetList<Image>(find.byType(Image))
        .map((image) {
          final provider = image.image;
          final source = provider is ResizeImage ? provider.imageProvider : provider;
          return (source as NetworkImage).url;
        });

    await tester.pumpWidget(
      const MediaUrlScope(
        apiBaseUrl: 'http://first.example.invalid:8000/api/v1',
        child: app,
      ),
    );
    for (final image in tester.widgetList<Image>(find.byType(Image))) {
      final thumbnail = image.image as ResizeImage;
      expect(thumbnail.width, 1024);
      expect(thumbnail.height, 1024);
      expect(thumbnail.policy, ResizeImagePolicy.fit);
    }
    expect(
      imageUrls(),
      containsAll([
        'http://first.example.invalid:8000$_relativePhoto',
        _cdnPhoto,
      ]),
    );

    await tester.pumpWidget(
      const MediaUrlScope(
        apiBaseUrl: 'https://second.example.invalid/api/v1',
        child: app,
      ),
    );
    expect(
      imageUrls(),
      unorderedEquals([
        'https://second.example.invalid$_relativePhoto',
        _cdnPhoto,
      ]),
    );
  });
}
