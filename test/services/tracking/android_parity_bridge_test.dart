import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/services/tracking/native_hardware_telemetry_bridge.dart';
import 'package:kiloclaim/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const hardwareChannel = MethodChannel('kiloclaim/hardware_telemetry');

  tearDown(() {
    NativeHardwareTelemetryBridge.testOverrideIsMobileHost = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hardwareChannel, null);
  });

  group('Android Parity Bridge Contract', () {
    test('getWatchdogTelemetry parses Android PowerManager & permission flags',
        () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      String? invokedMethod;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async {
        invokedMethod = call.method;
        if (call.method == 'getWatchdogTelemetry') {
          return <String, dynamic>{
            'isLowPowerModeActive': true,
            'isPreciseLocationEnabled': false,
            'isMotionAuthorized': true,
          };
        }
        return null;
      });

      final telemetry =
          await NativeHardwareTelemetryBridge().getWatchdogTelemetry();

      expect(invokedMethod, 'getWatchdogTelemetry');
      expect(telemetry['isLowPowerModeActive'], isTrue);
      expect(telemetry['isPreciseLocationEnabled'], isFalse);
      expect(telemetry['isMotionAuthorized'], isTrue);
    });

    test('getWatchdogTelemetry returns safe defaults when channel returns null',
        () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async => null);

      final telemetry =
          await NativeHardwareTelemetryBridge().getWatchdogTelemetry();

      expect(telemetry, {
        'isLowPowerModeActive': false,
        'isPreciseLocationEnabled': true,
        'isMotionAuthorized': true,
      });
    });

    test(
        'fetchCompletedNativeTrips preserves Android lock-screen pre-classified business & personal payloads',
        () async {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      final now = DateTime(2026, 12, 4, 17, 30);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async {
        if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'native_1733333400000_abcd1234',
              'distanceKm': 18.4,
              'startedAt':
                  now.subtract(const Duration(minutes: 25)).millisecondsSinceEpoch,
              'completedAt': now.millisecondsSinceEpoch,
              'startLatitude': -33.8688,
              'startLongitude': 151.2093,
              'endLatitude': -33.8150,
              'endLongitude': 151.0011,
              'source': 'native_bluetooth_auto',
              'vehicleBluetoothMatched': true,
              'isCarAudio': true,
              'detectionSource': 'bluetoothCarAudio',
              'confidence': 0.92,
              'classification': 'business',
              'requiresReview': false,
            },
            {
              'id': 'native_1733337000000_efgh5678',
              'distanceKm': 6.2,
              'startedAt':
                  now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
              'completedAt': now
                  .add(const Duration(hours: 1, minutes: 12))
                  .millisecondsSinceEpoch,
              'startLatitude': -33.8150,
              'startLongitude': 151.0011,
              'endLatitude': -33.8000,
              'endLongitude': 150.9900,
              'source': 'native_motion_geofence',
              'vehicleBluetoothMatched': false,
              'isCarAudio': false,
              'detectionSource': 'motionAutomotiveOnly',
              'confidence': 0.55,
              'classification': 'personal',
              'requiresReview': false,
            },
          ];
        }
        return true;
      });

      final trips =
          await NativeHardwareTelemetryBridge().fetchCompletedNativeTrips();

      expect(trips, hasLength(2));
      expect(trips[0]['classification'], 'business');
      expect(trips[0]['requiresReview'], isFalse);
      expect(trips[0]['detectionSource'], 'bluetoothCarAudio');
      expect(trips[0]['confidence'], closeTo(0.92, 0.001));

      expect(trips[1]['classification'], 'personal');
      expect(trips[1]['requiresReview'], isFalse);
      expect(trips[1]['detectionSource'], 'motionAutomotiveOnly');
      expect(trips[1]['confidence'], closeTo(0.55, 0.001));
    });

    test(
        'AppState.ingestCompletedNativeTrips honors pre-classified Android trips even at 0.55 confidence',
        () async {
      SharedPreferences.setMockInitialValues({});
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      final now = DateTime(2026, 12, 4, 18, 0);
      List<String>? acknowledgedIds;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async {
        if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'native_android_work_1',
              'distanceKm': 14.2,
              'startedAt':
                  now.subtract(const Duration(minutes: 20)).millisecondsSinceEpoch,
              'completedAt': now.millisecondsSinceEpoch,
              'startLatitude': -37.8136,
              'startLongitude': 144.9631,
              'endLatitude': -37.8400,
              'endLongitude': 144.9900,
              'source': 'native_motion_geofence',
              'vehicleBluetoothMatched': false,
              'isCarAudio': false,
              'detectionSource': 'motionAutomotiveOnly',
              'confidence': 0.55,
              'classification': 'business',
              'requiresReview': false,
            },
          ];
        }
        if (call.method == 'acknowledgeNativeTripsIngested') {
          acknowledgedIds =
              (call.arguments as List<dynamic>).cast<String>();
          return true;
        }
        return true;
      });

      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final appState = AppState(storageService: storage);
      await appState.init(storageService: storage);
      await appState.addVehicle(
        Vehicle(
          id: 'v_android',
          make: 'Isuzu',
          model: 'D-MAX',
          regoPlate: 'DMAX99',
          initialOdometer: 45000.0,
          isPrimary: true,
        ),
      );

      await appState.ingestCompletedNativeTrips();

      final ingested = appState.trips
          .firstWhere((t) => t.id == 'native_android_work_1');
      expect(ingested.classification, TripClassification.business);
      expect(ingested.review['requiresReview'], isFalse);
      expect(acknowledgedIds, ['native_android_work_1']);

      appState.dispose();
    });
  });
}
