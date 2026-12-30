import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

final locationServiceProvider = Provider<LocationService>((ref) {
  return LocationService.instance;
});

enum LocationFailure implements Exception {
  servicesDisabled,
  permissionDenied,
  unavailable;

  String get messageKey => switch (this) {
    servicesDisabled => 'location_services_disabled',
    permissionDenied => 'location_permission_denied',
    unavailable => 'location_unavailable',
  };
}

abstract class LocationService {
  static final LocationService instance = LocationService.withPlatform(
    GeolocatorPlatform.instance,
  );
  factory LocationService() => instance;
  factory LocationService.withPlatform(
    GeolocatorPlatform platform, {
    DateTime Function()? now,
  }) = _PlatformLocationService;

  Future<Position?> getCurrentPosition();
}

extension LocationFix on LocationService {
  Future<Position> getFix() async {
    final service = this;
    if (service is _PlatformLocationService) return service._getFix();
    return await service.getCurrentPosition() ??
        (throw LocationFailure.unavailable);
  }
}

class _PlatformLocationService implements LocationService {
  _PlatformLocationService(this._platform, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final GeolocatorPlatform _platform;
  final DateTime Function() _now;
  Future<Position>? _inFlight;
  Position? _cachedPosition;
  DateTime? _cachedAt;

  /// Resolves a real fix and preserves the reason for failure.
  Future<Position> _getFix() async {
    final pending = _inFlight;
    if (pending != null) return pending;

    final request = _fetchPosition();
    _inFlight = request;
    try {
      return await request;
    } finally {
      _inFlight = null;
    }
  }

  /// Compatibility entry point for callers that only need a fix if available.
  @override
  Future<Position?> getCurrentPosition() async {
    try {
      return await _getFix();
    } on LocationFailure {
      return null;
    }
  }

  Future<Position> _fetchPosition() async {
    try {
      if (!await _platform.isLocationServiceEnabled()) {
        _cachedPosition = null;
        throw LocationFailure.servicesDisabled;
      }

      var permission = await _platform.checkPermission();
      if (permission == LocationPermission.denied) {
        _cachedPosition = null;
        permission = await _platform.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        _cachedPosition = null;
        throw LocationFailure.permissionDenied;
      }

      final cached = _cachedPosition;
      final cachedAt = _cachedAt;
      if (cached != null && cachedAt != null) {
        final age = _now().difference(cachedAt);
        if (!age.isNegative && age < const Duration(seconds: 30)) {
          return cached;
        }
      }

      final position = await _platform.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
      _cachedPosition = position;
      _cachedAt = _now();
      return position;
    } on LocationServiceDisabledException {
      _cachedPosition = null;
      throw LocationFailure.servicesDisabled;
    } on PermissionDeniedException {
      _cachedPosition = null;
      throw LocationFailure.permissionDenied;
    } on LocationFailure {
      rethrow;
    } catch (_) {
      throw LocationFailure.unavailable;
    }
  }
}
