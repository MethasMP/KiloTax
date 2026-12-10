import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'native_hardware_telemetry_bridge.dart';

/// High-fidelity On-Device / Fallback Geocoding Service for Australian Suburbs
/// Resolves GPS Coordinates (lat, long) into clean Australian address formats
/// (e.g. "Richmond VIC" or "142 Commercial Rd, Prahran VIC").
///
/// Resolution order:
/// 1. In-memory rounded-grid cache
/// 2. Native on-device geocoder (Apple CLGeocoder / Android Geocoder — zero rate limits)
/// 3. Configurable HTTP geocoder (KILOCLAIM_GEOCODER_BASE_URL) or rate-limited Nominatim fallback
class GeocodingService {
  static const String _configuredBaseUrl = String.fromEnvironment(
    'KILOCLAIM_GEOCODER_BASE_URL',
    defaultValue: 'https://nominatim.openstreetmap.org',
  );
  static final http.Client _client = http.Client();
  static final Map<String, String> _cache = {};
  static DateTime? _lastHttpRequestAt;

  /// Clears the in-memory geocoding cache (useful for testing and reset)
  static void clearCache() {
    _cache.clear();
    _lastHttpRequestAt = null;
  }

  /// Converts Latitude & Longitude to a concise, human-readable Australian address.
  /// Falls back gracefully to formatted coordinates if offline or unresolved.
  static Future<String> reverseGeocode(
    double latitude,
    double longitude, {
    http.Client? client,
    bool allowNativeGeocoder = true,
  }) async {
    final cacheKey =
        '${latitude.toStringAsFixed(3)},${longitude.toStringAsFixed(3)}';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    if (allowNativeGeocoder && client == null) {
      final nativeAddress = await NativeHardwareTelemetryBridge()
          .nativeReverseGeocode(latitude, longitude);
      if (nativeAddress != null && nativeAddress.isNotEmpty) {
        _cache[cacheKey] = nativeAddress;
        return nativeAddress;
      }
    }

    final httpClient = client ?? _client;
    try {
      final isPublicNominatim =
          _configuredBaseUrl.contains('nominatim.openstreetmap.org');
      if (isPublicNominatim && client == null && _lastHttpRequestAt != null) {
        final elapsed = DateTime.now().difference(_lastHttpRequestAt!);
        if (elapsed < const Duration(milliseconds: 1100)) {
          await Future<void>.delayed(
            const Duration(milliseconds: 1100) - elapsed,
          );
        }
      }
      if (client == null) {
        _lastHttpRequestAt = DateTime.now();
      }

      final base = _configuredBaseUrl.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        '$base/reverse?format=jsonv2&lat=$latitude&lon=$longitude&zoom=16&addressdetails=1',
      );

      final response = await httpClient.get(
        uri,
        headers: {
          'User-Agent': 'KiloClaim-Australia-Logbook-Engine/1.0',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 3));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final address = data['address'] as Map<String, dynamic>?;
        if (address != null) {
          final road = address['road'] as String?;
          final suburb = (address['suburb'] ??
              address['neighbourhood'] ??
              address['town'] ??
              address['city'] ??
              address['county']) as String?;
          final state = address['state'] as String?;
          final postcode = address['postcode'] as String?;

          final stateShort = _abbreviateState(state);

          final placeName = data['name'] as String?;

          String? result;
          if (placeName != null && placeName.isNotEmpty && suburb != null) {
            result = '$placeName, $suburb $stateShort';
          } else if (road != null && suburb != null) {
            result = '$road, $suburb $stateShort';
          } else if (suburb != null) {
            result = '$suburb $stateShort ${postcode ?? ''}'.trim();
          } else if (placeName != null && placeName.isNotEmpty) {
            result = placeName;
          }

          if (result != null) {
            _cache[cacheKey] = result;
            return result;
          }
        }
      }
    } catch (e) {
      debugPrint('[GeocodingService] Reverse geocode silent bypass: $e');
    }

    final fallback =
        'Location (${latitude.toStringAsFixed(3)}, ${longitude.toStringAsFixed(3)})';
    _cache[cacheKey] = fallback;
    return fallback;
  }

  /// Resolves the Australian state abbreviation from GPS coordinates.
  /// Uses precise coordinate bounding boxes (zero network needed).
  /// Returns null if outside Australia.
  static String? stateFromCoordinates(double lat, double lng) {
    if (lng < 129.0 && lat < -13.0 && lat > -36.0) return 'WA';
    if (lat > -26.0 && lat < -10.0 && lng >= 129.0 && lng < 138.0) return 'NT';
    if (lat <= -26.0 && lat > -39.0 && lng >= 129.0 && lng < 141.0) return 'SA';
    if (lat > -29.0 && lat < -9.0 && lng >= 138.0) return 'QLD';
    if (lat <= -39.5 && lat > -44.0 && lng >= 143.0 && lng <= 149.0) {
      return 'TAS';
    }
    if (lat <= -35.1 && lat >= -35.9 && lng >= 148.7 && lng <= 149.4) {
      return 'ACT';
    }
    if (lat <= -34.0 && lat > -39.5 && lng >= 140.9 && lng <= 150.0) {
      if (lat < -36.0 || (lat < -34.5 && lng < 143.0)) return 'VIC';
    }
    if (lat < -28.0 && lat > -38.0 && lng >= 141.0) return 'NSW';

    return null; // Return null if outside Australia bounds
  }

  static String _abbreviateState(String? state) {
    if (state == null) return '';
    final lower = state.toLowerCase();
    if (lower.contains('victoria')) return 'VIC';
    if (lower.contains('new south wales')) return 'NSW';
    if (lower.contains('queensland')) return 'QLD';
    if (lower.contains('western australia')) return 'WA';
    if (lower.contains('south australia')) return 'SA';
    if (lower.contains('tasmania')) return 'TAS';
    if (lower.contains('northern territory')) return 'NT';
    if (lower.contains('australian capital territory')) return 'ACT';
    return state;
  }
}
