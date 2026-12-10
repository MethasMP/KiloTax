import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/services/tracking/native_hardware_telemetry_bridge.dart';
import 'package:kiloclaim/services/tracking/road_snap_routing_service.dart';

class _NoHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('Unexpected HTTP call in zero-cost default routing mode');
  }
}

Position _tracePos(double lat, double lon, DateTime timestamp) => Position(
      latitude: lat,
      longitude: lon,
      timestamp: timestamp,
      accuracy: 5.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 15.0,
      speedAccuracy: 1.0,
    );

void main() {
  group('RoadSnapRoutingService & Polyline Tests', () {
    test('successfully extracts snapped distance and geometryPolyline from OSRM response', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.queryParameters['overview'], 'full');
        expect(request.url.queryParameters['geometries'], 'polyline');
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {
                'distance': 14250.0,
                'duration': 900.0,
                'geometry': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
              }
            ]
          }),
          200,
        );
      });

      final service = RoadSnapRoutingService(client: mockClient);
      final result = await service.calculateRoadDistanceKm(
        startLat: -33.8688,
        startLon: 151.2093,
        endLat: -33.9173,
        endLon: 151.2313,
      );

      expect(result.isRoadSnapped, isTrue);
      expect(result.roadDistanceKm, 14.25);
      expect(result.durationSeconds, 900.0);
      expect(result.geometryPolyline, '_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      expect(result.windingFactor, greaterThan(1.0));
    });

    test('falls back gracefully to geodesic straight line if network or OSRM times out', () async {
      final mockClient = MockClient((request) async {
        throw Exception('Network unreachable / remote bushland');
      });

      final service = RoadSnapRoutingService(client: mockClient);
      final result = await service.calculateRoadDistanceKm(
        startLat: -33.8688,
        startLon: 151.2093,
        endLat: -33.9173,
        endLon: 151.2313,
      );

      expect(result.isRoadSnapped, isFalse);
      expect(result.roadDistanceKm, greaterThan(5.0));
      expect(result.geometryPolyline, isNull);
    });
  });

  group('Zero-Cost Hybrid Pipeline (Default Production Mode)', () {
    const channel = MethodChannel('kiloclaim/hardware_telemetry');
    final List<MethodCall> methodCalls = [];

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      methodCalls.clear();
      NativeHardwareTelemetryBridge.testOverrideIsIosHost = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        methodCalls.add(call);
        if (call.method == 'calculateMapKitRoute') {
          return <String, dynamic>{
            'distanceMeters': 12780.0,
            'durationSeconds': 855.0,
            'geometryPolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
          };
        }
        return null;
      });
    });

    tearDown(() {
      NativeHardwareTelemetryBridge.testOverrideIsIosHost = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('defaultBaseUrl is empty and never points to public OSRM demo server',
        () {
      expect(RoadSnapRoutingService.defaultBaseUrl, isEmpty);
      expect(RoadSnapRoutingService.defaultBaseUrl,
          isNot(contains('router.project-osrm.org')));
    });

    test('default RoadSnapRoutingService() routes matchTrace on-device with 0 HTTP calls',
        () async {
      await HttpOverrides.runZoned(() async {
        final service = RoadSnapRoutingService();
        final t0 = DateTime.utc(2026, 12, 4, 9, 0, 0);
        final path = [
          _tracePos(-33.8688, 151.2093, t0),
          _tracePos(-33.8600, 151.2093, t0.add(const Duration(seconds: 60))),
          _tracePos(-33.8500, 151.2093, t0.add(const Duration(seconds: 120))),
        ];

        final result = await service.matchTrace(path);
        expect(result.isRoadSnapped, isTrue);
        expect(result.roadDistanceKm, greaterThan(2.0));
        expect(result.durationSeconds, equals(120.0));
        expect(result.geometryPolyline, isNotEmpty);
        expect(methodCalls, isEmpty);
      }, createHttpClient: (_) => _NoHttpOverrides().createHttpClient(null));
    });

    test(
        'default RoadSnapRoutingService() routes calculateRoadDistanceKm via MapKit with 0 HTTP calls',
        () async {
      await HttpOverrides.runZoned(() async {
        final service = RoadSnapRoutingService();
        final result = await service.calculateRoadDistanceKm(
          startLat: -37.8248,
          startLon: 144.9984,
          endLat: -37.8767,
          endLon: 145.0934,
        );

        expect(methodCalls.length, equals(1));
        expect(methodCalls.first.method, equals('calculateMapKitRoute'));
        expect(result.isRoadSnapped, isTrue);
        expect(result.roadDistanceKm, equals(12.78));
        expect(result.durationSeconds, equals(855.0));
        expect(result.geometryPolyline, equals('_p~iF~ps|U_ulLnnqC_mqNvxq`@'));
      }, createHttpClient: (_) => _NoHttpOverrides().createHttpClient(null));
    });

    test(
        'default RoadSnapRoutingService() falls back to WGS-84 geodesic when MapKit returns null',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        methodCalls.add(call);
        return null;
      });

      await HttpOverrides.runZoned(() async {
        final service = RoadSnapRoutingService();
        final result = await service.calculateRoadDistanceKm(
          startLat: -37.8248,
          startLon: 144.9984,
          endLat: -37.8767,
          endLon: 145.0934,
        );

        expect(methodCalls.length, equals(1));
        expect(result.isRoadSnapped, isFalse);
        expect(result.roadDistanceKm, closeTo(10.05, 0.1));
        expect(result.geometryPolyline, isNull);
      }, createHttpClient: (_) => _NoHttpOverrides().createHttpClient(null));
    });
  });
}
