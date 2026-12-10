import '../../data/models/trip.dart';
import '../../data/models/vehicle_expense.dart';
import '../tracking/trade_poi_resolver.dart';
import '../tracking/wgs84_geodesic_engine.dart';

/// Configurable spatial and temporal thresholds for [EvidenceAutoMatchEngine].
///
/// Defaults match urban driving conditions; use [EvidenceMatchConfig.regional]
/// for regional or long-haul trips with wider stop-to-trip tolerances.
class EvidenceMatchConfig {
  final Duration maxTimeWindow;
  final double fuelStopGpsThresholdMeters;
  final Duration fuelStopTemporalWindow;
  final double maxSpatialDistanceKm;
  final double maxCorroborationDistanceKm;

  const EvidenceMatchConfig({
    this.maxTimeWindow = const Duration(hours: 4),
    this.fuelStopGpsThresholdMeters = 300.0,
    this.fuelStopTemporalWindow = const Duration(minutes: 30),
    this.maxSpatialDistanceKm = 8.0,
    this.maxCorroborationDistanceKm = 15.0,
  });

  /// Urban preset with tighter spatial and temporal tolerances.
  static const EvidenceMatchConfig urban = EvidenceMatchConfig();

  /// Regional / long-haul preset with wider spatial and temporal tolerances.
  static const EvidenceMatchConfig regional = EvidenceMatchConfig(
    maxTimeWindow: Duration(hours: 8),
    fuelStopGpsThresholdMeters: 1000.0,
    fuelStopTemporalWindow: Duration(minutes: 60),
    maxSpatialDistanceKm: 25.0,
    maxCorroborationDistanceKm: 50.0,
  );
}

/// Explicit corroboration status for an expense, distinguishing corroborated
/// receipts from uncorroborated ones.
enum CorroborationStatus {
  corroborated,
  uncorroborated,
}

/// Result of evaluating an expense for physical-travel corroboration.
class CorroborationAssessment {
  final VehicleExpense expense;
  final CorroborationStatus status;
  final EvidenceMatchResult? match;
  final String reason;

  const CorroborationAssessment({
    required this.expense,
    required this.status,
    this.match,
    required this.reason,
  });

  bool get isCorroborated => status == CorroborationStatus.corroborated;
  bool get isUncorroborated => status == CorroborationStatus.uncorroborated;
}

/// Result of an automated evidence match attempt between an Expense receipt and a Trip.
class EvidenceMatchResult {
  final Trip trip;
  final double confidenceScore; // 0.0 to 1.0
  final String matchReason;
  final double distanceKm;
  final Duration timeDifference;
  final bool isTradeSupplyMatch;
  final EvidenceLinkKind linkKind;
  final EvidenceLinkProvenance provenance;
  final String associationMethod;

  const EvidenceMatchResult({
    required this.trip,
    required this.confidenceScore,
    required this.matchReason,
    required this.distanceKm,
    required this.timeDifference,
    this.isTradeSupplyMatch = false,
    this.linkKind = EvidenceLinkKind.deduction,
    this.provenance = EvidenceLinkProvenance.inferred,
    this.associationMethod = 'spatial_temporal_proximity',
  });
}

/// Spatio-Temporal Matcher Service & Evidence Auto-Match Engine
/// (Phase 2: Complete Evidence Graph Engine)
///
/// Separates:
/// 1. Deduction Links (`EvidenceLinkKind.deduction`): direct non-car expenses
///    (tolls/parking, tools/materials, other business) correlated to work trips.
/// 2. Corroboration Signals (`EvidenceLinkKind.corroboration`): physical-travel
///    corroboration (including fuel & servicing receipts within 15km / ±4h)
///    without mutating 2-bucket tax deduction math.
class EvidenceAutoMatchEngine {
  /// Maximum time delta to consider a trip correlated with an expense receipt (INV-B02: ±4h)
  static const Duration maxTimeWindow = Duration(hours: 4);

  /// Fuel stop spatial radius threshold (300 meters)
  static const double fuelStopGpsThresholdMeters = 300.0;

  /// Fuel stop temporal window (+/- 30 minutes)
  static const Duration fuelStopTemporalWindow = Duration(minutes: 30);

  /// Maximum physical distance from a trip endpoint for direct deduction matching
  static const double maxSpatialDistanceKm = 8.0;

  /// Maximum physical distance from a trip endpoint for physical-travel corroboration (INV-B01)
  static const double maxCorroborationDistanceKm = 15.0;

  /// Bidirectionally links a [VehicleExpense] and a [Trip] in an immutable and idempotent manner.
  ///
  /// For [EvidenceLinkKind.deduction], sets `expense.linkedTripId = trip.id` and adds
  /// `expense.id` to `trip.linkedExpenseIds`. For [EvidenceLinkKind.corroboration],
  /// leaves `linkedTripId` and `linkedExpenseIds` untouched so 2-bucket tax math stays pure.
  /// Always idempotently upserts a [TripEvidenceLink] keyed by `(trip.id, expense.id, linkKind)`.
  static ({VehicleExpense updatedExpense, Trip updatedTrip}) linkBidirectionally({
    required VehicleExpense expense,
    required Trip trip,
    EvidenceLinkProvenance provenance = EvidenceLinkProvenance.confirmed,
    EvidenceLinkKind linkKind = EvidenceLinkKind.deduction,
    String? associationMethod,
    double confidenceScore = 1.0,
    String? evidenceId,
  }) {
    final resolvedMethod = associationMethod ??
        (provenance == EvidenceLinkProvenance.confirmed
            ? 'manual_user'
            : 'spatial_temporal_proximity');

    final updatedExpense = linkKind == EvidenceLinkKind.deduction
        ? expense.copyWith(linkedTripId: trip.id)
        : expense;

    final currentExpenseIds = List<String>.from(trip.linkedExpenseIds);
    if (linkKind == EvidenceLinkKind.deduction &&
        !currentExpenseIds.contains(expense.id)) {
      currentExpenseIds.add(expense.id);
    }

    final currentLinks = List<TripEvidenceLink>.from(trip.evidenceLinks);
    final existingIndex = currentLinks.indexWhere(
      (l) =>
          l.tripId == trip.id &&
          l.expenseId == expense.id &&
          l.linkKind == linkKind,
    );
    final now = DateTime.now();
    if (existingIndex >= 0) {
      currentLinks[existingIndex] = currentLinks[existingIndex].copyWith(
        evidenceId: evidenceId ?? currentLinks[existingIndex].evidenceId,
        confidenceScore: confidenceScore,
        associationMethod: resolvedMethod,
        linkKind: linkKind,
        provenance: provenance,
        linkedAt: now,
      );
    } else {
      currentLinks.add(
        TripEvidenceLink(
          id: '${trip.id}_${expense.id}_${linkKind.name}',
          tripId: trip.id,
          expenseId: expense.id,
          evidenceId: evidenceId,
          confidenceScore: confidenceScore,
          associationMethod: resolvedMethod,
          linkKind: linkKind,
          provenance: provenance,
          linkedAt: now,
        ),
      );
    }

    final updatedTrip = trip.copyWith(
      linkedExpenseIds: currentExpenseIds,
      evidenceLinks: currentLinks,
    );

    return (updatedExpense: updatedExpense, updatedTrip: updatedTrip);
  }

  /// Bidirectionally unlinks an expense from a trip.
  ///
  /// When [linkKind] is null or [EvidenceLinkKind.deduction], clears `expense.linkedTripId`
  /// and removes `expense.id` from `trip.linkedExpenseIds`. Matching [TripEvidenceLink]
  /// entries are removed from `trip.evidenceLinks`.
  static ({VehicleExpense updatedExpense, Trip updatedTrip}) unlinkBidirectionally({
    required VehicleExpense expense,
    required Trip trip,
    EvidenceLinkKind? linkKind,
  }) {
    final shouldClearDeduction =
        linkKind == null || linkKind == EvidenceLinkKind.deduction;

    final updatedExpense = shouldClearDeduction
        ? expense.copyWith(clearLinkedTripId: true)
        : expense;

    final currentExpenseIds = shouldClearDeduction
        ? trip.linkedExpenseIds.where((id) => id != expense.id).toList()
        : List<String>.from(trip.linkedExpenseIds);

    final currentLinks = trip.evidenceLinks
        .where((l) =>
            !(l.expenseId == expense.id &&
                (linkKind == null || l.linkKind == linkKind)))
        .toList();

    final updatedTrip = trip.copyWith(
      linkedExpenseIds: currentExpenseIds,
      evidenceLinks: currentLinks,
    );

    return (updatedExpense: updatedExpense, updatedTrip: updatedTrip);
  }

  /// Evaluates an expense against candidate trips and finds the best deduction-matching trip.
  ///
  /// INVARIANT (ATO 2-Bucket Rule):
  /// 1. General vehicle running costs (Fuel, Rego, Insurance, Servicing/Tyres, Interest)
  ///    belong to the vehicle's annual running pool scaled by Logbook Business %.
  ///    They MUST NOT be individual-trip matched, eliminating false links and user confusion.
  /// 2. Direct Job Site / Materials expenses (Tools & Materials, Tolls/Parking, Other Business)
  ///    are eligible for deduction linking with matching work trips.
  static EvidenceMatchResult? findBestMatchingTrip({
    required VehicleExpense expense,
    required List<Trip> candidateTrips,
    double? receiptLatitude,
    double? receiptLongitude,
    double? tripLatitude,
    double? tripLongitude,
    double? tripStartLatitude,
    double? tripStartLongitude,
    EvidenceMatchConfig config = EvidenceMatchConfig.urban,
  }) {
    if (candidateTrips.isEmpty || expense.isDeleted || expense.isVaultOnly) {
      return null;
    }

    if (expense.category.isCarExpense) {
      return null;
    }

    final eligibleTrips = _filterEligibleTrips(
      expense: expense,
      candidateTrips: candidateTrips,
      maxWindow: config.maxTimeWindow,
    );
    if (eligibleTrips.isEmpty) return null;

    final expenseTime = expense.date;
    EvidenceMatchResult? bestMatch;
    double highestScore = 0.0;

    for (final trip in eligibleTrips) {
      final timeDiff = trip.date.difference(expenseTime).abs();
      final timeMinutes = timeDiff.inMinutes.toDouble();

      final shortestDistMeters = _shortestDistanceMeters(
        receiptLat: receiptLatitude,
        receiptLng: receiptLongitude,
        tripEndLat: tripLatitude ?? trip.endLat,
        tripEndLng: tripLongitude ?? trip.endLng,
        tripStartLat: tripStartLatitude ?? trip.startLat,
        tripStartLng: tripStartLongitude ?? trip.startLng,
      );
      final shortestDistKm =
          shortestDistMeters != null ? shortestDistMeters / 1000.0 : 0.0;

      final matchedMerchant = _resolveTradeSupplyMerchant(
        expense: expense,
        trip: trip,
      );
      if (matchedMerchant != null) {
        const confidence = 0.98;
        if (confidence > highestScore) {
          highestScore = confidence;
          bestMatch = EvidenceMatchResult(
            trip: trip,
            confidenceScore: confidence,
            matchReason:
                'Matched trade supply stop at $matchedMerchant for trip on ${trip.date.day}/${trip.date.month}',
            distanceKm: shortestDistKm,
            timeDifference: timeDiff,
            isTradeSupplyMatch: true,
            linkKind: EvidenceLinkKind.deduction,
            provenance: EvidenceLinkProvenance.inferred,
            associationMethod: 'trade_poi_match',
          );
          continue;
        }
      }

      final timeScore = config.maxTimeWindow.inMinutes > 0
          ? (1.0 - (timeMinutes / config.maxTimeWindow.inMinutes))
              .clamp(0.0, 1.0)
          : 0.0;
      double spatialScore = 0.5;
      if (shortestDistMeters != null) {
        if (shortestDistKm > config.maxSpatialDistanceKm) {
          spatialScore = 0.0;
        } else {
          spatialScore = config.maxSpatialDistanceKm > 0
              ? (1.0 - (shortestDistKm / config.maxSpatialDistanceKm))
                  .clamp(0.0, 1.0)
              : 0.0;
        }
      }

      double categoryMultiplier = 1.0;
      if (expense.category == ExpenseCategory.tollsParking) {
        categoryMultiplier = 1.15;
      }

      final combinedScore =
          ((timeScore * 0.6 + spatialScore * 0.4) * categoryMultiplier)
              .clamp(0.0, 1.0);

      if (combinedScore >= 0.60 && combinedScore > highestScore) {
        highestScore = combinedScore;
        String reason =
            'Matched work trip on ${trip.date.day}/${trip.date.month} within ${timeMinutes.round()} mins';
        if (shortestDistKm > 0.0) {
          reason += ' (${shortestDistKm.toStringAsFixed(1)} km from trip)';
        }

        bestMatch = EvidenceMatchResult(
          trip: trip,
          confidenceScore: combinedScore,
          matchReason: reason,
          distanceKm: shortestDistKm,
          timeDifference: timeDiff,
          linkKind: EvidenceLinkKind.deduction,
          provenance: EvidenceLinkProvenance.inferred,
          associationMethod: 'spatial_temporal_proximity',
        );
      }
    }

    return bestMatch;
  }

  /// Evaluates an expense against candidate trips for physical-travel corroboration
  /// WITHOUT affecting 2-bucket tax deduction math.
  static EvidenceMatchResult? findBestCorroboratingTrip({
    required VehicleExpense expense,
    required List<Trip> candidateTrips,
    double? receiptLatitude,
    double? receiptLongitude,
    Duration? maxWindow,
    EvidenceMatchConfig config = EvidenceMatchConfig.urban,
  }) {
    final resolvedMaxWindow = maxWindow ?? config.maxTimeWindow;
    if (candidateTrips.isEmpty || expense.isDeleted || expense.isVaultOnly) {
      return null;
    }

    final hasReceiptGps = receiptLatitude != null && receiptLongitude != null;
    if (!_isEligibleForCorroboration(expense, hasGps: hasReceiptGps)) {
      return null;
    }

    final eligibleTrips = _filterEligibleTrips(
      expense: expense,
      candidateTrips: candidateTrips,
      maxWindow: resolvedMaxWindow,
    );
    if (eligibleTrips.isEmpty) return null;

    final expenseTime = expense.date;
    EvidenceMatchResult? bestMatch;
    double highestScore = 0.0;

    for (final trip in eligibleTrips) {
      final timeDiff = trip.date.difference(expenseTime).abs();
      final shortestDistMeters = _shortestDistanceMeters(
        receiptLat: receiptLatitude,
        receiptLng: receiptLongitude,
        tripEndLat: trip.endLat,
        tripEndLng: trip.endLng,
        tripStartLat: trip.startLat,
        tripStartLng: trip.startLng,
      );
      final shortestDistKm =
          shortestDistMeters != null ? shortestDistMeters / 1000.0 : 0.0;

      if (shortestDistMeters != null &&
          shortestDistKm > config.maxCorroborationDistanceKm) {
        continue;
      }

      final matchedMerchant = _resolveTradeSupplyMerchant(
        expense: expense,
        trip: trip,
      );
      if (matchedMerchant != null) {
        const confidence = 0.98;
        if (confidence > highestScore) {
          highestScore = confidence;
          bestMatch = EvidenceMatchResult(
            trip: trip,
            confidenceScore: confidence,
            matchReason:
                'Corroborated trade supply stop at $matchedMerchant for trip on ${trip.date.day}/${trip.date.month}',
            distanceKm: shortestDistKm,
            timeDifference: timeDiff,
            isTradeSupplyMatch: true,
            linkKind: EvidenceLinkKind.corroboration,
            provenance: EvidenceLinkProvenance.inferred,
            associationMethod: 'trade_poi_corroboration',
          );
        }
        continue;
      }

      if (timeDiff > resolvedMaxWindow) {
        continue;
      }

      if (expense.category == ExpenseCategory.fuel) {
        final isGpsWithinThreshold = shortestDistMeters != null &&
            shortestDistMeters <= config.fuelStopGpsThresholdMeters;
        final isTimeWithinThreshold =
            timeDiff <= config.fuelStopTemporalWindow;

        if (isGpsWithinThreshold || isTimeWithinThreshold) {
          double fuelScore;
          String fuelReason;
          if (isGpsWithinThreshold && isTimeWithinThreshold) {
            fuelScore = 0.99;
            fuelReason =
                'Corroborated work trip with fuel stop within ${shortestDistMeters.round()}m of route terminal and ${timeDiff.inMinutes} mins of trip';
          } else if (isGpsWithinThreshold) {
            fuelScore = 0.95;
            fuelReason =
                'Corroborated work trip: fuel stop location within ${shortestDistMeters.round()}m of route endpoint';
          } else {
            fuelScore = 0.90;
            fuelReason =
                'Corroborated work trip: fuel stop timestamp within ${timeDiff.inMinutes} mins of trip';
          }

          if (fuelScore > highestScore) {
            highestScore = fuelScore;
            bestMatch = EvidenceMatchResult(
              trip: trip,
              confidenceScore: fuelScore,
              matchReason: fuelReason,
              distanceKm: shortestDistKm,
              timeDifference: timeDiff,
              linkKind: EvidenceLinkKind.corroboration,
              provenance: EvidenceLinkProvenance.inferred,
              associationMethod: 'fuel_terminal_corroboration',
            );
          }
          continue;
        }
      }

      if (shortestDistMeters == null &&
          timeDiff > config.fuelStopTemporalWindow) {
        continue;
      }

      final spatialRatio = shortestDistMeters != null &&
              config.maxCorroborationDistanceKm > 0
          ? (shortestDistKm / config.maxCorroborationDistanceKm)
              .clamp(0.0, 1.0)
          : 0.5;
      final temporalRatio = resolvedMaxWindow.inMinutes > 0
          ? (timeDiff.inMinutes / resolvedMaxWindow.inMinutes).clamp(0.0, 1.0)
          : 0.0;
      final confidenceScore =
          (1.0 - (0.5 * spatialRatio + 0.5 * temporalRatio) * 0.5)
              .clamp(0.1, 1.0);

      if (confidenceScore > highestScore) {
        highestScore = confidenceScore;
        String reason =
            'Corroborated work trip on ${trip.date.day}/${trip.date.month} within ${timeDiff.inMinutes} mins';
        if (shortestDistMeters != null) {
          reason += ' (${shortestDistKm.toStringAsFixed(1)} km from trip)';
        }

        bestMatch = EvidenceMatchResult(
          trip: trip,
          confidenceScore: confidenceScore,
          matchReason: reason,
          distanceKm: shortestDistKm,
          timeDifference: timeDiff,
          linkKind: EvidenceLinkKind.corroboration,
          provenance: EvidenceLinkProvenance.inferred,
          associationMethod: 'spatial_temporal_proximity',
        );
      }
    }

    return bestMatch;
  }

  /// Batch-computes corroborating matches across [expenses] and [trips].
  /// Deduplicates expenses by `expense.id` and trips by `trip.id` for idempotency (INV-B04),
  /// returning at most one best corroborating match per `(trip.id, expense.id)` pair.
  static List<EvidenceMatchResult> findCorroboratingTrips({
    required List<VehicleExpense> expenses,
    required List<Trip> trips,
    Map<String, ({double lat, double lng})> expenseCoords = const {},
    Duration? maxWindow,
    EvidenceMatchConfig config = EvidenceMatchConfig.urban,
  }) {
    final assessments = evaluateCorroboration(
      expenses: expenses,
      trips: trips,
      expenseCoords: expenseCoords,
      maxWindow: maxWindow,
      config: config,
    );
    final results = <EvidenceMatchResult>[];
    final seenPairs = <String>{};

    for (final assessment in assessments) {
      final match = assessment.match;
      if (match == null) continue;
      final pairKey = '${match.trip.id}:${assessment.expense.id}';
      if (seenPairs.add(pairKey)) {
        results.add(match);
      }
    }

    return results;
  }

  /// Evaluates every deduplicated expense in [expenses] and returns an explicit
  /// [CorroborationAssessment] so uncorroborated receipts are clearly
  /// distinguishable from corroborated ones.
  static List<CorroborationAssessment> evaluateCorroboration({
    required List<VehicleExpense> expenses,
    required List<Trip> trips,
    Map<String, ({double lat, double lng})> expenseCoords = const {},
    Duration? maxWindow,
    EvidenceMatchConfig config = EvidenceMatchConfig.urban,
  }) {
    final uniqueExpenses = <String, VehicleExpense>{};
    for (final expense in expenses) {
      uniqueExpenses.putIfAbsent(expense.id, () => expense);
    }

    final uniqueTrips = <String, Trip>{};
    for (final trip in trips) {
      uniqueTrips.putIfAbsent(trip.id, () => trip);
    }

    final candidateTrips = uniqueTrips.values.toList();
    final assessments = <CorroborationAssessment>[];

    for (final expense in uniqueExpenses.values) {
      if (expense.isDeleted || expense.isVaultOnly) {
        assessments.add(
          CorroborationAssessment(
            expense: expense,
            status: CorroborationStatus.uncorroborated,
            reason: 'deleted_or_vault_only',
          ),
        );
        continue;
      }

      final coords = expenseCoords[expense.id];
      final hasGps = coords != null;
      if (!_isEligibleForCorroboration(expense, hasGps: hasGps)) {
        assessments.add(
          CorroborationAssessment(
            expense: expense,
            status: CorroborationStatus.uncorroborated,
            reason: expense.category == ExpenseCategory.otherBusiness && !hasGps
                ? 'missing_gps_for_other_business'
                : 'ineligible_category',
          ),
        );
        continue;
      }

      final match = findBestCorroboratingTrip(
        expense: expense,
        candidateTrips: candidateTrips,
        receiptLatitude: coords?.lat,
        receiptLongitude: coords?.lng,
        maxWindow: maxWindow,
        config: config,
      );

      if (match != null) {
        assessments.add(
          CorroborationAssessment(
            expense: expense,
            status: CorroborationStatus.corroborated,
            match: match,
            reason: 'corroborated',
          ),
        );
      } else {
        assessments.add(
          CorroborationAssessment(
            expense: expense,
            status: CorroborationStatus.uncorroborated,
            reason: 'no_matching_trip_within_thresholds',
          ),
        );
      }
    }

    return assessments;
  }

  static bool _isEligibleForCorroboration(
    VehicleExpense expense, {
    required bool hasGps,
  }) {
    switch (expense.category) {
      case ExpenseCategory.fuel:
      case ExpenseCategory.maintenanceTyres:
      case ExpenseCategory.tollsParking:
      case ExpenseCategory.toolsMaterials:
        return true;
      case ExpenseCategory.otherBusiness:
        return hasGps;
      case ExpenseCategory.rego:
      case ExpenseCategory.insurance:
      case ExpenseCategory.interest:
        return false;
    }
  }

  static List<Trip> _filterEligibleTrips({
    required VehicleExpense expense,
    required List<Trip> candidateTrips,
    required Duration maxWindow,
  }) {
    final expenseTime = expense.date;
    final vehicleId = expense.vehicleId;

    return candidateTrips.where((t) {
      if (t.isDeleted) return false;
      if (t.vehicleId != vehicleId) return false;
      if (t.classification == TripClassification.personal) return false;

      final isSameDay = t.date.year == expenseTime.year &&
          t.date.month == expenseTime.month &&
          t.date.day == expenseTime.day;
      final diff = t.date.difference(expenseTime).abs();
      return isSameDay || diff <= maxWindow;
    }).toList();
  }

  static double? _shortestDistanceMeters({
    required double? receiptLat,
    required double? receiptLng,
    required double? tripEndLat,
    required double? tripEndLng,
    required double? tripStartLat,
    required double? tripStartLng,
  }) {
    if (receiptLat == null || receiptLng == null) return null;

    double? shortest;
    if (tripEndLat != null && tripEndLng != null) {
      shortest = Wgs84GeodesicEngine.calculateDistanceMeters(
        lat1: receiptLat,
        lon1: receiptLng,
        lat2: tripEndLat,
        lon2: tripEndLng,
      );
    }

    if (tripStartLat != null && tripStartLng != null) {
      final startDist = Wgs84GeodesicEngine.calculateDistanceMeters(
        lat1: receiptLat,
        lon1: receiptLng,
        lat2: tripStartLat,
        lon2: tripStartLng,
      );
      if (shortest == null || startDist < shortest) {
        shortest = startDist;
      }
    }

    return shortest;
  }

  static String? _resolveTradeSupplyMerchant({
    required VehicleExpense expense,
    required Trip trip,
  }) {
    final destPoi = TradePoiResolver.resolve(trip.destinationAddress);
    final origPoi = TradePoiResolver.resolve(trip.originAddress);
    final purposePoi = TradePoiResolver.resolve(trip.purpose);
    final isTradeSupplyStop = destPoi != null ||
        origPoi != null ||
        purposePoi != null ||
        _isTradeMerchantText(trip.destinationAddress) ||
        _isTradeMerchantText(trip.purpose);

    final isSupplyExpense = expense.category == ExpenseCategory.toolsMaterials ||
        _isTradeMerchantText(expense.notes) ||
        _isTradeMerchantText(expense.receiptAudit?.ocrMerchant);

    if (!isTradeSupplyStop || !isSupplyExpense) return null;

    return destPoi?.merchantName ??
        origPoi?.merchantName ??
        purposePoi?.merchantName ??
        'Trade Hardware Supplier';
  }

  static bool _isTradeMerchantText(String? text) {
    if (text == null || text.trim().isEmpty) return false;
    final lower = text.toLowerCase();
    return lower.contains('bunnings') ||
        lower.contains('reece') ||
        lower.contains('mitre 10') ||
        lower.contains('bowens') ||
        lower.contains('tradelink') ||
        lower.contains('total tools') ||
        lower.contains('sydney tools') ||
        lower.contains('stratco') ||
        lower.contains('middy');
  }
}

/// Alias for SpatioTemporalMatcherService to support either naming cleanly
typedef SpatioTemporalMatcherService = EvidenceAutoMatchEngine;
