import '../../data/models/vehicle.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../data/models/trip.dart';

/// Passive ingestion source detected from forwarded toll statements or
/// tradie job-management invoice emails.
enum PassiveIngestionSource {
  linktToll,
  etagToll,
  eastLinkToll,
  serviceM8Invoice,
  tradifyInvoice,
  simproInvoice,
  genericEmail;

  String get displayName {
    switch (this) {
      case PassiveIngestionSource.linktToll:
        return 'Linkt';
      case PassiveIngestionSource.etagToll:
        return 'e-TAG';
      case PassiveIngestionSource.eastLinkToll:
        return 'EastLink';
      case PassiveIngestionSource.serviceM8Invoice:
        return 'ServiceM8';
      case PassiveIngestionSource.tradifyInvoice:
        return 'Tradify';
      case PassiveIngestionSource.simproInvoice:
        return 'Simpro';
      case PassiveIngestionSource.genericEmail:
        return 'Email';
    }
  }

  /// Clear provenance label distinguishing inferred passive evidence from
  /// user-confirmed or live GPS telemetry records.
  String get inferredBadgeLabel => 'Inferred from $displayName';

  /// Stored on [Trip.evidenceSource] when a candidate is promoted to a Trip.
  String get evidenceSourceTag {
    switch (this) {
      case PassiveIngestionSource.linktToll:
        return 'passive_linkt_toll';
      case PassiveIngestionSource.etagToll:
        return 'passive_etag_toll';
      case PassiveIngestionSource.eastLinkToll:
        return 'passive_eastlink_toll';
      case PassiveIngestionSource.serviceM8Invoice:
        return 'passive_servicem8_invoice';
      case PassiveIngestionSource.tradifyInvoice:
        return 'passive_tradify_invoice';
      case PassiveIngestionSource.simproInvoice:
        return 'passive_simpro_invoice';
      case PassiveIngestionSource.genericEmail:
        return 'passive_generic_email';
    }
  }

  bool get isToll =>
      this == PassiveIngestionSource.linktToll ||
      this == PassiveIngestionSource.etagToll ||
      this == PassiveIngestionSource.eastLinkToll;

  bool get isJobInvoice =>
      this == PassiveIngestionSource.serviceM8Invoice ||
      this == PassiveIngestionSource.tradifyInvoice ||
      this == PassiveIngestionSource.simproInvoice;
}

/// Lifecycle state machine for a passively ingested trip candidate.
enum PassiveCandidateStatus {
  pendingReview,
  autoApproved,
  userApproved,
  dismissed,
}

/// Immutable trip candidate inferred from a passive email source
/// (toll statement or tradie job invoice).
@immutable
class PassiveTripCandidate {
  final String id;
  final PassiveIngestionSource source;
  final DateTime date;
  final String originLabel;
  final String destinationLabel;
  final double estimatedDistanceKm;
  final double amountAud;
  final String merchantOrClientName;
  final String? jobReference;
  final double confidenceScore;
  final TripClassification suggestedClassification;
  final PassiveCandidateStatus status;
  final double estimatedTaxBackAud;
  final String rawReferenceId;
  final String? notes;

  const PassiveTripCandidate({
    required this.id,
    required this.source,
    required this.date,
    required this.originLabel,
    required this.destinationLabel,
    required this.estimatedDistanceKm,
    required this.amountAud,
    required this.merchantOrClientName,
    this.jobReference,
    required this.confidenceScore,
    required this.suggestedClassification,
    required this.status,
    required this.estimatedTaxBackAud,
    required this.rawReferenceId,
    this.notes,
  });

  PassiveTripCandidate copyWith({
    String? id,
    PassiveIngestionSource? source,
    DateTime? date,
    String? originLabel,
    String? destinationLabel,
    double? estimatedDistanceKm,
    double? amountAud,
    String? merchantOrClientName,
    String? jobReference,
    double? confidenceScore,
    TripClassification? suggestedClassification,
    PassiveCandidateStatus? status,
    double? estimatedTaxBackAud,
    String? rawReferenceId,
    String? notes,
  }) {
    return PassiveTripCandidate(
      id: id ?? this.id,
      source: source ?? this.source,
      date: date ?? this.date,
      originLabel: originLabel ?? this.originLabel,
      destinationLabel: destinationLabel ?? this.destinationLabel,
      estimatedDistanceKm: estimatedDistanceKm ?? this.estimatedDistanceKm,
      amountAud: amountAud ?? this.amountAud,
      merchantOrClientName: merchantOrClientName ?? this.merchantOrClientName,
      jobReference: jobReference ?? this.jobReference,
      confidenceScore: confidenceScore ?? this.confidenceScore,
      suggestedClassification:
          suggestedClassification ?? this.suggestedClassification,
      status: status ?? this.status,
      estimatedTaxBackAud: estimatedTaxBackAud ?? this.estimatedTaxBackAud,
      rawReferenceId: rawReferenceId ?? this.rawReferenceId,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'source': source.name,
        'date': date.toIso8601String(),
        'originLabel': originLabel,
        'destinationLabel': destinationLabel,
        'estimatedDistanceKm': estimatedDistanceKm,
        'amountAud': amountAud,
        'merchantOrClientName': merchantOrClientName,
        'jobReference': jobReference,
        'confidenceScore': confidenceScore,
        'suggestedClassification': suggestedClassification.name,
        'status': status.name,
        'estimatedTaxBackAud': estimatedTaxBackAud,
        'rawReferenceId': rawReferenceId,
        'notes': notes,
      };

  factory PassiveTripCandidate.fromJson(Map<String, dynamic> json) {
    final source = PassiveIngestionSource.values.firstWhere(
      (s) => s.name == json['source'],
      orElse: () => PassiveIngestionSource.genericEmail,
    );
    final classification = TripClassification.values.firstWhere(
      (c) => c.name == json['suggestedClassification'],
      orElse: () => TripClassification.business,
    );
    final status = PassiveCandidateStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => PassiveCandidateStatus.pendingReview,
    );
    return PassiveTripCandidate(
      id: json['id'] as String,
      source: source,
      date: DateTime.parse(json['date'] as String),
      originLabel: json['originLabel'] as String,
      destinationLabel: json['destinationLabel'] as String,
      estimatedDistanceKm: (json['estimatedDistanceKm'] as num).toDouble(),
      amountAud: (json['amountAud'] as num).toDouble(),
      merchantOrClientName: json['merchantOrClientName'] as String,
      jobReference: json['jobReference'] as String?,
      confidenceScore: (json['confidenceScore'] as num).toDouble(),
      suggestedClassification: classification,
      status: status,
      estimatedTaxBackAud: (json['estimatedTaxBackAud'] as num).toDouble(),
      rawReferenceId: json['rawReferenceId'] as String,
      notes: json['notes'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PassiveTripCandidate &&
        other.id == id &&
        other.source == source &&
        other.date == date &&
        other.originLabel == originLabel &&
        other.destinationLabel == destinationLabel &&
        other.estimatedDistanceKm == estimatedDistanceKm &&
        other.amountAud == amountAud &&
        other.merchantOrClientName == merchantOrClientName &&
        other.jobReference == jobReference &&
        other.confidenceScore == confidenceScore &&
        other.suggestedClassification == suggestedClassification &&
        other.status == status &&
        other.estimatedTaxBackAud == estimatedTaxBackAud &&
        other.rawReferenceId == rawReferenceId &&
        other.notes == notes;
  }

  @override
  int get hashCode => Object.hash(
        id,
        source,
        date,
        originLabel,
        destinationLabel,
        estimatedDistanceKm,
        amountAud,
        merchantOrClientName,
        jobReference,
        confidenceScore,
        suggestedClassification,
        status,
        estimatedTaxBackAud,
        rawReferenceId,
        notes,
      );
}

/// Pair returned when a [PassiveTripCandidate] is approved and converted
/// into a first-class [Trip] ledger record.
@immutable
class PassiveCandidateApprovalResult {
  final PassiveTripCandidate candidate;
  final Trip trip;

  const PassiveCandidateApprovalResult({
    required this.candidate,
    required this.trip,
  });
}

/// Pure, deterministic service for zero-friction passive trip ingestion from
/// Australian toll statements (Linkt, e-TAG, EastLink) and tradie job-management
/// invoices (ServiceM8, Tradify, Simpro).
class PassiveTripIngestionService {
  const PassiveTripIngestionService();

  static const double autoApproveThreshold = 0.85;
  static const Duration dedupWindow = Duration(minutes: 45);
  static const double defaultTollDistanceKm = 12.0;
  static const double defaultJobDistanceKm = 15.0;

  static const Map<String, int> _monthLookup = {
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };

  static const Map<String, double> _corridorKmEstimates = {
    'm7': 18.0,
    'westlink': 18.0,
    'eastlink': 16.0,
    'westconnex': 14.0,
    'citylink': 12.0,
    'burnley tunnel': 12.0,
    'domain tunnel': 12.0,
    'm2': 13.0,
    'hills m2': 13.0,
    'northconnex': 9.0,
    'lane cove tunnel': 8.0,
    'harbour bridge': 8.0,
    'harbour tunnel': 8.0,
    'gateway': 15.0,
    'clem7': 9.0,
    'airportlink': 10.0,
    'legacy way': 9.0,
  };

  /// Classifies an inbound email's passive source using sender domain first,
  /// then subject and body signals.
  PassiveIngestionSource detectSource({
    required String fromAddress,
    required String subject,
    required String bodyText,
  }) {
    final from = fromAddress.toLowerCase();
    final subj = subject.toLowerCase();
    final body = bodyText.toLowerCase();

    // 1. Sender domain / address has highest signal.
    final fromMatch = _matchSourceText(from);
    if (fromMatch != null) return fromMatch;

    // 2. Subject line cues.
    final subjMatch = _matchSourceText(subj);
    if (subjMatch != null) return subjMatch;

    // 3. Body text cues.
    final bodyMatch = _matchSourceText(body);
    if (bodyMatch != null) return bodyMatch;

    return PassiveIngestionSource.genericEmail;
  }

  PassiveIngestionSource? _matchSourceText(String text) {
    if (text.contains('linkt') ||
        text.contains('citylink') ||
        text.contains('transurban')) {
      return PassiveIngestionSource.linktToll;
    }
    if (text.contains('eastlink')) {
      return PassiveIngestionSource.eastLinkToll;
    }
    if (text.contains('e-tag') ||
        text.contains('etag') ||
        text.contains('mye-toll') ||
        text.contains('myetoll') ||
        text.contains('e-toll')) {
      return PassiveIngestionSource.etagToll;
    }
    if (text.contains('servicem8')) {
      return PassiveIngestionSource.serviceM8Invoice;
    }
    if (text.contains('tradify')) {
      return PassiveIngestionSource.tradifyInvoice;
    }
    if (text.contains('simpro')) {
      return PassiveIngestionSource.simproInvoice;
    }
    return null;
  }

  /// Parses an inbound email into deduplicated [PassiveTripCandidate] records.
  ///
  /// - Toll emails (Linkt / e-TAG / EastLink) can yield multiple trip candidates
  ///   (one per toll line).
  /// - Job invoice emails (ServiceM8 / Tradify / Simpro) yield a trip candidate
  ///   when job/site/amount signals are present.
  /// - Deduplicates against active [existingTrips] (±45 min window, same-day
  ///   destination substring match, or same-day job reference match).
  /// - Routes confidence >= 0.85 to [PassiveCandidateStatus.autoApproved] and
  ///   < 0.85 to [PassiveCandidateStatus.pendingReview].
  List<PassiveTripCandidate> parseInboundEmail({
    required String fromAddress,
    required String subject,
    required String bodyText,
    required List<Trip> existingTrips,
    double marginalTaxRate = 0.325,
  }) {
    final source = detectSource(
      fromAddress: fromAddress,
      subject: subject,
      bodyText: bodyText,
    );

    final activeTrips = existingTrips.where((t) => !t.isDeleted).toList();
    final rawCandidates = <PassiveTripCandidate>[];

    if (source.isToll) {
      rawCandidates.addAll(
        _parseTollLines(
          source: source,
          bodyText: bodyText,
          marginalTaxRate: marginalTaxRate,
        ),
      );
    } else if (source.isJobInvoice) {
      final jobCandidate = _parseJobInvoice(
        source: source,
        subject: subject,
        bodyText: bodyText,
        marginalTaxRate: marginalTaxRate,
      );
      if (jobCandidate != null) {
        rawCandidates.add(jobCandidate);
      }
    } else {
      // Generic email: attempt toll line extraction first, then job invoice cues.
      final tollHits = _parseTollLines(
        source: source,
        bodyText: bodyText,
        marginalTaxRate: marginalTaxRate,
      );
      if (tollHits.isNotEmpty) {
        rawCandidates.addAll(tollHits);
      } else {
        final jobHit = _parseJobInvoice(
          source: source,
          subject: subject,
          bodyText: bodyText,
          marginalTaxRate: marginalTaxRate,
        );
        if (jobHit != null) {
          rawCandidates.add(jobHit);
        }
      }
    }

    final deduplicated = <PassiveTripCandidate>[];
    for (final candidate in rawCandidates) {
      if (!_isDuplicateOfExisting(candidate, activeTrips)) {
        deduplicated.add(candidate);
      }
    }

    return List.unmodifiable(deduplicated);
  }

  /// Approves a passive candidate and converts it into a [Trip] with explicit
  /// passive provenance in both [Trip.evidenceSource] and [Trip.purpose].
  PassiveCandidateApprovalResult approveCandidate(
    PassiveTripCandidate c, {
    required TripClassification classification,
    String vehicleId = 'default_vehicle',
    TaxMethod taxMethod = TaxMethod.centsPerKm,
  }) {
    final updatedCandidate = c.copyWith(
      status: PassiveCandidateStatus.userApproved,
      suggestedClassification: classification,
    );

    final refSuffix =
        (c.jobReference != null && c.jobReference!.trim().isNotEmpty)
            ? ' • ${c.jobReference!.trim()}'
            : '';
    final purpose =
        '${c.destinationLabel} (${c.source.inferredBadgeLabel}$refSuffix)';

    final trip = Trip(
      id: 'trip_passive_${c.id}',
      vehicleId: vehicleId,
      taxMethod: taxMethod,
      distanceKm: c.estimatedDistanceKm,
      date: c.date,
      purpose: purpose,
      classification: classification,
      originAddress: c.originLabel,
      destinationAddress: c.destinationLabel,
      clientDedupId: 'passive_${c.rawReferenceId}',
      evidenceSource: c.source.evidenceSourceTag,
      jobReference: c.jobReference,
      review: {
        'passiveCandidateId': c.id,
        'passiveSource': c.source.name,
        'confidenceScore': c.confidenceScore,
        'amountAud': c.amountAud,
        'provenance': 'user_approved_passive',
      },
    );

    return PassiveCandidateApprovalResult(
      candidate: updatedCandidate,
      trip: trip,
    );
  }

  /// Dismisses a passive candidate so it will not be promoted into the logbook.
  PassiveTripCandidate dismissCandidate(PassiveTripCandidate c) {
    return c.copyWith(status: PassiveCandidateStatus.dismissed);
  }

  /// Computes estimated ATO tax-back in AUD using the active FY cents-per-km
  /// rate and the tradie's marginal tax rate.
  double computeEstimatedTaxBackAud({
    required double estimatedDistanceKm,
    required double marginalTaxRate,
  }) {
    final raw =
        estimatedDistanceKm * AppConstants.centsPerKmRate2026 * marginalTaxRate;
    return (raw * 100).round() / 100.0;
  }

  // ---------------------------------------------------------------------------
  // Toll Statement Parsing
  // ---------------------------------------------------------------------------

  List<PassiveTripCandidate> _parseTollLines({
    required PassiveIngestionSource source,
    required String bodyText,
    required double marginalTaxRate,
  }) {
    final results = <PassiveTripCandidate>[];
    final lines = bodyText.split(RegExp(r'\r?\n'));
    var lineIndex = 0;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final parsedDate = _extractDate(line);
      final parsedAmount = _extractAmount(line);
      if (parsedDate == null || parsedAmount == null) continue;

      lineIndex++;
      final routeInfo = _extractTollRoute(
        line: line,
        dateToken: parsedDate.matchedText,
        amountToken: parsedAmount.matchedText,
      );

      final distanceKm = _estimateTollDistanceKm(
        routeText:
            '${routeInfo.corridor} ${routeInfo.origin} ${routeInfo.destination}',
        amountAud: parsedAmount.amount,
      );

      final confidence = _scoreTollConfidence(
        source: source,
        hasExplicitOriginAndDest: routeInfo.hasExplicitPair,
      );

      final status = confidence >= autoApproveThreshold
          ? PassiveCandidateStatus.autoApproved
          : PassiveCandidateStatus.pendingReview;

      final taxBack = computeEstimatedTaxBackAud(
        estimatedDistanceKm: distanceKm,
        marginalTaxRate: marginalTaxRate,
      );

      final rawRef = _buildRawRef(
        prefix: source.name,
        date: parsedDate.date,
        label: '${routeInfo.origin}_${routeInfo.destination}_$lineIndex',
      );

      results.add(
        PassiveTripCandidate(
          id: 'cand_$rawRef',
          source: source,
          date: parsedDate.date,
          originLabel: routeInfo.origin,
          destinationLabel: routeInfo.destination,
          estimatedDistanceKm: distanceKm,
          amountAud: parsedAmount.amount,
          merchantOrClientName: routeInfo.corridor.isNotEmpty
              ? '${source.displayName} (${routeInfo.corridor})'
              : source.displayName,
          jobReference: null,
          confidenceScore: confidence,
          suggestedClassification: TripClassification.business,
          status: status,
          estimatedTaxBackAud: taxBack,
          rawReferenceId: rawRef,
          notes: line,
        ),
      );
    }

    return results;
  }

  _TollRouteInfo _extractTollRoute({
    required String line,
    required String dateToken,
    required String amountToken,
  }) {
    // Pipe-delimited format:
    // e.g. "12 May 2026 | CityLink | Burnley Tunnel | $7.10"
    // or   "12/05/2026 | EastLink | Ringwood to Dandenong | $5.85"
    if (line.contains('|')) {
      final parts = line
          .split('|')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();

      final middle = parts.where((p) {
        if (p == dateToken || p.contains(dateToken)) return false;
        if (p == amountToken || p.contains(amountToken)) return false;
        return true;
      }).toList();

      if (middle.length >= 2) {
        final corridor = middle.first;
        final routeSegment = middle.sublist(1).join(' - ');
        final toSplit = _splitOriginDestination(routeSegment);
        if (toSplit != null) {
          return _TollRouteInfo(
            corridor: corridor,
            origin: toSplit.$1,
            destination: toSplit.$2,
            hasExplicitPair: true,
          );
        }
        return _TollRouteInfo(
          corridor: corridor,
          origin: corridor,
          destination: routeSegment,
          hasExplicitPair: false,
        );
      } else if (middle.length == 1) {
        final toSplit = _splitOriginDestination(middle.first);
        if (toSplit != null) {
          return _TollRouteInfo(
            corridor: '',
            origin: toSplit.$1,
            destination: toSplit.$2,
            hasExplicitPair: true,
          );
        }
        return _TollRouteInfo(
          corridor: middle.first,
          origin: 'Toll Corridor',
          destination: middle.first,
          hasExplicitPair: false,
        );
      }
    }

    // Dash / inline format:
    // e.g. "12/05/2026 M7 Westlink - Eastern Creek to Norwest $6.42"
    var remainder = line
        .replaceFirst(dateToken, '')
        .replaceFirst(amountToken, '')
        .replaceAll(RegExp(r'\bAUD\b', caseSensitive: false), '')
        .trim();
    remainder = remainder.replaceAll(RegExp(r'^[-–—:\s]+|[-–—:\s]+$'), '');

    String corridor = '';
    String routePart = remainder;

    final dashParts = remainder.split(RegExp(r'\s+[-–—]\s+'));
    if (dashParts.length >= 2) {
      corridor = dashParts.first.trim();
      routePart = dashParts.sublist(1).join(' - ').trim();
    }

    final toSplit = _splitOriginDestination(routePart);
    if (toSplit != null) {
      return _TollRouteInfo(
        corridor: corridor,
        origin: toSplit.$1,
        destination: toSplit.$2,
        hasExplicitPair: true,
      );
    }

    return _TollRouteInfo(
      corridor: corridor,
      origin: corridor.isNotEmpty ? corridor : 'Toll Corridor',
      destination: routePart.isNotEmpty ? routePart : 'Toll Trip',
      hasExplicitPair: false,
    );
  }

  (String, String)? _splitOriginDestination(String segment) {
    final match = RegExp(
      r'^(.+?)\s+(?:to|->|→)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(segment.trim());
    if (match == null) return null;
    final origin = match.group(1)!.trim();
    final dest = match.group(2)!.trim();
    if (origin.isEmpty || dest.isEmpty) return null;
    return (origin, dest);
  }

  double _estimateTollDistanceKm({
    required String routeText,
    required double amountAud,
  }) {
    final lower = routeText.toLowerCase();
    for (final entry in _corridorKmEstimates.entries) {
      if (lower.contains(entry.key)) {
        return entry.value;
      }
    }
    if (amountAud > 0) {
      return (amountAud * 2.0).clamp(5.0, 35.0);
    }
    return defaultTollDistanceKm;
  }

  double _scoreTollConfidence({
    required PassiveIngestionSource source,
    required bool hasExplicitOriginAndDest,
  }) {
    if (!source.isToll) {
      return hasExplicitOriginAndDest ? 0.72 : 0.60;
    }
    return hasExplicitOriginAndDest ? 0.88 : 0.78;
  }

  // ---------------------------------------------------------------------------
  // Job Invoice Parsing (ServiceM8, Tradify, Simpro)
  // ---------------------------------------------------------------------------

  PassiveTripCandidate? _parseJobInvoice({
    required PassiveIngestionSource source,
    required String subject,
    required String bodyText,
    required double marginalTaxRate,
  }) {
    final combined = '$subject\n$bodyText';

    final jobRef = _extractJobReference(combined);
    final siteAddress = _extractLabeledField(
      bodyText,
      const [
        'Site Address',
        'Job Address',
        'Service Address',
        'Site',
        'Address',
        'Location',
        'Property',
      ],
    );
    final clientName = _extractLabeledField(
      bodyText,
      const [
        'Client',
        'Customer',
        'Bill To',
        'Billed To',
        'Attention',
        'Contact',
      ],
    );

    final parsedDate = _extractDate(bodyText) ?? _extractDate(subject);
    final parsedAmount = _extractInvoiceTotal(bodyText) ??
        _extractAmount(bodyText) ??
        _extractAmount(subject);

    // Must have at least a job reference or site address to infer a job trip.
    if (jobRef == null && siteAddress == null) {
      return null;
    }

    final distanceKm =
        _extractExplicitDistanceKm(bodyText) ?? defaultJobDistanceKm;
    final date = parsedDate?.date ?? DateTime.now();
    final amountAud = parsedAmount?.amount ?? 0.0;
    final destination = siteAddress ?? (clientName ?? 'Client Job Site');
    final merchantOrClient = clientName ?? source.displayName;

    double confidence;
    if (source.isJobInvoice &&
        jobRef != null &&
        siteAddress != null &&
        amountAud > 0) {
      confidence = 0.90;
    } else if (source.isJobInvoice && (jobRef != null || siteAddress != null)) {
      confidence = 0.76;
    } else {
      confidence = 0.65;
    }

    final status = confidence >= autoApproveThreshold
        ? PassiveCandidateStatus.autoApproved
        : PassiveCandidateStatus.pendingReview;

    final taxBack = computeEstimatedTaxBackAud(
      estimatedDistanceKm: distanceKm,
      marginalTaxRate: marginalTaxRate,
    );

    final rawRef = _buildRawRef(
      prefix: source.name,
      date: date,
      label: jobRef ?? destination,
    );

    return PassiveTripCandidate(
      id: 'cand_$rawRef',
      source: source,
      date: date,
      originLabel: 'Base / Depot',
      destinationLabel: destination,
      estimatedDistanceKm: distanceKm,
      amountAud: amountAud,
      merchantOrClientName: merchantOrClient,
      jobReference: jobRef,
      confidenceScore: confidence,
      suggestedClassification: TripClassification.business,
      status: status,
      estimatedTaxBackAud: taxBack,
      rawReferenceId: rawRef,
      notes: subject.trim().isNotEmpty ? subject.trim() : null,
    );
  }

  String? _extractJobReference(String text) {
    final match = RegExp(
      r'\b(Job|Invoice|INV|Quote|WO)[ \t]*(?:#|No\.?|Number)?[ \t]*[:\-]?[ \t]*([A-Z0-9\-]*\d[A-Z0-9\-]{0,17})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    final prefix = match.group(1)!.toUpperCase();
    final code = match.group(2)!.toUpperCase();
    if (prefix == 'JOB') return 'Job #$code';
    if (prefix == 'INVOICE' || prefix == 'INV') return 'INV-$code';
    return '$prefix #$code';
  }

  String? _extractLabeledField(String bodyText, List<String> labels) {
    for (final label in labels) {
      final regex = RegExp(
        '^\\s*${RegExp.escape(label)}\\s*[:\\-]\\s*(.+?)\\s*\$',
        caseSensitive: false,
        multiLine: true,
      );
      final match = regex.firstMatch(bodyText);
      if (match != null) {
        final value = match.group(1)!.trim();
        if (value.isNotEmpty) return value;
      }
    }
    return null;
  }

  _ParsedAmount? _extractInvoiceTotal(String text) {
    final match = RegExp(
      r'(?:Total|Amount\s*Due|Balance\s*Due|Invoice\s*Total)\s*[:\-]?\s*(?:AUD\s*)?\$\s?([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    final numeric = double.tryParse(match.group(1)!.replaceAll(',', ''));
    if (numeric == null) return null;
    return _ParsedAmount(amount: numeric, matchedText: match.group(0)!);
  }

  double? _extractExplicitDistanceKm(String text) {
    final match = RegExp(
      r'\b(\d+(?:\.\d+)?)\s*km\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  // ---------------------------------------------------------------------------
  // Date & Amount Helpers
  // ---------------------------------------------------------------------------

  _ParsedDate? _extractDate(String text) {
    // 1. DD/MM/YYYY with optional HH:mm [AM/PM]
    final dmyMatch = RegExp(
      r'\b(\d{1,2})/(\d{1,2})/(\d{4})(?:\s+(\d{1,2}):(\d{2})(?:\s*(AM|PM))?)?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (dmyMatch != null) {
      final day = int.parse(dmyMatch.group(1)!);
      final month = int.parse(dmyMatch.group(2)!);
      final year = int.parse(dmyMatch.group(3)!);
      final (hour, minute) = _parseOptionalTime(
        dmyMatch.group(4),
        dmyMatch.group(5),
        dmyMatch.group(6),
      );
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return _ParsedDate(
          date: DateTime(year, month, day, hour, minute),
          matchedText: dmyMatch.group(0)!,
        );
      }
    }

    // 2. DD Mon YYYY (e.g. 12 May 2026) with optional HH:mm [AM/PM]
    final dMonYMatch = RegExp(
      r'\b(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})(?:\s+(\d{1,2}):(\d{2})(?:\s*(AM|PM))?)?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (dMonYMatch != null) {
      final day = int.parse(dMonYMatch.group(1)!);
      final monthName = dMonYMatch.group(2)!.toLowerCase();
      final month = _monthLookup[monthName];
      final year = int.parse(dMonYMatch.group(3)!);
      if (month != null && day >= 1 && day <= 31) {
        final (hour, minute) = _parseOptionalTime(
          dMonYMatch.group(4),
          dMonYMatch.group(5),
          dMonYMatch.group(6),
        );
        return _ParsedDate(
          date: DateTime(year, month, day, hour, minute),
          matchedText: dMonYMatch.group(0)!,
        );
      }
    }

    // 3. ISO YYYY-MM-DD with optional HH:mm
    final isoMatch = RegExp(
      r'\b(\d{4})-(\d{2})-(\d{2})(?:[T\s](\d{2}):(\d{2}))?\b',
    ).firstMatch(text);
    if (isoMatch != null) {
      final year = int.parse(isoMatch.group(1)!);
      final month = int.parse(isoMatch.group(2)!);
      final day = int.parse(isoMatch.group(3)!);
      final hour =
          isoMatch.group(4) != null ? int.parse(isoMatch.group(4)!) : 0;
      final minute =
          isoMatch.group(5) != null ? int.parse(isoMatch.group(5)!) : 0;
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return _ParsedDate(
          date: DateTime(year, month, day, hour, minute),
          matchedText: isoMatch.group(0)!,
        );
      }
    }

    return null;
  }

  (int, int) _parseOptionalTime(String? hh, String? mm, String? meridiem) {
    if (hh == null || mm == null) return (0, 0);
    var hour = int.parse(hh);
    final minute = int.parse(mm);
    final mer = meridiem?.toUpperCase();
    if (mer == 'PM' && hour < 12) hour += 12;
    if (mer == 'AM' && hour == 12) hour = 0;
    return (hour.clamp(0, 23), minute.clamp(0, 59));
  }

  _ParsedAmount? _extractAmount(String text) {
    final match = RegExp(
      r'(?:AUD\s*)?\$\s?([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    final numeric = double.tryParse(match.group(1)!.replaceAll(',', ''));
    if (numeric == null) return null;
    return _ParsedAmount(amount: numeric, matchedText: match.group(0)!);
  }

  // ---------------------------------------------------------------------------
  // Deduplication
  // ---------------------------------------------------------------------------

  bool _isDuplicateOfExisting(
    PassiveTripCandidate candidate,
    List<Trip> activeTrips,
  ) {
    final candDest = _normalizeToken(candidate.destinationLabel);
    final candJobRef = candidate.jobReference != null
        ? _normalizeToken(candidate.jobReference!)
        : '';

    for (final trip in activeTrips) {
      // 1. Temporal proximity (±45 minutes against start or stop timestamp)
      final startDiff = trip.date.difference(candidate.date).abs();
      final endDiff = trip.stoppedAt != null
          ? trip.stoppedAt!.difference(candidate.date).abs()
          : startDiff;
      if (startDiff <= dedupWindow || endDiff <= dedupWindow) {
        return true;
      }

      // 2. Same calendar day checks
      final sameDay = trip.date.year == candidate.date.year &&
          trip.date.month == candidate.date.month &&
          trip.date.day == candidate.date.day;
      if (!sameDay) continue;

      // 2a. Matching job reference on same day
      if (candJobRef.isNotEmpty && trip.jobReference != null) {
        final tripJobRef = _normalizeToken(trip.jobReference!);
        if (tripJobRef.isNotEmpty &&
            (tripJobRef.contains(candJobRef) ||
                candJobRef.contains(tripJobRef))) {
          return true;
        }
      }

      // 2b. Matching destination substring on same day
      if (candDest.length >= 4) {
        final tripDest = _normalizeToken(trip.destinationAddress ?? '');
        final tripPurpose = _normalizeToken(trip.purpose);
        if (tripDest.length >= 4 &&
            (tripDest.contains(candDest) || candDest.contains(tripDest))) {
          return true;
        }
        if (tripPurpose.length >= 4 &&
            (tripPurpose.contains(candDest) ||
                candDest.contains(tripPurpose))) {
          return true;
        }
      }
    }

    return false;
  }

  String _normalizeToken(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _buildRawRef({
    required String prefix,
    required DateTime date,
    required String label,
  }) {
    final slug = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final trimmedSlug = slug.length > 24 ? slug.substring(0, 24) : slug;
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${prefix}_$y$m${d}_$trimmedSlug';
  }
}

class _ParsedDate {
  final DateTime date;
  final String matchedText;

  const _ParsedDate({required this.date, required this.matchedText});
}

class _ParsedAmount {
  final double amount;
  final String matchedText;

  const _ParsedAmount({required this.amount, required this.matchedText});
}

class _TollRouteInfo {
  final String corridor;
  final String origin;
  final String destination;
  final bool hasExplicitPair;

  const _TollRouteInfo({
    required this.corridor,
    required this.origin,
    required this.destination,
    required this.hasExplicitPair,
  });
}
