import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import '../../data/models/job_site.dart';
import '../../data/models/trip.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/user_profile.dart';
import 'job_site_geofence_engine.dart';
import 'sensor_fusion_tracking_engine.dart';
import 'wgs84_geodesic_engine.dart';
import 'road_snap_routing_service.dart';
import 'geocoding_service.dart';
import 'trade_poi_resolver.dart';
import 'trip_stop_classifier.dart';

/// Detection States of the Autonomous Telemetry Engine
enum AutonomousDetectorState {
  idle,
  verifyingDeparture,
  activeDriving,
  ghostAnchorPending,
  finalized,
}

/// A lightweight, immutable snapshot of an identified stop location
class GhostAnchor {
  final Position position;
  final DateTime stationarySince;

  const GhostAnchor({
    required this.position,
    required this.stationarySince,
  });
}

/// Autonomous Trip Detector
///
/// Features:
/// 1. Circular Ring Buffer (O(1) Memory): Preserves pre-drive stationary fixes so departure km is never lost.
/// 2. Bus-Stop Transit Filter: Discards transit patterns (stops every 200-400m).
/// 3. Ghost Anchor Lazy Finalization: Eliminates traffic light false-stops & handles forgotten phones in vehicles.
/// 4. WGS-84 & Road-Snap Integration: Produces exact asphalt distances for ATO Box D1 compliance.
class AutonomousTripDetector {
  final int ringBufferSize;
  final Duration sustainedSpeedThresholdDuration;
  final double minDrivingSpeedKmh;
  final Duration ghostAnchorTimeout;

  final RoadSnapRoutingService _routingService;
  final double Function()? odometerProvider;
  final String Function()? vehicleIdProvider;
  final TaxMethod Function()? taxMethodProvider;
  String? _departureVehicle;
  TaxMethod? _departureMethod;
  final UserProfile Function()? userProfileProvider;
  final List<JobSite> Function()? jobSitesProvider;
  final Future<String> Function(double lat, double lng)? reverseGeocodeProvider;
  final Queue<Position> _ringBuffer = Queue<Position>();
  final List<Position> _activeTripPath = [];
  final SensorFusionTrackingEngine _fusionEngine = SensorFusionTrackingEngine();

  AutonomousDetectorState _state = AutonomousDetectorState.idle;
  DateTime? _firstSpeedExceededTime;
  GhostAnchor? _ghostAnchor;
  int? _ghostAnchorPathLength;
  String? _ghostAnchorPlaceName;
  StopClassificationResult? _lastStopClassification;
  DateTime? _walkingSince;
  Trip? _finalizedTrip;
  bool _isOriginHome = false;
  bool _isDestinationHome = false;
  double? _departureOdometer;

  int _consecutiveShortHops = 0;
  Position? _lastHopStopPosition;

  AutonomousTripDetector({
    this.ringBufferSize = 15, // ~60 seconds at 4s intervals
    this.sustainedSpeedThresholdDuration = const Duration(seconds: 20),
    this.minDrivingSpeedKmh = 20.0,
    this.ghostAnchorTimeout = const Duration(minutes: 5),
    RoadSnapRoutingService? routingService,
    this.odometerProvider,
    this.vehicleIdProvider,
    this.taxMethodProvider,
    this.userProfileProvider,
    this.jobSitesProvider,
    this.reverseGeocodeProvider,
  }) : _routingService = routingService ?? RoadSnapRoutingService();

  AutonomousDetectorState get state => _state;
  GhostAnchor? get ghostAnchor => _ghostAnchor;
  StopClassificationResult? get lastStopClassification =>
      _lastStopClassification;
  bool get isPitStopPending => _lastStopClassification?.isPitStop ?? false;
  Trip? get finalizedTrip => _finalizedTrip;
  List<Position> get activeTripPath => List.unmodifiable(_activeTripPath);
  bool get isOriginHome => _isOriginHome;
  bool get isDestinationHome => _isDestinationHome;

  void reset() {
    _ringBuffer.clear();
    _activeTripPath.clear();
    _fusionEngine.reset();
    _state = AutonomousDetectorState.idle;
    _firstSpeedExceededTime = null;
    _ghostAnchor = null;
    _ghostAnchorPathLength = null;
    _ghostAnchorPlaceName = null;
    _lastStopClassification = null;
    _walkingSince = null;
    _finalizedTrip = null;
    _isOriginHome = false;
    _isDestinationHome = false;
    _departureOdometer = null;
    _consecutiveShortHops = 0;
    _lastHopStopPosition = null;
  }

  /// Ingests a new continuous GPS fix from device hardware stream
  Future<AutonomousDetectorState> processFix(
    Position fix, {
    DateTime? simulatedNow,
    bool allowMockLocations = false,
    bool isBluetoothCarConnected = false,
    bool isWalking = false,
  }) async {
    if (fix.isMocked && !allowMockLocations) {
      return _state;
    }

    final now = simulatedNow ?? fix.timestamp;
    final speedKmh = fix.speed > 0.5 ? (fix.speed * 3.6) : 0.0;

    switch (_state) {
      case AutonomousDetectorState.idle:
        _maintainRingBuffer(fix);
        if (isBluetoothCarConnected && speedKmh >= 8.0) {
          _state = AutonomousDetectorState.activeDriving;
          _departureVehicle = vehicleIdProvider?.call();
          _departureMethod = taxMethodProvider?.call();
          _departureOdometer = odometerProvider?.call();
          _seedActivePathFromRingBuffer(
            fix,
            allowMockLocations: allowMockLocations,
          );
          _lastHopStopPosition =
              _activeTripPath.isNotEmpty ? _activeTripPath.first : fix;
          _firstSpeedExceededTime = null;
        } else if (speedKmh >= minDrivingSpeedKmh) {
          _state = AutonomousDetectorState.verifyingDeparture;
          _departureVehicle = vehicleIdProvider?.call();
          _departureMethod = taxMethodProvider?.call();
          _departureOdometer = odometerProvider?.call();
          _firstSpeedExceededTime = now;
        }
        break;

      case AutonomousDetectorState.verifyingDeparture:
        _maintainRingBuffer(fix);
        if (isBluetoothCarConnected && speedKmh >= 8.0) {
          _state = AutonomousDetectorState.activeDriving;
          _departureOdometer ??= odometerProvider?.call();
          _seedActivePathFromRingBuffer(
            fix,
            allowMockLocations: allowMockLocations,
          );
          _lastHopStopPosition =
              _activeTripPath.isNotEmpty ? _activeTripPath.first : fix;
          _firstSpeedExceededTime = null;
        } else if (speedKmh < (minDrivingSpeedKmh * 0.7)) {
          _state = AutonomousDetectorState.idle;
          _departureOdometer = null;
          _firstSpeedExceededTime = null;
        } else if (_firstSpeedExceededTime != null &&
            now.difference(_firstSpeedExceededTime!) >=
                sustainedSpeedThresholdDuration) {
          _state = AutonomousDetectorState.activeDriving;
          _departureOdometer ??= odometerProvider?.call();
          _seedActivePathFromRingBuffer(
            fix,
            allowMockLocations: allowMockLocations,
          );
          _lastHopStopPosition =
              _activeTripPath.isNotEmpty ? _activeTripPath.first : fix;
          _firstSpeedExceededTime = null;
        }
        break;

      case AutonomousDetectorState.activeDriving:
        _appendFilteredFix(fix, allowMockLocations: allowMockLocations);

        if (speedKmh < 3.0) {
          _state = AutonomousDetectorState.ghostAnchorPending;
          _ghostAnchor = GhostAnchor(position: fix, stationarySince: now);
          _ghostAnchorPathLength = _activeTripPath.length;
        }
        break;

      case AutonomousDetectorState.ghostAnchorPending:
        _appendFilteredFix(fix, allowMockLocations: allowMockLocations);

        if (speedKmh >= 15.0) {
          final hopDistMeters = _lastHopStopPosition != null
              ? Wgs84GeodesicEngine.calculateDistanceMeters(
                  lat1: _lastHopStopPosition!.latitude,
                  lon1: _lastHopStopPosition!.longitude,
                  lat2: _ghostAnchor!.position.latitude,
                  lon2: _ghostAnchor!.position.longitude,
                )
              : 0.0;

          if (hopDistMeters >= 150.0 && hopDistMeters <= 450.0) {
            _consecutiveShortHops++;
          } else if (hopDistMeters > 500.0) {
            _consecutiveShortHops = 0; // Reset if long stretch
          }

          _lastHopStopPosition = _ghostAnchor!.position;
          _ghostAnchor = null;
          _ghostAnchorPathLength = null;
          _ghostAnchorPlaceName = null;
          _lastStopClassification = null;
          _walkingSince = null;

          if (_consecutiveShortHops >= 3) {
            debugPrint(
                '[AutonomousDetector] Public Bus Pattern Detected. Trip discarded.');
            reset();
            return _state;
          }

          _state = AutonomousDetectorState.activeDriving;
        }
        final effectiveGhostAnchorTimeout = isBluetoothCarConnected
            ? const Duration(minutes: 10)
            : ghostAnchorTimeout;

        if (_ghostAnchor != null) {
          final walkingNow = isWalking ||
              (!isBluetoothCarConnected && speedKmh >= 3.0 && speedKmh < 10.0);
          if (walkingNow) {
            _walkingSince ??= now;
          } else {
            _walkingSince = null;
          }
          final isWalkingAwayTimedOut = _walkingSince != null &&
              now.difference(_walkingSince!) >= const Duration(minutes: 4);

          final dwell = now.difference(_ghostAnchor!.stationarySince);
          final shouldEvaluateStop =
              dwell >= TripStopClassifier.minAnchorStopDwell ||
                  dwell >= effectiveGhostAnchorTimeout ||
                  isWalkingAwayTimedOut;

          if (shouldEvaluateStop) {
            _ghostAnchorPlaceName ??= await _resolveAddress(
              _ghostAnchor!.position.latitude,
              _ghostAnchor!.position.longitude,
            );
            final profile = userProfileProvider?.call();
            final sites = jobSitesProvider?.call() ?? const <JobSite>[];
            final stopResult = TripStopClassifier.classifyStop(
              StopContextInput(
                dwellDuration: dwell,
                latitude: _ghostAnchor!.position.latitude,
                longitude: _ghostAnchor!.position.longitude,
                placeNameOrAddress: _ghostAnchorPlaceName,
                userProfile: profile,
                jobSites: sites,
                tradePersona: profile?.tradePersona,
              ),
            );
            _lastStopClassification = stopResult;

            final shouldFinalize = stopResult.shouldSplitTrip ||
                isWalkingAwayTimedOut ||
                (!stopResult.isRecognizedPitStop &&
                    dwell >= effectiveGhostAnchorTimeout);

            if (shouldFinalize) {
              await _sealTripRetroactively(
                  _ghostAnchor!.position, _ghostAnchor!.stationarySince);
              _state = _finalizedTrip != null
                  ? AutonomousDetectorState.finalized
                  : AutonomousDetectorState.idle;
            }
          }
        }
        break;

      case AutonomousDetectorState.finalized:
        break;
    }

    return _state;
  }

  void _maintainRingBuffer(Position fix) {
    if (fix.accuracy > SensorFusionTrackingEngine.maxAcceptableAccuracyMeters) {
      return;
    }
    if (_ringBuffer.length >= ringBufferSize) {
      _ringBuffer.removeFirst();
    }
    _ringBuffer.addLast(fix);
  }

  void _seedActivePathFromRingBuffer(
    Position fallbackFix, {
    required bool allowMockLocations,
  }) {
    _activeTripPath.clear();
    _fusionEngine.reset();
    _ghostAnchorPathLength = null;

    final source = _ringBuffer.isNotEmpty ? _ringBuffer : [fallbackFix];
    for (final buffered in source) {
      _appendFilteredFix(buffered, allowMockLocations: allowMockLocations);
    }

    if (_activeTripPath.isEmpty &&
        fallbackFix.accuracy <=
            SensorFusionTrackingEngine.maxAcceptableAccuracyMeters) {
      _activeTripPath.add(fallbackFix);
    }
  }

  void _appendFilteredFix(
    Position fix, {
    required bool allowMockLocations,
  }) {
    if (fix.accuracy > SensorFusionTrackingEngine.maxAcceptableAccuracyMeters) {
      return;
    }
    final update = _fusionEngine.processFix(
      fix,
      allowMockLocations: allowMockLocations,
    );
    if (update.isAnomalousJumpDiscarded) {
      return;
    }
    if (_activeTripPath.isEmpty || !update.isStationary) {
      _activeTripPath.add(update.currentPosition);
    }
  }

  /// Seals the trip retroactively to the exact initial stationary moment
  Future<void> _sealTripRetroactively(Position endFix, DateTime endTime) async {
    if (_activeTripPath.isEmpty) return;

    // Slice off any stationary or drifted tail fixes collected during ghostAnchorPending.
    if (_ghostAnchorPathLength != null &&
        _activeTripPath.length > _ghostAnchorPathLength!) {
      _activeTripPath.removeRange(
        _ghostAnchorPathLength!,
        _activeTripPath.length,
      );
    }
    _activeTripPath.removeWhere((p) => p.timestamp.isAfter(endTime));
    _ghostAnchorPathLength = null;

    if (_activeTripPath.isEmpty) return;

    final startFix = _activeTripPath.first;

    final routeResult = _activeTripPath.length >= 2
        ? await _routingService.matchTrace(_activeTripPath)
        : await _routingService.calculateRoadDistanceKm(
            startLat: startFix.latitude,
            startLon: startFix.longitude,
            endLat: endFix.latitude,
            endLon: endFix.longitude,
          );

    final sites = jobSitesProvider?.call();
    if (sites != null && sites.isNotEmpty) {
      final isGhost = JobSiteGeofenceEngine.isGhostMicroTrip(
        distanceKm: routeResult.roadDistanceKm,
        jobSites: sites,
        startLatitude: startFix.latitude,
        startLongitude: startFix.longitude,
        endLatitude: endFix.latitude,
        endLongitude: endFix.longitude,
      );
      if (isGhost) {
        debugPrint(
            '[AutonomousDetector] Ghost micro-trip on-site (${(routeResult.roadDistanceKm * 1000).toStringAsFixed(0)}m < 500m). Suppressed.');
        _finalizedTrip = null;
        reset();
        return;
      }
    }

    final originName = await _resolveAddress(
      startFix.latitude,
      startFix.longitude,
    );
    final destName = _ghostAnchorPlaceName ??
        await _resolveAddress(
          endFix.latitude,
          endFix.longitude,
        );

    final startOdo = _departureOdometer ?? (odometerProvider?.call() ?? 0.0);
    final endOdo = startOdo + routeResult.roadDistanceKm;
    final vehicleId =
        _departureVehicle ?? vehicleIdProvider?.call() ?? 'primary_vehicle';
    final profile = userProfileProvider?.call();

    if (profile != null && profile.hasHomeCoordinates) {
      final startDist = Geolocator.distanceBetween(
        startFix.latitude,
        startFix.longitude,
        profile.homeLatitude!,
        profile.homeLongitude!,
      );
      final endDist = Geolocator.distanceBetween(
        endFix.latitude,
        endFix.longitude,
        profile.homeLatitude!,
        profile.homeLongitude!,
      );
      _isOriginHome = startDist <= profile.homeRadiusMeters;
      _isDestinationHome = endDist <= profile.homeRadiusMeters;
    } else {
      final origLower = originName.trim().toLowerCase();
      final destLower = destName.trim().toLowerCase();
      _isOriginHome =
          origLower.contains('home') || origLower.contains('residence');
      _isDestinationHome =
          destLower.contains('home') || destLower.contains('residence');
    }

    final poiMatch =
        TradePoiResolver.resolve(destName, persona: profile?.tradePersona);
    Map<String, dynamic>? detectedPoi;
    String initialPurpose = '';

    if (poiMatch != null) {
      detectedPoi = {
        'merchantName': poiMatch.merchantName,
        'keywordMatched': poiMatch.keywordMatched,
        'suggestedPurpose': poiMatch.suggestedPurpose,
        'auditCategory': poiMatch.auditCategory,
      };
      initialPurpose = poiMatch.suggestedPurpose;
    }

    final dwellSeconds = DateTime.now().difference(endTime).inSeconds;
    _finalizedTrip = Trip(
      id: 'auto_trip_${endTime.millisecondsSinceEpoch}',
      vehicleId: vehicleId,
      distanceKm: routeResult.roadDistanceKm,
      date: startFix.timestamp,
      purpose: initialPurpose,
      startOdometer: startOdo,
      endOdometer: endOdo,
      originAddress: originName,
      destinationAddress: destName,
      // A merchant match is a suggestion, never confirmation of work use.
      classification: TripClassification.unclassified,
      taxMethod: _departureMethod ?? TaxMethod.centsPerKm,
      routePolyline: routeResult.geometryPolyline,
      detectedPoi: detectedPoi,
      startLat: startFix.latitude,
      startLng: startFix.longitude,
      endLat: endFix.latitude,
      endLng: endFix.longitude,
      stoppedAt: endTime,
      stoppedDuration: dwellSeconds > 0 ? dwellSeconds : 300,
    );

    if (sites != null && sites.isNotEmpty) {
      final match =
          JobSiteGeofenceEngine().matchTripToJobSite(_finalizedTrip!, sites);
      if (match != null) {
        _finalizedTrip = JobSiteGeofenceEngine.enrichTripWithJobSite(
          trip: _finalizedTrip!,
          jobSites: sites,
          startLatitude: startFix.latitude,
          startLongitude: startFix.longitude,
          endLatitude: endFix.latitude,
          endLongitude: endFix.longitude,
        );
      }
    }
  }

  Future<String> _resolveAddress(double lat, double lng) {
    final provider = reverseGeocodeProvider;
    if (provider != null) {
      return provider(lat, lng);
    }
    return GeocodingService.reverseGeocode(lat, lng);
  }
}
