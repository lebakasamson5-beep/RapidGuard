import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

class LocationService {
  static Future<Map<String, dynamic>> getCurrentLocation() async {
    try {
      final hasPermission = await _handlePermission();

      if (!hasPermission) {
        throw Exception('Location permission denied');
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // ✅ Convert coordinates → real address
      String address = await _getAddressFromCoordinates(
        position.latitude,
        position.longitude,
      );

      return {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'address': address,
        'accuracy': position.accuracy,
        'timestamp': DateTime.now().toIso8601String(),
      };
    } catch (e) {
      print('Location error: $e');

      return _getFallbackLocation();
    }
  }

  /// 🔥 Reverse geocoding (coordinates → human readable address)
  static Future<String> _getAddressFromCoordinates(
      double lat,
      double lng,
      ) async {
    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(lat, lng);

      if (placemarks.isNotEmpty) {
        final place = placemarks.first;

        return [
          place.street,
          place.subLocality,
          place.locality,
          place.administrativeArea,
          place.country,
        ]
            .where((e) => e != null && e.isNotEmpty)
            .join(', ');
      }

      return '$lat, $lng';
    } catch (e) {
      print('Geocoding error: $e');
      return '$lat, $lng';
    }
  }

  static Future<bool> _handlePermission() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are disabled');
    }

    permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return false;
    }

    return true;
  }

  static Map<String, dynamic> _getFallbackLocation() {
    return {
      'latitude': -1.286389,
      'longitude': 36.817223,
      'address': 'Default Location (Nairobi CBD)',
      'accuracy': 0.0,
      'timestamp': DateTime.now().toIso8601String(),
      'isMock': true,
    };
  }
}