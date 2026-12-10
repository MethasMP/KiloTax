import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/core/theme/app_color.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/services/tracking/native_hardware_telemetry_bridge.dart';
import 'package:kiloclaim/services/tracking/tracking_watchdog_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_telemetry_capsule.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const hardwareChannel = MethodChannel('kiloclaim/hardware_telemetry');
  const locationChannel = MethodChannel('flutter.baseflow.com/geolocator');

  group('Wave 2: TrackingWatchdogService', () {
    test('flags permissionDegraded when Precise Location is off', () {
      final report = TrackingWatchdogService.evaluateHealth(
        now: DateTime(2026, 12, 4, 10, 0),
        hasBackgroundPermission: true,
        isPreciseLocationEnabled: false,
        isBatteryOptimizationExempt: true,
        isLowPowerModeActive: false,
      );

      expect(report.status, WatchdogHealthStatus.permissionDegraded);
      expect(report.isPreciseLocationEnabled, isFalse);
      expect(report.recoveryReady, isFalse);
      expect(
        report.recommendedBannerMessage,
        'Precise Location is off — 200m geofences and route accuracy require Precise Location.',
      );
    });

    test('flags batterySaverRisk when Low Power Mode is active', () {
      final report = TrackingWatchdogService.evaluateHealth(
        now: DateTime(2026, 12, 4, 10, 0),
        hasBackgroundPermission: true,
        isPreciseLocationEnabled: true,
        isBatteryOptimizationExempt: true,
        isLowPowerModeActive: true,
      );

      expect(report.status, WatchdogHealthStatus.batterySaverRisk);
      expect(report.isLowPowerModeActive, isTrue);
      expect(report.recoveryReady, isFalse);
      expect(
        report.recommendedBannerMessage,
        contains('Low Power Mode is active'),
      );
    });

    test(
        'reflects unauthorized Motion & Fitness in banner and recoveryReady without breaking healthy status',
        () {
      final report = TrackingWatchdogService.evaluateHealth(
        now: DateTime(2026, 12, 4, 10, 0),
        hasBackgroundPermission: true,
        isPreciseLocationEnabled: true,
        isMotionAuthorized: false,
        isBatteryOptimizationExempt: true,
        isLowPowerModeActive: false,
      );

      expect(report.status, WatchdogHealthStatus.healthy);
      expect(report.isMotionAuthorized, isFalse);
      expect(report.recoveryReady, isFalse);
      expect(
        report.recommendedBannerMessage,
        contains('Motion & Fitness'),
      );
    });
  });

  group('Wave 2: HomeTelemetryCapsule Watchdog Telemetry', () {
    late AppState appState;
    bool preciseLocation = true;
    bool lowPowerMode = false;
    bool motionAuthorized = true;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
      preciseLocation = true;
      lowPowerMode = false;
      motionAuthorized = true;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(locationChannel, (call) async {
        if (call.method == 'isLocationServiceEnabled') return true;
        if (call.method == 'checkPermission') return 3; // always
        return null;
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async {
        if (call.method == 'getWatchdogTelemetry') {
          return <String, bool>{
            'isLowPowerModeActive': lowPowerMode,
            'isPreciseLocationEnabled': preciseLocation,
            'isMotionAuthorized': motionAuthorized,
          };
        }
        if (call.method == 'isBatteryOptimizationExempt') return true;
        return true;
      });

      appState = AppState();
      appState.addVehicle(
        Vehicle(
          id: 'v_hilux',
          make: 'Toyota',
          model: 'HiLux',
          regoPlate: 'HILUX1',
          initialOdometer: 10000,
          isPrimary: true,
        ),
      );
    });

    tearDown(() {
      appState.dispose();
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(locationChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, null);
    });

    Widget buildCapsule() {
      return ChangeNotifierProvider<AppState>.value(
        value: appState,
        child: MaterialApp(
          home: Scaffold(
            body: HomeTelemetryCapsule(appState: appState),
          ),
        ),
      );
    }

    testWidgets('shows Precise Location is off when grantedBackground and imprecise',
        (tester) async {
      preciseLocation = false;
      await appState.refreshLocationPermission();

      await tester.pumpWidget(buildCapsule());
      await tester.pump();

      expect(appState.isPreciseLocationEnabled, isFalse);
      expect(find.text('Precise Location is off'), findsOneWidget);
      expect(
        find.text(
            'Turn on Precise Location in Settings for accurate auto-tracking'),
        findsOneWidget,
      );

      final card = tester.widget<Material>(
        find.byKey(const ValueKey('home-auto-detect-card')),
      );
      expect(card.color, AppColor.attentionTintSoft);
    });

    testWidgets('shows Low Power Mode active when grantedBackground and low power',
        (tester) async {
      preciseLocation = true;
      lowPowerMode = true;
      await appState.refreshLocationPermission();

      await tester.pumpWidget(buildCapsule());
      await tester.pump();

      expect(appState.isLowPowerModeActive, isTrue);
      expect(find.text('Low Power Mode active'), findsOneWidget);
      expect(
        find.text(
            'Background GPS wakeups may be delayed while battery saver is on'),
        findsOneWidget,
      );

      final card = tester.widget<Material>(
        find.byKey(const ValueKey('home-auto-detect-card')),
      );
      expect(card.color, AppColor.attentionTintSoft);
    });
  });

  group('Wave 2: AppState.ingestCompletedNativeTrips', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;
    });

    tearDown(() {
      NativeHardwareTelemetryBridge.testOverrideIsMobileHost = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, null);
    });

    test(
        'honors pre-classified business and personal Lock-Screen trips and applies OdometerCalibrationEngine when >= 2 anchors exist',
        () async {
      final baseTime = DateTime(2026, 12, 1, 8, 0);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async {
        if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'native_work_1',
              'distanceKm': 20.0,
              'startedAt': baseTime
                  .add(const Duration(days: 2))
                  .millisecondsSinceEpoch,
              'completedAt': baseTime
                  .add(const Duration(days: 2, minutes: 25))
                  .millisecondsSinceEpoch,
              'classification': 'business',
              'confidence': 0.95,
              'requiresReview': false,
              'detectionSource': 'bluetooth',
            },
            {
              'id': 'native_personal_1',
              'distanceKm': 10.0,
              'startedAt': baseTime
                  .add(const Duration(days: 3))
                  .millisecondsSinceEpoch,
              'completedAt': baseTime
                  .add(const Duration(days: 3, minutes: 15))
                  .millisecondsSinceEpoch,
              'classification': 'personal',
              'confidence': 0.95,
              'requiresReview': false,
              'detectionSource': 'bluetooth',
            },
          ];
        }
        return true;
      });

      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final appState = AppState(storageService: storage);
      await appState.init(storageService: storage);
      await appState.addVehicle(
        Vehicle(
          id: 'v_cal',
          make: 'Ford',
          model: 'Ranger',
          regoPlate: 'RNG001',
          initialOdometer: 10000.0,
          startOdometerVerifiedAt: baseTime,
          isPrimary: true,
        ),
      );

      // Seed a prior trip so _buildOdometerAnchors produces >= 2 anchors
      // (initialOdometer 10000.0 -> latest_trip_odometer 10105.0, physical delta = 105 km vs GPS 100 km => factor 1.05).
      appState.recordTrip(
        Trip(
          id: 'seed_trip',
          vehicleId: 'v_cal',
          distanceKm: 100.0,
          date: baseTime.add(const Duration(days: 1)),
          stoppedAt: baseTime.add(const Duration(days: 1, hours: 1)),
          purpose: 'Site run',
          classification: TripClassification.business,
          startOdometer: 10000.0,
          endOdometer: 10105.0,
        ),
      );

      await appState.ingestCompletedNativeTrips();

      final workTrip =
          appState.trips.firstWhere((t) => t.id == 'native_work_1');
      final personalTrip =
          appState.trips.firstWhere((t) => t.id == 'native_personal_1');

      expect(workTrip.classification, TripClassification.business);
      expect(workTrip.review['requiresReview'], isFalse);
      // 20.0 km * 1.05 = 21.0 km
      expect(workTrip.distanceKm, closeTo(21.0, 0.01));
      expect(workTrip.review['rawGpsDistanceKm'], closeTo(20.0, 0.01));
      expect(workTrip.review['calibrationFactor'], closeTo(1.05, 0.001));

      expect(personalTrip.classification, TripClassification.personal);
      expect(personalTrip.review['requiresReview'], isFalse);

      appState.dispose();
    });

    test(
        'preserves requiresReview == false for low-confidence (0.55) Lock-Screen pre-classified trip',
        () async {
      final baseTime = DateTime(2026, 12, 2, 9, 0);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(hardwareChannel, (call) async {
        if (call.method == 'getCompletedNativeTrips') {
          return [
            {
              'id': 'native_low_conf_work',
              'distanceKm': 12.5,
              'startedAt': baseTime.millisecondsSinceEpoch,
              'completedAt':
                  baseTime.add(const Duration(minutes: 18)).millisecondsSinceEpoch,
              'classification': 'business',
              'confidence': 0.55,
              'requiresReview': false,
              'detectionSource': 'motionAutomotiveOnly',
            },
          ];
        }
        return true;
      });

      final fetched =
          await NativeHardwareTelemetryBridge().fetchCompletedNativeTrips();
      expect(fetched, hasLength(1));
      expect(fetched.first['requiresReview'], isFalse);

      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final appState = AppState(storageService: storage);
      await appState.init(storageService: storage);
      await appState.addVehicle(
        Vehicle(
          id: 'v_low_conf',
          make: 'Toyota',
          model: 'HiLux',
          regoPlate: 'LOW55',
          initialOdometer: 5000.0,
          isPrimary: true,
        ),
      );

      await appState.ingestCompletedNativeTrips();

      final ingested = appState.trips
          .firstWhere((t) => t.id == 'native_low_conf_work');
      expect(ingested.classification, TripClassification.business);
      expect(ingested.review['requiresReview'], isFalse);

      appState.dispose();
    });
  });
}
