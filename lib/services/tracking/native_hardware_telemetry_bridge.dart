import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kiloclaim/services/tracking/trip_boundary_fusion.dart';

/// Dart bridge to iOS/Android Native background telemetry daemons.
/// Handles Bluetooth State Restoration / ACL BroadcastReceiver and native GPS logging.
class NativeHardwareTelemetryBridge {
  static const MethodChannel _channel =
      MethodChannel('kiloclaim/hardware_telemetry');

  static final NativeHardwareTelemetryBridge _instance =
      NativeHardwareTelemetryBridge._internal();
  factory NativeHardwareTelemetryBridge() => _instance;
  NativeHardwareTelemetryBridge._internal();

  @visibleForTesting
  static bool? testOverrideIsMobileHost;

  @visibleForTesting
  static bool? testOverrideIsIosHost;

  bool get _isMobileHost =>
      testOverrideIsMobileHost ??
      (!kIsWeb && (Platform.isIOS || Platform.isAndroid));

  bool get _isIosHost =>
      testOverrideIsIosHost ?? (!kIsWeb && Platform.isIOS);

  /// Synchronize the user's primary vehicle Bluetooth device name/UUID down to Native
  Future<void> syncTargetBluetoothName(String? bluetoothName, {String? bluetoothUuid}) async {
    if (!_isMobileHost) return;

    try {
      if (bluetoothUuid != null && bluetoothUuid.isNotEmpty) {
        await _channel.invokeMethod('setTargetBluetoothTarget', {
          'name': bluetoothName,
          'uuid': bluetoothUuid,
        });
      } else {
        await _channel.invokeMethod('setTargetBluetoothName', bluetoothName);
      }
      debugPrint(
          '[NativeTelemetryBridge] Synced vehicle Bluetooth to Native: $bluetoothName (UUID: $bluetoothUuid)');
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint('[NativeTelemetryBridge] Warning syncing target Bluetooth: $e');
    }
  }

  /// Retrieve any trips that were autonomously logged by the native engine
  /// while the Flutter process was completely dead (Non-destructive read).
  Future<List<Map<String, dynamic>>> fetchCompletedNativeTrips() async {
    if (!_isMobileHost) return [];

    try {
      final List<dynamic>? raw =
          await _channel.invokeMethod<List<dynamic>>('getCompletedNativeTrips');
      if (raw == null || raw.isEmpty) return [];

      return raw.map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        final rawSource = map['detectionSource'] as String?;
        final DetectionSource source = DetectionSource.values.firstWhere(
          (e) => e.name == rawSource,
          orElse: () => DetectionSource.manual,
        );
        map['detectionSource'] = source.name;
        final double confidence = (map['confidence'] as num?)?.toDouble() ??
            TripBoundaryFusion.confidenceFor(source);
        map['confidence'] = confidence;
        map['requiresReview'] = (map['requiresReview'] is bool)
            ? map['requiresReview'] as bool
            : TripBoundaryFusion.requiresReview(confidence);
        return map;
      }).toList();
    } on MissingPluginException {
      return [];
    } catch (e) {
      debugPrint('[NativeTelemetryBridge] Error fetching completed native trips: $e');
      return [];
    }
  }

  /// Two-Phase Commit Acknowledgement: Notifies native engine that Flutter has successfully
  /// persisted the trips, safely removing them from native buffer.
  Future<void> acknowledgeNativeTripsIngested(List<String> tripIds) async {
    if (!_isMobileHost || tripIds.isEmpty) return;

    try {
      await _channel.invokeMethod<bool>('acknowledgeNativeTripsIngested', tripIds);
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint('[NativeTelemetryBridge] Error acknowledging native trips: $e');
    }
  }

  /// Synchronize all vehicles' Bluetooth targets down to Native for multi-vehicle routing.
  Future<void> syncVehicleBluetoothTargets(
      List<Map<String, String?>> targets) async {
    if (!_isMobileHost) return;

    try {
      await _channel.invokeMethod('setVehicleBluetoothTargets', targets);
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Warning syncing vehicle Bluetooth targets: $e');
    }
  }

  /// Query whether a car audio route (CarPlay / Bluetooth) is currently connected.
  Future<bool> isCarAudioConnected() async {
    if (!_isMobileHost) return false;

    try {
      final result = await _channel.invokeMethod<bool>('isCarAudioConnected');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint('[NativeTelemetryBridge] Error checking car audio connection: $e');
      return false;
    }
  }

  /// Query Android PowerManager.isIgnoringBatteryOptimizations (returns true on iOS/tests).
  Future<bool> isBatteryOptimizationExempt() async {
    if (!_isMobileHost) return true;

    try {
      final result =
          await _channel.invokeMethod<bool>('isBatteryOptimizationExempt');
      return result ?? true;
    } on MissingPluginException {
      return true;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error checking battery optimization status: $e');
      return true;
    }
  }

  /// Escalate iOS location authorization from WhenInUse to Always via CLLocationManager.
  Future<void> requestAlwaysLocation() async {
    if (!_isMobileHost) return;

    try {
      await _channel.invokeMethod('requestAlwaysLocation');
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error requesting Always location: $e');
    }
  }

  /// Start iOS CoreMotion automotive activity monitoring after permission preprompt.
  Future<void> startMotionMonitoring() async {
    if (!_isMobileHost) return;

    try {
      await _channel.invokeMethod('startMotionMonitoring');
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error starting motion monitoring: $e');
    }
  }

  /// Arm native passive location wake-up (iOS SLC + geofence / Android passive provider).
  Future<void> armPassiveDriveDetection() async {
    if (!_isMobileHost) return;

    try {
      await _channel.invokeMethod('armPassiveDriveDetection');
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error arming passive drive detection: $e');
    }
  }

  /// Check whether OS notifications are currently enabled for KiloClaim.
  Future<bool> areNotificationsEnabled() async {
    if (!_isMobileHost) return true;

    try {
      final result =
          await _channel.invokeMethod<bool>('areNotificationsEnabled');
      return result ?? false;
    } on MissingPluginException {
      return true;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error checking notification status: $e');
      return false;
    }
  }

  /// Request OS notification permission in-app (Android 13+ POST_NOTIFICATIONS / iOS UNUserNotificationCenter).
  Future<bool> requestNotificationPermission() async {
    if (!_isMobileHost) return true;

    try {
      final result =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return result ?? false;
    } on MissingPluginException {
      return true;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error requesting notification permission: $e');
      return false;
    }
  }

  /// Trigger Android 10+ ACCESS_BACKGROUND_LOCATION prompt/sheet directly.
  Future<bool> requestAndroidBackgroundLocation() async {
    if (_isIosHost || !_isMobileHost) return false;

    try {
      final result =
          await _channel.invokeMethod<bool>('requestBackgroundLocation');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error requesting Android background location: $e');
      return false;
    }
  }

  /// Trigger Android's 1-tap system dialog to exempt KiloClaim from battery optimization.
  Future<bool> requestBatteryOptimizationExemption() async {
    if (_isIosHost || !_isMobileHost) return true;

    try {
      final result = await _channel
          .invokeMethod<bool>('requestBatteryOptimizationExemption');
      return result ?? false;
    } on MissingPluginException {
      return true;
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error requesting battery exemption: $e');
      return false;
    }
  }

  /// On-device native reverse geocoding via Apple CLGeocoder / Android Geocoder.
  /// Returns null when unavailable or offline so callers can fall back cleanly.
  Future<String?> nativeReverseGeocode(double lat, double lng) async {
    if (!_isMobileHost) return null;

    try {
      final result = await _channel.invokeMethod<String>('reverseGeocode', {
        'lat': lat,
        'lng': lng,
      });
      if (result == null || result.trim().isEmpty) return null;
      return result.trim();
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('[NativeTelemetryBridge] Native reverse geocode note: $e');
      return null;
    }
  }

  /// Query real iOS/Android watchdog telemetry (Low Power Mode, precise location, motion auth).
  /// Returns safe defaults on non-mobile or unsupported platforms.
  Future<Map<String, bool>> getWatchdogTelemetry() async {
    const defaults = <String, bool>{
      'isLowPowerModeActive': false,
      'isPreciseLocationEnabled': true,
      'isMotionAuthorized': true,
    };
    if (!_isMobileHost) return Map<String, bool>.from(defaults);

    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('getWatchdogTelemetry');
      if (raw == null) return Map<String, bool>.from(defaults);
      return <String, bool>{
        'isLowPowerModeActive':
            (raw['isLowPowerModeActive'] as bool?) ?? false,
        'isPreciseLocationEnabled':
            (raw['isPreciseLocationEnabled'] as bool?) ?? true,
        'isMotionAuthorized':
            (raw['isMotionAuthorized'] as bool?) ?? true,
      };
    } on MissingPluginException {
      return Map<String, bool>.from(defaults);
    } catch (e) {
      debugPrint(
          '[NativeTelemetryBridge] Error querying watchdog telemetry: $e');
      return Map<String, bool>.from(defaults);
    }
  }

  /// Calculate a driving route via native iOS Apple MapKit (MKDirections).
  /// Returns null on non-iOS platforms, timeout, or if routing fails.
  Future<Map<String, dynamic>?> calculateMapKitRoute({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
    bool includeGeometry = true,
  }) async {
    if (!_isIosHost) return null;

    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('calculateMapKitRoute', {
        'startLat': startLat,
        'startLng': startLng,
        'endLat': endLat,
        'endLng': endLng,
        'includeGeometry': includeGeometry,
      }).timeout(const Duration(seconds: 4));
      if (raw == null) return null;
      return Map<String, dynamic>.from(raw);
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('[NativeTelemetryBridge] MapKit route error: $e');
      return null;
    }
  }
}
