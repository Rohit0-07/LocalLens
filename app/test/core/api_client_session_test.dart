import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/network/api_client.dart';
import 'package:local_lens/core/network/api_exceptions.dart';

void main() {
  late HttpServer server;
  late ApiClient client;
  String? token;
  late int unauthorizedCount;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unauthorizedCount = 0;
    token = 'first-token';
    client = ApiClient(
      baseUrl: 'http://${server.address.host}:${server.port}',
      accessTokenProvider: () => token,
      onUnauthorized: () => unauthorizedCount++,
    );
  });

  tearDown(() => server.close(force: true));

  test(
    'captures authorization when GET, POST, PATCH, and DELETE start',
    () async {
      server.listen((request) async {
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'authorization': request.headers.value('authorization'),
            }),
          );
        await request.response.close();
      });

      final requests = [
        client.getJson('/reports'),
        client.postJson('/reports'),
        client.patchJson('/reports/1'),
        client.deleteJson('/reports/1'),
      ];
      token = 'second-token';
      for (final request in requests) {
        expect(await request, {'authorization': 'Bearer first-token'});
      }
      expect(await client.getJson('/reports'), {
        'authorization': 'Bearer second-token',
      });
    },
  );

  for (final originalToken in ['first-token', null]) {
    test(
      'ignores a late 401 from ${originalToken == null ? 'an anonymous' : 'a superseded'} request',
      () async {
        token = originalToken;
        final started = Completer<void>();
        final release = Completer<void>();
        server.listen((request) async {
          started.complete();
          await release.future;
          request.response.statusCode = HttpStatus.unauthorized;
          await request.response.close();
        });

        final result = expectLater(
          client.postJson('/reports'),
          throwsA(isA<ApiUnauthorizedException>()),
        );
        await started.future;
        token = 'second-token';
        release.complete();
        await result;

        expect(unauthorizedCount, 0);
      },
    );
  }
}
