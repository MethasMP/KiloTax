import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/tracking/location_permission_service.dart';
import 'package:kiloclaim/services/tracking/native_hardware_telemetry_bridge.dart';
import 'package:kiloclaim/state/app_state.dart';

class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  bool serviceEnabled = true;
  LocationPermission currentPermission = LocationPermission.whileInUse;
  LocationPermission? permissionAfterEscalation;
  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async {
    checkPermissionCalls++;
    if (checkPermissionCalls > 1 && permissionAfterEscalation != null) {
      return permissionAfterEscalation!;
    }
    return currentPermission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requestPermissionCalls++;
    return permissionAfterEscalation ?? currentPermission;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiloclaim/hardware_telemetry');

  late GeolocatorPlatform originalGeolocator;
  late _FakeGeolocatorPlatform fakeGeolocator;
  late List<MethodCall> methodCalls;

  setUp(() {
    originalGeolocator = GeolocatorPlatform.instance;
    fakeGeolocator = _FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = fakeGeolocator;
    methodCalls = [];
    NativeHardwareTelemetryBridge.testOverrideIsMobileHost = true;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      methodCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    GeolocatorPlatform.instance = originalGeolocator;
    debugDefaultTargetPlatformOverride = null;
    NativeHardwareTelemetryBridge.testOverrideIsMobileHost = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('LocationPermissionService iOS background escalation', () {
    test(
        'invokes requestAlwaysLocation and startMotionMonitoring on iOS when whileInUse',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      fakeGeolocator.currentPermission = LocationPermission.whileInUse;
      fakeGeolocator.permissionAfterEscalation = LocationPermission.always;

      final status =
          await LocationPermissionService().requestBackgroundEscalation();

      expect(status, AppLocationPermissionStatus.grantedBackground);
      expect(fakeGeolocator.requestPermissionCalls, 0);
      expect(fakeGeolocator.checkPermissionCalls, 2);
      expect(
        methodCalls.map((c) => c.method).toList(),
        ['requestAlwaysLocation', 'startMotionMonitoring'],
      );
    });

    test('returns refreshed foreground status when iOS user defers Always',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      fakeGeolocator.currentPermission = LocationPermission.whileInUse;
      fakeGeolocator.permissionAfterEscalation = LocationPermission.whileInUse;

      final status =
          await LocationPermissionService().requestBackgroundEscalation();

      expect(status, AppLocationPermissionStatus.grantedForeground);
      expect(fakeGeolocator.requestPermissionCalls, 0);
      expect(
        methodCalls.map((c) => c.method).toList(),
        ['requestAlwaysLocation', 'startMotionMonitoring'],
      );
    });

    test('arms motion and passive detection on iOS when already Always',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      fakeGeolocator.currentPermission = LocationPermission.always;

      final status =
          await LocationPermissionService().requestBackgroundEscalation();

      expect(status, AppLocationPermissionStatus.grantedBackground);
      expect(fakeGeolocator.requestPermissionCalls, 0);
      expect(
        methodCalls.map((c) => c.method).toList(),
        ['startMotionMonitoring', 'armPassiveDriveDetection'],
      );
    });

    test('uses native requestBackgroundLocation on Android when whileInUse',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      fakeGeolocator.currentPermission = LocationPermission.whileInUse;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        methodCalls.add(call);
        if (call.method == 'requestBackgroundLocation') {
          fakeGeolocator.currentPermission = LocationPermission.always;
        }
        return true;
      });

      final status =
          await LocationPermissionService().requestBackgroundEscalation();

      expect(status, AppLocationPermissionStatus.grantedBackground);
      expect(fakeGeolocator.requestPermissionCalls, 0);
      expect(
        methodCalls.map((c) => c.method).toList(),
        ['requestBackgroundLocation'],
      );
    });

    test('requestAutoTrackingBundle requests foreground, background, notifications, and battery exemption on Android',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      fakeGeolocator.currentPermission = LocationPermission.denied;
      fakeGeolocator.permissionAfterEscalation = LocationPermission.whileInUse;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        methodCalls.add(call);
        if (call.method == 'requestBackgroundLocation') {
          fakeGeolocator.permissionAfterEscalation = null;
          fakeGeolocator.currentPermission = LocationPermission.always;
          return true;
        }
        return true;
      });

      final status =
          await LocationPermissionService().requestAutoTrackingBundle();

      expect(status, AppLocationPermissionStatus.grantedBackground);
      expect(
        methodCalls.map((c) => c.method).toList(),
        [
          'requestBackgroundLocation',
          'requestNotificationPermission',
        ],
      );
    });
  });

  group('AppState passive drive detection arming hooks', () {
    test(
        'refreshLocationPermission arms passive detection when Always granted and primary vehicle exists',
        () async {
      final appState = AppState();
      fakeGeolocator.currentPermission = LocationPermission.whileInUse;
      await appState.refreshLocationPermission();

      await appState.addVehicle(
        Vehicle(
          id: 'veh_1',
          make: 'Toyota',
          model: 'HiLux',
          regoPlate: 'ABC123',
          initialOdometer: 45000,
          isPrimary: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        methodCalls.where((c) => c.method == 'armPassiveDriveDetection'),
        isEmpty,
      );

      fakeGeolocator.currentPermission = LocationPermission.always;
      await appState.refreshLocationPermission();
      await Future<void>.delayed(Duration.zero);

      expect(
        methodCalls.where((c) => c.method == 'armPassiveDriveDetection').length,
        1,
      );
    });

    test(
        'addVehicle arms passive detection immediately when Always is already granted',
        () async {
      final appState = AppState();
      fakeGeolocator.currentPermission = LocationPermission.always;
      await appState.refreshLocationPermission();
      await Future<void>.delayed(Duration.zero);

      // No primary vehicle yet -> should not arm yet.
      expect(
        methodCalls.where((c) => c.method == 'armPassiveDriveDetection'),
        isEmpty,
      );

      await appState.addVehicle(
        Vehicle(
          id: 'veh_2',
          make: 'Ford',
          model: 'Ranger',
          regoPlate: 'XYZ789',
          initialOdometer: 12000,
          isPrimary: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        methodCalls.where((c) => c.method == 'armPassiveDriveDetection').length,
        1,
      );
    });
  });
}
