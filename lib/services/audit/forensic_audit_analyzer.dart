import '../../core/constants/app_constants.dart';
import '../../data/models/trip.dart';
import '../../data/models/vehicle_expense.dart';
import '../engine/purpose_synthesizer_service.dart';
import '../tracking/odometer_gap_reconciler.dart';

enum AuditRiskStatus {
  auditProof,
  caution,
  incompletePeriod,
  highAuditRisk,
}

enum AuditRedFlagSeverity {
  advisory,
  warning,
  critical,
}

enum AuditRedFlagCategory {
  commuteWithoutBulkyTools,
  roundOdometerPattern,
  vagueBusinessPurpose,
  businessUseAnomaly,
  odometerGap,
  missingReceipt,
  incompletePeriod,
}

/// Immutable structured ATO audit stress-test finding.
class AuditRedFlag {
  final String code;
  final AuditRedFlagSeverity severity;
  final AuditRedFlagCategory category;
  final String title;
  final String description;
  final String atoRulingRef;
  final List<String> affectedTripIds;
  final String remediationAction;
  final double estimatedAtRiskAud;

  const AuditRedFlag({
    required this.code,
    required this.severity,
    required this.category,
    required this.title,
    required this.description,
    required this.atoRulingRef,
    this.affectedTripIds = const [],
    required this.remediationAction,
    this.estimatedAtRiskAud = 0.0,
  });
}

class OdometerGap {
  final Trip previousTrip;
  final Trip nextTrip;
  final double gapKm;

  OdometerGap({
    required this.previousTrip,
    required this.nextTrip,
    required this.gapKm,
  });
}

class ForensicAuditReport {
  final AuditRiskStatus auditStatus;
  final double auditRiskScore; // 0 (Perfect/Audit-Proof) to 100 (Extremely Risky)
  final List<OdometerGap> odometerGaps;
  final List<VehicleExpense> unlinkedExpenses;
  final List<VehicleExpense> missingReceiptExpenses;
  final double totalSubstantiatedExpenseDeduction;
  final double atRiskExpenseAmount;
  final double estimatedMissedTaxDeductionDollars;
  final bool isAto12WeekPeriodComplete;
  final int completedConsecutiveWeeks;
  final List<String> recommendations;
  final List<AuditRedFlag> redFlags;

  ForensicAuditReport({
    required this.auditStatus,
    required this.auditRiskScore,
    required this.odometerGaps,
    required this.unlinkedExpenses,
    required this.missingReceiptExpenses,
    required this.totalSubstantiatedExpenseDeduction,
    required this.atRiskExpenseAmount,
    required this.estimatedMissedTaxDeductionDollars,
    required this.isAto12WeekPeriodComplete,
    required this.completedConsecutiveWeeks,
    required this.recommendations,
    this.redFlags = const [],
  });
}

/// ForensicAuditAnalyzer:
/// The "102 Value Engine" that scans imported or existing vehicle logs against
/// strict ATO Subdivision 28-G ITAA 1997 audit requirements, quantifying gaps and lost dollars.
class ForensicAuditAnalyzer {
  static const double gapThresholdKm =
      OdometerGapReconciler.defaultGapThresholdKm;
  static double get defaultCentsPerKmRate => AppConstants.centsPerKmRate2026;

  static bool _tripHasBulkyTools(Trip trip) {
    final explicit = trip.review['bulkyToolsCarried'];
    if (explicit is bool) return explicit;
    final lower = trip.purpose.toLowerCase();
    return lower.contains('bulky tool') ||
        lower.contains('heavy trade equipment') ||
        lower.contains('>20kg');
  }

  static bool _isRoundOdometerReading(double reading) {
    if (!reading.isFinite || reading <= 0.0) return false;
    final rounded = reading.round();
    if ((reading - rounded).abs() > 0.001) return false;
    return rounded % 50 == 0;
  }

  static int _severityRank(AuditRedFlagSeverity severity) {
    switch (severity) {
      case AuditRedFlagSeverity.critical:
        return 0;
      case AuditRedFlagSeverity.warning:
        return 1;
      case AuditRedFlagSeverity.advisory:
        return 2;
    }
  }

  ForensicAuditReport analyze({
    required List<Trip> trips,
    required List<VehicleExpense> expenses,
  }) {
    final activeTrips = trips.where((t) => !t.isDeleted).toList();
    final businessTrips = activeTrips.where((t) => t.isBusiness).toList();
    final sortedByDate = List<Trip>.from(activeTrips)
      ..sort((a, b) => a.date.compareTo(b.date));
    final sortedByOdometer = activeTrips
        .where((t) =>
            t.startOdometer.isFinite &&
            t.startOdometer > 0.0 &&
            t.endOdometer.isFinite &&
            t.endOdometer > t.startOdometer)
        .toList()
      ..sort((a, b) => a.startOdometer.compareTo(b.startOdometer));
    final List<OdometerGap> gaps = [];
    final List<String> recs = [];
    final List<AuditRedFlag> redFlags = [];

    for (int i = 0; i < sortedByOdometer.length - 1; i++) {
      final current = sortedByOdometer[i];
      final next = sortedByOdometer[i + 1];

      if (next.startOdometer > current.endOdometer + gapThresholdKm) {
        final gap = next.startOdometer - current.endOdometer;
        gaps.add(OdometerGap(
          previousTrip: current,
          nextTrip: next,
          gapKm: gap,
        ));
        recs.add(
            'Unevidenced odometer gap of ${gap.toStringAsFixed(1)} km detected between trips on ${current.date.toIso8601String().substring(0, 10)} and ${next.date.toIso8601String().substring(0, 10)}.');
      }
    }

    final missingReceipts = expenses
        .where((e) => e.receiptPath == null || e.receiptPath!.isEmpty)
        .toList();
    final unlinkedExpenses = expenses.where((e) {
      return !activeTrips.any((t) => t.linkedExpenseIds.contains(e.id));
    }).toList();

    double substantiatedExpense = 0.0;
    double atRiskExpense = 0.0;

    for (final exp in expenses) {
      if (exp.receiptPath != null && exp.receiptPath!.isNotEmpty) {
        substantiatedExpense += exp.amount;
      } else {
        atRiskExpense += exp.amount;
      }
    }

    int completedWeeks = 0;
    bool is12WeeksComplete = false;
    if (sortedByDate.isNotEmpty) {
      final start = sortedByDate.first.date;
      final end = sortedByDate.last.date;
      final diffDays = end.difference(start).inDays;
      completedWeeks = (diffDays / 7).floor();
      is12WeeksComplete = completedWeeks >= 12;
    }

    double riskScore = 0.0;

    // Existing detector 1: Odometer gaps
    if (gaps.isNotEmpty) {
      riskScore += (gaps.length * 15.0).clamp(0.0, 50.0);
      final totalGapKm = gaps.fold<double>(0.0, (acc, g) => acc + g.gapKm);
      redFlags.add(AuditRedFlag(
        code: 'ODOMETER_GAP',
        severity: AuditRedFlagSeverity.critical,
        category: AuditRedFlagCategory.odometerGap,
        title: 'Unevidenced odometer gap detected',
        description:
            '${gaps.length} gap(s) totalling ${totalGapKm.toStringAsFixed(1)} km exist between consecutive odometer readings.',
        atoRulingRef: 'ITAA 1997 s 28-125',
        affectedTripIds: gaps
            .expand((g) => [g.previousTrip.id, g.nextTrip.id])
            .toSet()
            .toList(growable: false),
        remediationAction:
            'Reconcile missing private or business kilometres between logged trips.',
        estimatedAtRiskAud: totalGapKm * defaultCentsPerKmRate,
      ));
    }

    // Existing detector 2: Missing receipts
    if (missingReceipts.isNotEmpty) {
      riskScore += (missingReceipts.length * 10.0).clamp(0.0, 30.0);
      redFlags.add(AuditRedFlag(
        code: 'MISSING_RECEIPT',
        severity: AuditRedFlagSeverity.warning,
        category: AuditRedFlagCategory.missingReceipt,
        title: 'Expenses missing tax invoice receipts',
        description:
            '${missingReceipts.length} expense(s) totalling \$${atRiskExpense.toStringAsFixed(2)} AUD have no attached receipt image.',
        atoRulingRef: 'ITAA 1997 Div 900',
        remediationAction:
            'Attach receipt photos or supplier tax invoices before EOFY export.',
        estimatedAtRiskAud: atRiskExpense,
      ));
    }

    // Existing detector 3: Incomplete 12-week logbook period
    if (!is12WeeksComplete) {
      riskScore += 20.0;
      recs.add(
          'Current logbook covers only $completedWeeks weeks. ATO requires 12 continuous weeks for a 5-year logbook exemption.');
      redFlags.add(AuditRedFlag(
        code: 'INCOMPLETE_12_WEEK_PERIOD',
        severity: AuditRedFlagSeverity.advisory,
        category: AuditRedFlagCategory.incompletePeriod,
        title: '12-week statutory logbook incomplete',
        description:
            'Current logbook spans $completedWeeks of the required 12 continuous weeks for a 5-year logbook period.',
        atoRulingRef: 'ITAA 1997 s 28-120',
        remediationAction:
            'Continue logging all business and private trips until 12 continuous weeks are complete.',
      ));
    }

    // New Detector A: Commute-without-bulky-tools (ATO TR 2021/1)
    // Detect >= 5 business trips to the same destination spanning >= 14 days
    // where bulkyToolsCarried == false.
    final Map<String, List<Trip>> destGroups = {};
    final Map<String, String> destDisplayNames = {};
    for (final trip in businessTrips) {
      if (_tripHasBulkyTools(trip)) continue;
      final rawDest = trip.destinationAddress?.trim();
      if (rawDest == null || rawDest.isEmpty) continue;
      final key = rawDest.toLowerCase();
      destGroups.putIfAbsent(key, () => []).add(trip);
      destDisplayNames.putIfAbsent(key, () => rawDest);
    }

    for (final entry in destGroups.entries) {
      final group = entry.value;
      if (group.length < 5) continue;
      group.sort((a, b) => a.date.compareTo(b.date));
      final spanDays = group.last.date.difference(group.first.date).inDays;
      if (spanDays >= 14) {
        final displayDest = destDisplayNames[entry.key]!;
        final atRiskKm =
            group.fold<double>(0.0, (acc, t) => acc + t.businessDistanceKm);
        final atRiskAud = atRiskKm * defaultCentsPerKmRate;
        riskScore += 20.0;
        recs.add(
            'TR 2021/1 commute risk: ${group.length} business trips over $spanDays days to "$displayDest" without bulky-tools substantiation.');
        redFlags.add(AuditRedFlag(
          code: 'TR_2021_1_COMMUTE_RISK',
          severity: AuditRedFlagSeverity.critical,
          category: AuditRedFlagCategory.commuteWithoutBulkyTools,
          title: 'Regular commute without bulky tools',
          description:
              '${group.length} business trips over $spanDays days to "$displayDest" have no bulky-tools flag. Under TR 2021/1, regular home-to-work travel is private unless transporting bulky tools (>20kg) with no secure storage on site.',
          atoRulingRef: 'ATO TR 2021/1',
          affectedTripIds: group.map((t) => t.id).toList(growable: false),
          remediationAction:
              'Confirm bulky tools (>20kg) were carried on these drives or reclassify regular commuting as Personal.',
          estimatedAtRiskAud: atRiskAud,
        ));
      }
    }

    // New Detector B: Round-odometer clustering (fabricated logbook trigger)
    // If >= 4 business trips have finite start/end odometers and >= 75% of
    // start or end readings end in 00 or 50, flag roundOdometerPattern.
    final businessOdoTrips = businessTrips
        .where((t) =>
            t.startOdometer.isFinite &&
            t.startOdometer > 0.0 &&
            t.endOdometer.isFinite &&
            t.endOdometer > t.startOdometer)
        .toList();
    if (businessOdoTrips.length >= 4) {
      int roundReadingCount = 0;
      final List<Trip> roundTrips = [];
      for (final trip in businessOdoTrips) {
        final startRound = _isRoundOdometerReading(trip.startOdometer);
        final endRound = _isRoundOdometerReading(trip.endOdometer);
        if (startRound) roundReadingCount++;
        if (endRound) roundReadingCount++;
        if (startRound || endRound) {
          roundTrips.add(trip);
        }
      }
      final totalReadings = businessOdoTrips.length * 2;
      final roundRatio = roundReadingCount / totalReadings;
      if (roundRatio >= 0.75) {
        final pct = (roundRatio * 100).toStringAsFixed(0);
        final atRiskAud = roundTrips.fold<double>(
              0.0,
              (acc, t) => acc + t.businessDistanceKm,
            ) *
            defaultCentsPerKmRate;
        riskScore += 15.0;
        recs.add(
            'Round-odometer clustering ($pct% of readings end in 00/50 across ${businessOdoTrips.length} trips) is an ATO audit trigger for estimated or reconstructed logs.');
        redFlags.add(AuditRedFlag(
          code: 'ROUND_ODOMETER_CLUSTERING',
          severity: AuditRedFlagSeverity.warning,
          category: AuditRedFlagCategory.roundOdometerPattern,
          title: 'Suspicious round odometer clustering',
          description:
              '$pct% of start/end odometer readings across ${businessOdoTrips.length} business trips end in 00 or 50, which ATO compliance filters flag as estimated logs.',
          atoRulingRef: 'ATO CR 2021/16 & ITAA 1997 Subdiv 28-G',
          affectedTripIds:
              roundTrips.map((t) => t.id).toList(growable: false),
          remediationAction:
              'Record exact dashboard odometer readings (including single km) or capture dashboard photo anchors.',
          estimatedAtRiskAud: atRiskAud,
        ));
      }
    }

    // New Detector C: Vague business purpose (ITAA 1997 s 28-125)
    final vagueTrips = businessTrips
        .where((t) => !PurposeSynthesizerService.isValidBusinessPurpose(t.purpose))
        .toList();
    if (vagueTrips.isNotEmpty) {
      final atRiskAud = vagueTrips.fold<double>(
            0.0,
            (acc, t) => acc + t.businessDistanceKm,
          ) *
          defaultCentsPerKmRate;
      riskScore += (vagueTrips.length * 5.0).clamp(5.0, 20.0);
      recs.add(
          '${vagueTrips.length} business trip(s) have vague purposes failing ITAA 1997 s 28-125 specificity.');
      redFlags.add(AuditRedFlag(
        code: 'VAGUE_BUSINESS_PURPOSE',
        severity: AuditRedFlagSeverity.warning,
        category: AuditRedFlagCategory.vagueBusinessPurpose,
        title: 'Vague business trip descriptions',
        description:
            '${vagueTrips.length} business trip(s) use generic descriptions (e.g. "work", "job", "site visit") that do not satisfy ATO logbook specificity.',
        atoRulingRef: 'ITAA 1997 s 28-125',
        affectedTripIds: vagueTrips.map((t) => t.id).toList(growable: false),
        remediationAction:
            'Enrich flagged trips with client, jobsite, or supplier details using AI Purpose Synthesis.',
        estimatedAtRiskAud: atRiskAud,
      ));
    }

    // New Detector D: Extreme business-use anomaly (>95% across >=10 active trips
    // without bulky tools on majority of business trips)
    if (activeTrips.length >= 10 && businessTrips.isNotEmpty) {
      final totalKm = activeTrips.fold<double>(0.0, (acc, t) => acc + t.distanceKm);
      final totalBusinessKm =
          businessTrips.fold<double>(0.0, (acc, t) => acc + t.businessDistanceKm);
      final businessRatio = totalKm > 0.0 ? totalBusinessKm / totalKm : 0.0;
      final bulkyCount = businessTrips.where(_tripHasBulkyTools).length;
      final majorityHasBulkyTools = bulkyCount > (businessTrips.length / 2);

      if (businessRatio > 0.95 && !majorityHasBulkyTools) {
        riskScore += 5.0;
        final pctLabel = (businessRatio * 100).toStringAsFixed(1);
        recs.add(
            'Business use is $pctLabel% across ${activeTrips.length} trips without bulky tools on the majority of drives — retain evidence of a second private vehicle.');
        redFlags.add(AuditRedFlag(
          code: 'EXTREME_BUSINESS_USE_ANOMALY',
          severity: AuditRedFlagSeverity.advisory,
          category: AuditRedFlagCategory.businessUseAnomaly,
          title: 'Business use exceeds 95% threshold',
          description:
              'Logged business kilometres are $pctLabel% across ${activeTrips.length} trips without bulky-tools substantiation on the majority of drives. ATO reviews claims above 95% closely.',
          atoRulingRef: 'ATO TR 2021/1 & ITAA 1997 s 28-90',
          affectedTripIds:
              businessTrips.map((t) => t.id).toList(growable: false),
          remediationAction:
              'Corroborate with registration/insurance for a second private vehicle or verify private trips are recorded.',
        ));
      }
    }

    redFlags.sort((a, b) =>
        _severityRank(a.severity).compareTo(_severityRank(b.severity)));

    AuditRiskStatus status = AuditRiskStatus.auditProof;
    if (riskScore >= 50.0) {
      status = AuditRiskStatus.highAuditRisk;
    } else if (!is12WeeksComplete) {
      status = AuditRiskStatus.incompletePeriod;
    } else if (riskScore > 0.0) {
      status = AuditRiskStatus.caution;
    }

    final double missedDeductions = atRiskExpense +
        (gaps.fold(0.0, (acc, g) => acc + g.gapKm) *
            defaultCentsPerKmRate *
            0.30);

    return ForensicAuditReport(
      auditStatus: status,
      auditRiskScore: riskScore.clamp(0.0, 100.0),
      odometerGaps: gaps,
      unlinkedExpenses: unlinkedExpenses,
      missingReceiptExpenses: missingReceipts,
      totalSubstantiatedExpenseDeduction: substantiatedExpense,
      atRiskExpenseAmount: atRiskExpense,
      estimatedMissedTaxDeductionDollars: missedDeductions,
      isAto12WeekPeriodComplete: is12WeeksComplete,
      completedConsecutiveWeeks: completedWeeks,
      recommendations: recs,
      redFlags: List.unmodifiable(redFlags),
    );
  }
}
