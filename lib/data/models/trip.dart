import 'vehicle.dart';

enum TripClassification {
  business,
  personal,
  unclassified;

  String get displayName {
    switch (this) {
      case TripClassification.business:
        return 'Business';
      case TripClassification.personal:
        return 'Personal';
      case TripClassification.unclassified:
        return 'Unclassified';
    }
  }
}

enum EvidenceLinkKind { deduction, corroboration }

enum EvidenceLinkProvenance { inferred, confirmed }

/// Link entity in the Evidence Graph joining Trips to JobSites, Expenses, or AuditEvidence.
class TripEvidenceLink {
  final String id;
  final String tripId;
  final String? jobSiteId;
  final String? expenseId;
  final String? evidenceId;
  final double confidenceScore;
  final String associationMethod;
  final EvidenceLinkKind linkKind;
  final EvidenceLinkProvenance provenance;
  final DateTime linkedAt;

  TripEvidenceLink({
    required this.id,
    required this.tripId,
    this.jobSiteId,
    this.expenseId,
    this.evidenceId,
    this.confidenceScore = 1.0,
    this.associationMethod = 'manual_user',
    this.linkKind = EvidenceLinkKind.deduction,
    EvidenceLinkProvenance? provenance,
    DateTime? linkedAt,
  })  : provenance = provenance ??
            (associationMethod == 'manual_user'
                ? EvidenceLinkProvenance.confirmed
                : EvidenceLinkProvenance.inferred),
        linkedAt = linkedAt ?? DateTime.now();

  TripEvidenceLink copyWith({
    String? id,
    String? tripId,
    String? jobSiteId,
    String? expenseId,
    String? evidenceId,
    double? confidenceScore,
    String? associationMethod,
    EvidenceLinkKind? linkKind,
    EvidenceLinkProvenance? provenance,
    DateTime? linkedAt,
  }) {
    return TripEvidenceLink(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      jobSiteId: jobSiteId ?? this.jobSiteId,
      expenseId: expenseId ?? this.expenseId,
      evidenceId: evidenceId ?? this.evidenceId,
      confidenceScore: confidenceScore ?? this.confidenceScore,
      associationMethod: associationMethod ?? this.associationMethod,
      linkKind: linkKind ?? this.linkKind,
      provenance: provenance ?? this.provenance,
      linkedAt: linkedAt ?? this.linkedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tripId': tripId,
        'jobSiteId': jobSiteId,
        'expenseId': expenseId,
        'evidenceId': evidenceId,
        'confidenceScore': confidenceScore,
        'associationMethod': associationMethod,
        'linkKind': linkKind.name,
        'provenance': provenance.name,
        'linkedAt': linkedAt.toIso8601String(),
      };

  factory TripEvidenceLink.fromJson(Map<String, dynamic> json) {
    final associationMethod = (json['associationMethod'] ??
        json['association_method'] ??
        'manual_user') as String;

    final rawLinkKind = json['linkKind'] ?? json['link_kind'];
    final linkKind = EvidenceLinkKind.values.firstWhere(
      (k) => k.name == rawLinkKind,
      orElse: () => EvidenceLinkKind.deduction,
    );

    final rawProvenance = json['provenance'];
    final provenance = EvidenceLinkProvenance.values.firstWhere(
      (p) => p.name == rawProvenance,
      orElse: () => associationMethod == 'manual_user'
          ? EvidenceLinkProvenance.confirmed
          : EvidenceLinkProvenance.inferred,
    );

    return TripEvidenceLink(
      id: json['id'] as String,
      tripId: json['tripId'] as String? ?? json['trip_id'] as String? ?? '',
      jobSiteId: json['jobSiteId'] as String? ?? json['job_site_id'] as String?,
      expenseId: json['expenseId'] as String? ?? json['expense_id'] as String?,
      evidenceId:
          json['evidenceId'] as String? ?? json['evidence_id'] as String?,
      confidenceScore:
          ((json['confidenceScore'] ?? json['confidence_score']) as num?)
                  ?.toDouble() ??
              1.0,
      associationMethod: associationMethod,
      linkKind: linkKind,
      provenance: provenance,
      linkedAt: json['linkedAt'] != null
          ? DateTime.tryParse(json['linkedAt'] as String)
          : (json['linked_at'] != null
              ? DateTime.tryParse(json['linked_at'] as String)
              : null),
    );
  }
}

/// Core Trip Entity conforming to Layer 1 (TRIPS):
/// - Vehicle
/// - Distance
/// - Date
/// - Purpose
/// - Odometer
/// - Tax Method (CPK vs Logbook isolation)
/// - Evidence Source (Auto telemetry vs manual)
class Trip {
  final String id;
  // Local sync checkpoint, never included in the cloud review or exports.
  final String? syncedDigest;
  final String? serverVersion;
  final String vehicleId;
  final double distanceKm;
  final DateTime date;
  final String purpose;
  final double startOdometer;
  final double endOdometer;
  final TripClassification classification;
  final String? originAddress;
  final String? destinationAddress;
  final List<String>
      linkedExpenseIds; // Evidence Graph: Connected expenses (Fuel, Bunnings, Tolls)
  final String? clientDedupId; // Idempotency Key (Prevents duplicate syncs)
  final DateTime? deletedAt; // Soft Delete support
  final TaxMethod taxMethod; // Isolated tax scheme: centsPerKm vs logbook
  final String
      evidenceSource; // 'auto_telemetry', 'bluetooth_auto', 'manual_retroactive'
  final String?
      jobReference; // Evidence Link: Client site, Job ID, or Invoice ref

  final String? jobId;
  final Map<String, dynamic> review;
  final String? routePolyline;
  final Map<String, dynamic>? detectedPoi;
  final bool isPassengerUnverified;
  final double? startLat;
  final double? startLng;
  final double? endLat;
  final double? endLng;
  final DateTime? enteredEndDate;
  DateTime? get recordedEndDate => enteredEndDate ?? stoppedAt;
  final DateTime? stoppedAt;
  final int? stoppedDuration; // in seconds
  final List<TripEvidenceLink> evidenceLinks;

  double? get startLatitude => startLat;
  double? get startLongitude => startLng;
  double? get endLatitude => endLat;
  double? get endLongitude => endLng;
  double? get originLat => startLat;
  double? get originLng => startLng;
  double? get destLat => endLat;
  double? get destLng => endLng;

  /// Full captured distance is retained; only confirmed business distance is counted.
  double get businessDistanceKm {
    if (!isBusiness || isDeleted) return 0;
    final value = review['businessKm'];
    return value is num && value.isFinite
        ? value.toDouble().clamp(0.0, distanceKm)
        : distanceKm;
  }

  bool get isMixed => isBusiness && businessDistanceKm < distanceKm;
  String get useLabel => isMixed
      ? 'Mixed'
      : isBusiness
          ? 'Business'
          : classification.displayName;
  bool get shareRoute => isBusiness && !isMixed;

  Trip({
    required this.id,
    this.syncedDigest,
    this.serverVersion,
    required this.vehicleId,
    double distanceKm = 0.0,
    required this.date,
    required this.purpose,
    this.startOdometer = 0.0,
    this.endOdometer = 0.0,
    this.classification = TripClassification.business,
    this.originAddress,
    this.destinationAddress,
    List<String>? linkedExpenseIds,
    this.clientDedupId,
    this.deletedAt,
    this.taxMethod = TaxMethod.centsPerKm,
    this.evidenceSource = 'auto_telemetry',
    this.jobReference,
    this.jobId,
    this.routePolyline,
    this.detectedPoi,
    this.isPassengerUnverified = false,
    double? startLat,
    double? startLng,
    double? endLat,
    double? endLng,
    double? originLat,
    double? originLng,
    double? destLat,
    double? destLng,
    this.enteredEndDate,
    this.stoppedAt,
    this.stoppedDuration,
    List<TripEvidenceLink>? evidenceLinks,
    Map<String, dynamic> review = const {},
  })  : startLat = startLat ?? originLat,
        startLng = startLng ?? originLng,
        endLat = endLat ?? destLat,
        endLng = endLng ?? destLng,
        evidenceLinks = evidenceLinks ?? const [],
        review = Map.unmodifiable(review),
        distanceKm = distanceKm < 0.0 ? 0.0 : distanceKm,
        assert(
          (startOdometer == 0.0 && endOdometer == 0.0) ||
              endOdometer >= startOdometer,
          'End odometer cannot be less than start odometer',
        ),
        linkedExpenseIds = linkedExpenseIds ?? [];

  bool get isBusiness => classification == TripClassification.business;
  bool get isDeleted => deletedAt != null;

  /// Cloud backups omit device telemetry and redact private addresses.
  Trip retainingDeviceData(Trip local) {
    if (id != local.id || vehicleId != local.vehicleId || isDeleted) {
      return this;
    }
    return copyWith(
      routePolyline: local.routePolyline,
      detectedPoi: local.detectedPoi,
      startLat: local.startLat,
      startLng: local.startLng,
      endLat: local.endLat,
      endLng: local.endLng,
      stoppedAt: local.stoppedAt,
      stoppedDuration: local.stoppedDuration,
      isPassengerUnverified: local.isPassengerUnverified,
      originAddress:
          originAddress == 'Personal Location' ? local.originAddress : null,
      destinationAddress: destinationAddress == 'Personal Destination'
          ? local.destinationAddress
          : null,
    );
  }

  Trip copyWith({
    String? id,
    String? syncedDigest,
    String? serverVersion,
    String? vehicleId,
    double? distanceKm,
    DateTime? date,
    String? purpose,
    double? startOdometer,
    double? endOdometer,
    TripClassification? classification,
    String? originAddress,
    String? destinationAddress,
    List<String>? linkedExpenseIds,
    String? clientDedupId,
    DateTime? deletedAt,
    TaxMethod? taxMethod,
    String? evidenceSource,
    String? jobReference,
    String? jobId,
    bool clearJob = false,
    String? routePolyline,
    Map<String, dynamic>? detectedPoi,
    bool? isPassengerUnverified,
    double? startLat,
    double? startLng,
    double? endLat,
    double? endLng,
    DateTime? enteredEndDate,
    DateTime? stoppedAt,
    int? stoppedDuration,
    List<TripEvidenceLink>? evidenceLinks,
    Map<String, dynamic>? review,
  }) {
    return Trip(
      id: id ?? this.id,
      syncedDigest: syncedDigest ?? this.syncedDigest,
      serverVersion: serverVersion ?? this.serverVersion,
      vehicleId: vehicleId ?? this.vehicleId,
      distanceKm: distanceKm ?? this.distanceKm,
      date: date ?? this.date,
      purpose: purpose ?? this.purpose,
      startOdometer: startOdometer ?? this.startOdometer,
      endOdometer: endOdometer ?? this.endOdometer,
      classification: classification ?? this.classification,
      originAddress: originAddress ?? this.originAddress,
      destinationAddress: destinationAddress ?? this.destinationAddress,
      linkedExpenseIds: linkedExpenseIds ?? this.linkedExpenseIds,
      clientDedupId: clientDedupId ?? this.clientDedupId,
      deletedAt: deletedAt ?? this.deletedAt,
      taxMethod: taxMethod ?? this.taxMethod,
      evidenceSource: evidenceSource ?? this.evidenceSource,
      jobReference: clearJob ? null : (jobReference ?? this.jobReference),
      jobId: clearJob ? null : (jobId ?? this.jobId),
      routePolyline: routePolyline ?? this.routePolyline,
      detectedPoi: detectedPoi ?? this.detectedPoi,
      isPassengerUnverified:
          isPassengerUnverified ?? this.isPassengerUnverified,
      startLat: startLat ?? this.startLat,
      startLng: startLng ?? this.startLng,
      endLat: endLat ?? this.endLat,
      endLng: endLng ?? this.endLng,
      enteredEndDate: enteredEndDate ?? this.enteredEndDate,
      stoppedAt: stoppedAt ?? this.stoppedAt,
      stoppedDuration: stoppedDuration ?? this.stoppedDuration,
      evidenceLinks: evidenceLinks ?? this.evidenceLinks,
      review: review ??
          (this.review.isNotEmpty &&
                  classification != null &&
                  classification != this.classification
              ? {
                  ...this.review,
                  'businessKm': classification == TripClassification.business
                      ? distanceKm ?? this.distanceKm
                      : 0.0
                }
              : this.review),
    );
  }

  Map<String, dynamic> toMap() => toJson();

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (syncedDigest != null) 'syncedDigest': syncedDigest,
      if (serverVersion != null) 'serverVersion': serverVersion,
      'vehicleId': vehicleId,
      'distanceKm': distanceKm,
      'date': date.toIso8601String(),
      'purpose': purpose,
      'startOdometer': startOdometer,
      'endOdometer': endOdometer,
      'classification': classification.name,
      'originAddress': originAddress,
      'destinationAddress': destinationAddress,
      'linkedExpenseIds': linkedExpenseIds,
      'clientDedupId': clientDedupId,
      'deletedAt': deletedAt?.toIso8601String(),
      'taxMethod': taxMethod.name,
      'evidenceSource': evidenceSource,
      'jobReference': jobReference,
      'jobId': jobId,
      'routePolyline': routePolyline,
      'detectedPoi': detectedPoi,
      'isPassengerUnverified': isPassengerUnverified,
      'startLat': startLat,
      'startLng': startLng,
      'endLat': endLat,
      'endLng': endLng,
      'enteredEndDate': enteredEndDate?.toIso8601String(),
      'stoppedAt': stoppedAt?.toIso8601String(),
      'stoppedDuration': stoppedDuration,
      'evidenceLinks': evidenceLinks.map((e) => e.toJson()).toList(),
      'review': review,
    };
  }

  factory Trip.fromJson(Map<String, dynamic> json) {
    TaxMethod resolvedTaxMethod = TaxMethod.centsPerKm;
    final rawMethod = json['taxMethod'] ?? json['tax_method'];
    if (rawMethod != null) {
      resolvedTaxMethod = TaxMethod.values.firstWhere(
        (m) => m.name == rawMethod,
        orElse: () => TaxMethod.centsPerKm,
      );
    }

    final rawDist =
        ((json['distanceKm'] ?? json['distance_km']) as num?)?.toDouble() ??
            0.0;
    final clampedDist = rawDist < 0.0 ? 0.0 : rawDist;

    final startOdo = ((json['startOdometer'] ?? json['start_odometer']) as num?)
            ?.toDouble() ??
        0.0;
    final endOdo =
        ((json['endOdometer'] ?? json['end_odometer']) as num?)?.toDouble() ??
            0.0;

    final review =
        Map<String, dynamic>.from((json['review'] as Map?) ?? const {});
    final syncedEndDate = review.remove('journeyEndDate');
    return Trip(
      id: json['id'] as String,
      syncedDigest: json['syncedDigest'] as String?,
      serverVersion: (json['serverVersion'] ?? json['updated_at']) as String?,
      vehicleId: (json['vehicleId'] ?? json['vehicle_id']) as String,
      distanceKm: clampedDist,
      date: DateTime.parse(json['date'] as String),
      purpose: json['purpose'] as String? ?? '',
      startOdometer: startOdo,
      endOdometer: endOdo,
      classification: TripClassification.values.firstWhere(
        (c) => c.name == json['classification'],
        orElse: () => TripClassification.unclassified,
      ),
      originAddress:
          (json['originAddress'] ?? json['origin_address']) as String?,
      destinationAddress: (json['destinationAddress'] ??
          json['destination_address']) as String?,
      linkedExpenseIds: (json['linkedExpenseIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      clientDedupId:
          (json['clientDedupId'] ?? json['client_dedup_id']) as String?,
      deletedAt: json['deletedAt'] != null
          ? DateTime.tryParse(json['deletedAt'] as String)
          : (json['deleted_at'] != null
              ? DateTime.tryParse(json['deleted_at'] as String)
              : null),
      taxMethod: resolvedTaxMethod,
      evidenceSource: (json['evidenceSource'] ??
          json['evidence_source'] ??
          'auto_telemetry') as String,
      jobReference: (json['jobReference'] ?? json['job_reference']) as String?,
      jobId: (json['jobId'] ?? json['job_id']) as String?,
      routePolyline:
          (json['routePolyline'] ?? json['route_polyline']) as String?,
      detectedPoi: (json['detectedPoi'] ?? json['detected_poi']) != null
          ? Map<String, dynamic>.from(
              (json['detectedPoi'] ?? json['detected_poi']) as Map)
          : null,
      isPassengerUnverified: (json['isPassengerUnverified'] ??
              json['is_passenger_unverified']) as bool? ??
          false,
      startLat: ((json['startLat'] ??
              json['start_lat'] ??
              json['startLatitude'] ??
              json['start_latitude']) as num?)
          ?.toDouble(),
      startLng: ((json['startLng'] ??
              json['start_lng'] ??
              json['startLongitude'] ??
              json['start_longitude']) as num?)
          ?.toDouble(),
      endLat: ((json['endLat'] ??
              json['end_lat'] ??
              json['endLatitude'] ??
              json['end_latitude']) as num?)
          ?.toDouble(),
      endLng: ((json['endLng'] ??
              json['end_lng'] ??
              json['endLongitude'] ??
              json['end_longitude']) as num?)
          ?.toDouble(),
      enteredEndDate: DateTime.tryParse(
          (json['enteredEndDate'] ?? syncedEndDate)?.toString() ?? ''),
      stoppedAt: json['stoppedAt'] != null
          ? DateTime.tryParse(json['stoppedAt'] as String)
          : (json['stopped_at'] != null
              ? DateTime.tryParse(json['stopped_at'] as String)
              : null),
      stoppedDuration:
          (json['stoppedDuration'] ?? json['stopped_duration']) as int?,
      evidenceLinks: (json['evidenceLinks'] as List<dynamic>?)
              ?.map((e) => TripEvidenceLink.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      review: review,
    );
  }
}
