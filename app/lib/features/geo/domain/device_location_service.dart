import '../../../core/services/location_service.dart';

/// Abstraction over a real location fix. Implementations throw on failure.
abstract class DeviceLocationService {
  Future<({double lat, double lng})> getCurrentCoordinates();
}

class PlatformDeviceLocationService implements DeviceLocationService {
  PlatformDeviceLocationService(this._location);

  final LocationService _location;

  @override
  Future<({double lat, double lng})> getCurrentCoordinates() async {
    final position = await _location.getFix();
    return (lat: position.latitude, lng: position.longitude);
  }
}
