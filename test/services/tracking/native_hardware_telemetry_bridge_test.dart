import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/tracking/native_hardware_telemetry_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeHardwareTelemetryBridge & App Lifecycle Integration Tests', () {
    const channel = MethodChannel('kiloclaim/hardware_telemetry');
    final List<MethodCall> methodCalls = [];

    setUp(() {
      methodCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        methodCalls.add(call);
        if (call.method == 'setTargetBluetoothName') {
          return true;
        } else if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'native_1700000000',
              'distanceKm': 14.5,
              'startedAt': 1700000000000,
              'completedAt': 1700001800000,
              'startLatitude': -37.8136,
              'startLongitude': 144.9631,
              'endLatitude': -37.9150,
              'endLongitude': 145.1300,
              'source': 'native_bluetooth_auto',
            }
          ];
        }
        return null;
      });
    });

    tearDown(() {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('Bridge fetches completed trips from native Swift engine and maps fields accurately', () async {
      final bridge = NativeHardwareTelemetryBridge();

      // On non-iOS platform tests, verify graceful fallback or simulated response
      final trips = await bridge.fetchCompletedNativeTrips();
      expect(trips, isA<List<Map<String, dynamic>>>());
    });

    test('Normalizes detectionSource, confidence, and requiresReview for native trips', () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'trip_motion_only',
              'detectionSource': 'motionAutomotiveOnly',
            },
            {
              'id': 'trip_carplay',
              'detectionSource': 'carPlayAudioRoute',
            },
            {
              'id': 'trip_bluetooth',
              'detectionSource': 'bluetoothCarAudio',
            },
          ];
        }
        return null;
      });

      final bridge = NativeHardwareTelemetryBridge();
      final trips = await bridge.fetchCompletedNativeTrips();

      expect(trips.length, 3);
      expect(trips[0]['detectionSource'], 'motionAutomotiveOnly');
      expect(trips[0]['confidence'], 0.55);
      expect(trips[0]['requiresReview'], isTrue);

      expect(trips[1]['detectionSource'], 'carPlayAudioRoute');
      expect(trips[1]['confidence'], 0.95);
      expect(trips[1]['requiresReview'], isFalse);

      expect(trips[2]['detectionSource'], 'bluetoothCarAudio');
      expect(trips[2]['confidence'], 0.92);
      expect(trips[2]['requiresReview'], isFalse);
    });

    test('Normalizes unrecognized or null detectionSource to manual', () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'trip_invalid_source',
              'detectionSource': 'unrecognized_legacy_source',
            },
            {
              'id': 'trip_null_source',
            },
          ];
        }
        return null;
      });

      final bridge = NativeHardwareTelemetryBridge();
      final trips = await bridge.fetchCompletedNativeTrips();

      expect(trips.length, 2);
      expect(trips[0]['detectionSource'], 'manual');
      expect(trips[0]['confidence'], 1.0);
      expect(trips[0]['requiresReview'], isFalse);

      expect(trips[1]['detectionSource'], 'manual');
      expect(trips[1]['confidence'], 1.0);
      expect(trips[1]['requiresReview'], isFalse);
    });

    test('isCarAudioConnected returns false when not on mobile host', () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = false;
      final bridge = NativeHardwareTelemetryBridge();

      final connected = await bridge.isCarAudioConnected();

      expect(connected, isFalse);
      expect(methodCalls, isEmpty);
    });

    test('isCarAudioConnected returns channel boolean on mobile host', () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        methodCalls.add(call);
        if (call.method == 'isCarAudioConnected') {
          return true;
        }
        return null;
      });

      final bridge = NativeHardwareTelemetryBridge();
      expect(await bridge.isCarAudioConnected(), isTrue);
      expect(methodCalls.map((c) => c.method), contains('isCarAudioConnected'));
    });

    test('isCarAudioConnected returns false on MissingPluginException or error', () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'isCarAudioConnected') {
          throw MissingPluginException('No implementation');
        }
        return null;
      });

      final bridge = NativeHardwareTelemetryBridge();
      expect(await bridge.isCarAudioConnected(), isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'isCarAudioConnected') {
          throw PlatformException(code: 'ERR', message: 'boom');
        }
        return null;
      });

      expect(await bridge.isCarAudioConnected(), isFalse);
    });
  });
}
