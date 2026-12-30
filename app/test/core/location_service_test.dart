import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_lens/core/services/location_service.dart';

class _LocationPlatform extends GeolocatorPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  int positionReads = 0;
  int prompts = 0;
  late Future<Position> Function() resolve;

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return permission;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    positionReads++;
    expect(locationSettings?.timeLimit, const Duration(seconds: 15));
    return resolve();
  }
}

void main() {
  test('concurrent callers share a pending fix and reuse it briefly', () async {
    var now = DateTime.utc(2026, 12, 30);
    final fix = Position(
      longitude: 72,
      latitude: 19,
      timestamp: now,
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    final gate = Completer<Position>();
    final platform = _LocationPlatform()..resolve = () => gate.future;
    final location = LocationService.withPlatform(platform, now: () => now);
    final a = location.getFix();
    final b = location.getCurrentPosition();
    await Future<void>.delayed(Duration.zero);
    expect(platform.positionReads, 1);
    gate.complete(fix);
    expect(await a, fix);
    expect(await b, fix);

    now = now.add(const Duration(seconds: 29));
    expect(await location.getFix(), fix);
    expect(platform.positionReads, 1);
    now = now.add(const Duration(seconds: 2));
    expect(await location.getFix(), fix);
    expect(platform.positionReads, 2);

    platform.enabled = false;
    await expectLater(
      location.getFix(),
      throwsA(LocationFailure.servicesDisabled),
    );
    expect(platform.positionReads, 2);
  });

  test(
    'denied permissions and timeout do not report disabled services',
    () async {
      final platform = _LocationPlatform()
        ..permission = LocationPermission.denied
        ..resolve = () async => throw TimeoutException('slow fix');
      final location = LocationService.withPlatform(platform);
      final a = location.getFix();
      final b = location.getCurrentPosition();
      await expectLater(a, throwsA(LocationFailure.permissionDenied));
      expect(await b, isNull);
      expect(platform.prompts, 1);
      expect(platform.positionReads, 0);

      platform.permission = LocationPermission.whileInUse;
      await expectLater(
        location.getFix(),
        throwsA(LocationFailure.unavailable),
      );
      await expectLater(
        location.getFix(),
        throwsA(LocationFailure.unavailable),
      );
      expect(platform.positionReads, 2);
    },
  );
}
