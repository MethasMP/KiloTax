import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/constants/app_constants.dart';
import 'package:kiloclaim/data/models/job_site.dart';
import 'package:kiloclaim/data/models/trade_persona.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/audit/contemporaneous_sla_service.dart';
import 'package:kiloclaim/services/audit/forensic_audit_analyzer.dart';
import 'package:kiloclaim/services/engine/purpose_synthesizer_service.dart';
import 'package:kiloclaim/services/tax/trip_tax_back_service.dart';
import 'package:kiloclaim/services/tracking/odometer_calibration_engine.dart';
import 'package:kiloclaim/services/tracking/tracking_watchdog_service.dart';
import 'package:kiloclaim/ui/screens/audit/ato_audit_shield_sheet.dart';

void main() {
  group('ForensicAuditAnalyzer ATO TR 2021/1 Stress-Test Detectors', () {
    late ForensicAuditAnalyzer analyzer;

    setUp(() {
      analyzer = ForensicAuditAnalyzer();
    });

    test(
        'Detects commuteWithoutBulkyTools when >=5 business trips to same destination span >=14 days without bulky tools',
        () {
      final trips = List.generate(5, (i) {
        return Trip(
          id: 'commute_$i',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1 + (i * 4)), // 16-day span
          startOdometer: 20011.0 + (i * 43.0),
          endOdometer: 20039.0 + (i * 43.0),
          distanceKm: 28.0,
          purpose: 'Electrical rough-in at Parramatta tower',
          destinationAddress: '100 George St, Parramatta NSW',
          review: const {'bulkyToolsCarried': false},
        );
      });

      final report = analyzer.analyze(trips: trips, expenses: []);

      final commuteFlags = report.redFlags
          .where((f) => f.category == AuditRedFlagCategory.commuteWithoutBulkyTools)
          .toList();
      expect(commuteFlags, hasLength(1));
      expect(commuteFlags.first.severity, AuditRedFlagSeverity.critical);
      expect(commuteFlags.first.atoRulingRef, contains('TR 2021/1'));
      expect(commuteFlags.first.affectedTripIds, hasLength(5));
      expect(
        commuteFlags.first.estimatedAtRiskAud,
        closeTo(5 * 28.0 * AppConstants.centsPerKmRate2026, 0.01),
      );
    });

    test(
        'Does NOT flag commuteWithoutBulkyTools when bulkyToolsCarried is true',
        () {
      final trips = List.generate(6, (i) {
        return Trip(
          id: 'bulky_$i',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1 + (i * 4)),
          startOdometer: 20011.0 + (i * 43.0),
          endOdometer: 20039.0 + (i * 43.0),
          distanceKm: 28.0,
          purpose: 'Switchboard install with heavy ladders and cable drums',
          destinationAddress: '100 George St, Parramatta NSW',
          review: const {'bulkyToolsCarried': true},
        );
      });

      final report = analyzer.analyze(trips: trips, expenses: []);

      expect(
        report.redFlags.where(
          (f) => f.category == AuditRedFlagCategory.commuteWithoutBulkyTools,
        ),
        isEmpty,
      );
    });

    test(
        'Detects roundOdometerPattern when >=4 business trips have >=75% readings ending in 00 or 50',
        () {
      final trips = [
        Trip(
          id: 'r1',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1),
          startOdometer: 10000.0,
          endOdometer: 10050.0,
          distanceKm: 50.0,
          purpose: 'Reece Plumbing parts pickup Richmond',
        ),
        Trip(
          id: 'r2',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 2),
          startOdometer: 10050.0,
          endOdometer: 10100.0,
          distanceKm: 50.0,
          purpose: 'Client boiler repair Fitzroy',
        ),
        Trip(
          id: 'r3',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 3),
          startOdometer: 10100.0,
          endOdometer: 10150.0,
          distanceKm: 50.0,
          purpose: 'Bunnings Box Hill timber order',
        ),
        Trip(
          id: 'r4',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 4),
          startOdometer: 10150.0,
          endOdometer: 10200.0,
          distanceKm: 50.0,
          purpose: 'Emergency leak callout Kew',
        ),
      ];

      final report = analyzer.analyze(trips: trips, expenses: []);

      final roundFlags = report.redFlags
          .where((f) => f.category == AuditRedFlagCategory.roundOdometerPattern)
          .toList();
      expect(roundFlags, hasLength(1));
      expect(roundFlags.first.severity, AuditRedFlagSeverity.warning);
      expect(roundFlags.first.affectedTripIds, hasLength(4));
    });

    test('Does NOT flag roundOdometerPattern for realistic odometer readings',
        () {
      final trips = [
        Trip(
          id: 'g1',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1),
          startOdometer: 10012.0,
          endOdometer: 10047.0,
          distanceKm: 35.0,
          purpose: 'Reece Plumbing parts pickup Richmond',
        ),
        Trip(
          id: 'g2',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 2),
          startOdometer: 10047.0,
          endOdometer: 10083.0,
          distanceKm: 36.0,
          purpose: 'Client boiler repair Fitzroy',
        ),
        Trip(
          id: 'g3',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 3),
          startOdometer: 10083.0,
          endOdometer: 10119.0,
          distanceKm: 36.0,
          purpose: 'Bunnings Box Hill timber order',
        ),
        Trip(
          id: 'g4',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 4),
          startOdometer: 10119.0,
          endOdometer: 10164.0,
          distanceKm: 45.0,
          purpose: 'Emergency leak callout Kew',
        ),
      ];

      final report = analyzer.analyze(trips: trips, expenses: []);

      expect(
        report.redFlags.where(
          (f) => f.category == AuditRedFlagCategory.roundOdometerPattern,
        ),
        isEmpty,
      );
    });

    test('Detects vagueBusinessPurpose citing ITAA 1997 s 28-125', () {
      final trips = [
        Trip(
          id: 'v1',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1),
          distanceKm: 20.0,
          purpose: 'work',
        ),
        Trip(
          id: 'v2',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 2),
          distanceKm: 15.0,
          purpose: 'site visit',
        ),
        Trip(
          id: 'ok1',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 3),
          distanceKm: 30.0,
          purpose: 'Middy\'s Electrical cable pickup for Northcote rewire',
        ),
      ];

      final report = analyzer.analyze(trips: trips, expenses: []);

      final vagueFlags = report.redFlags
          .where((f) => f.category == AuditRedFlagCategory.vagueBusinessPurpose)
          .toList();
      expect(vagueFlags, hasLength(1));
      expect(vagueFlags.first.atoRulingRef, contains('28-125'));
      expect(vagueFlags.first.affectedTripIds, unorderedEquals(['v1', 'v2']));
    });

    test(
        'Detects advisory businessUseAnomaly when >=10 active trips have >95% business km without bulky tools on majority',
        () {
      final trips = List.generate(10, (i) {
        return Trip(
          id: 'b_$i',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1 + i),
          startOdometer: 15003.0 + (i * 27.0),
          endOdometer: 15030.0 + (i * 27.0),
          distanceKm: 27.0,
          purpose: 'Client quote and inspection at site #$i',
          destinationAddress: 'Site $i, Melbourne VIC',
          classification: TripClassification.business,
        );
      });

      final report = analyzer.analyze(trips: trips, expenses: []);

      final anomalyFlags = report.redFlags
          .where((f) => f.category == AuditRedFlagCategory.businessUseAnomaly)
          .toList();
      expect(anomalyFlags, hasLength(1));
      expect(anomalyFlags.first.severity, AuditRedFlagSeverity.advisory);
      expect(
        anomalyFlags.first.remediationAction.toLowerCase(),
        contains('second private vehicle'),
      );
    });

    test(
        'Emits structured AuditRedFlag entries for odometerGap, missingReceipt, and incompletePeriod',
        () {
      final trips = [
        Trip(
          id: 't1',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 1),
          startOdometer: 10011.0,
          endOdometer: 10042.0,
          distanceKm: 31.0,
          purpose: 'Bunnings Port Melbourne materials run',
        ),
        Trip(
          id: 't2',
          vehicleId: 'veh_1',
          date: DateTime(2026, 8, 10),
          startOdometer: 10123.0, // 81km gap
          endOdometer: 10159.0,
          distanceKm: 36.0,
          purpose: 'Reece Plumbing Richmond pickup',
        ),
      ];
      final expenses = [
        VehicleExpense(
          id: 'e1',
          vehicleId: 'veh_1',
          amount: 95.0,
          category: ExpenseCategory.fuel,
          date: DateTime(2026, 8, 5),
          receiptPath: null,
        ),
      ];

      final report = analyzer.analyze(trips: trips, expenses: expenses);

      final categories = report.redFlags.map((f) => f.category).toSet();
      expect(categories, contains(AuditRedFlagCategory.odometerGap));
      expect(categories, contains(AuditRedFlagCategory.missingReceipt));
      expect(categories, contains(AuditRedFlagCategory.incompletePeriod));
    });
  });

  group('PurposeSynthesizerService.synthesizeFromEvidenceGraph', () {
    test(
        'Synthesizes narrative with bulky tools legal basis, matched JobSite, and linked receipt',
        () {
      final trip = Trip(
        id: 't_eg_1',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 12),
        distanceKm: 24.5,
        purpose: 'work',
        destinationAddress: '159 Church St, Parramatta NSW',
        jobReference: 'JOB-402',
        review: const {'bulkyToolsCarried': true},
      );
      final site = JobSite(
        id: 'site_1',
        name: 'Westfield Parramatta',
        clientName: 'Scentre Group',
        address: '159 Church St, Parramatta NSW',
        latitude: -33.817,
        longitude: 151.001,
      );
      final expense = VehicleExpense(
        id: 'exp_1',
        vehicleId: 'veh_1',
        amount: 184.50,
        category: ExpenseCategory.toolsMaterials,
        date: DateTime(2026, 9, 12),
        supplier: 'Bunnings Warehouse',
        invoiceNumber: 'INV-4021',
        receiptPath: '/receipts/bunnings.jpg',
      );

      final narrative = PurposeSynthesizerService.synthesizeFromEvidenceGraph(
        EvidenceNarrativeContext(
          trip: trip,
          linkedExpenses: [expense],
          matchedJobSite: site,
          persona: TradePersona.sparky,
        ),
      );

      expect(narrative, contains('ITAA 1997 s 8-1'));
      expect(narrative, contains('TR 2021/1'));
      expect(narrative, contains('Westfield Parramatta'));
      expect(narrative, contains('159 Church St, Parramatta NSW'));
      expect(narrative, contains('Bunnings Warehouse'));
      expect(narrative, contains('\$184.50 AUD'));
      expect(narrative, contains('INV-4021'));
      expect(narrative, contains('[Ref: JOB-402]'));
      expect(
        PurposeSynthesizerService.isValidBusinessPurpose(narrative),
        isTrue,
      );
    });

    test('Synthesizes TradePoiResolver merchant match (Reece / Middy\'s)', () {
      final trip = Trip(
        id: 't_poi_1',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 15),
        distanceKm: 12.0,
        purpose: 'job',
        destinationAddress: 'Reece Plumbing, Richmond VIC',
      );

      final narrative = PurposeSynthesizerService.synthesizeFromEvidenceGraph(
        EvidenceNarrativeContext(
          trip: trip,
          persona: TradePersona.plumber,
        ),
      );

      expect(narrative, contains('Reece Plumbing'));
      expect(narrative, contains('procurement'));
      expect(
        PurposeSynthesizerService.isValidBusinessPurpose(narrative),
        isTrue,
      );
    });

    test('Returns Personal journey for personal trips', () {
      final trip = Trip(
        id: 't_pers',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 16),
        distanceKm: 8.0,
        purpose: 'School drop-off',
        classification: TripClassification.personal,
      );

      final narrative = PurposeSynthesizerService.synthesizeFromEvidenceGraph(
        EvidenceNarrativeContext(trip: trip),
      );

      expect(narrative, 'Personal journey');
    });
  });

  group('TripTaxBackService Real-Time AUD Estimator', () {
    test('Calculates CPK deduction and tax-back using AppConstants rate', () {
      final trip = Trip(
        id: 'cpk_1',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 20),
        distanceKm: 100.0,
        purpose: 'Bunnings Warehouse supplies run',
      );

      final estimate = TripTaxBackService.estimateTrip(
        trip: trip,
        useLogbookMethod: false,
        marginalTaxRate: 0.325,
      );

      final expectedDeduction = 100.0 * AppConstants.centsPerKmRate2026;
      final expectedRefund = expectedDeduction * 0.325;

      expect(estimate.tripId, 'cpk_1');
      expect(estimate.deductibleAud, closeTo(expectedDeduction, 0.001));
      expect(estimate.estimatedTaxRefundAud, closeTo(expectedRefund, 0.001));
      expect(
        estimate.headlineLabel,
        '+\$${expectedRefund.toStringAsFixed(2)} est. tax back',
      );
      expect(estimate.methodBasis, contains('Cents per km'));
    });

    test('Calculates Logbook cost-per-km pro-rata cleanly', () {
      final trip = Trip(
        id: 'lb_1',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 21),
        distanceKm: 50.0,
        purpose: 'Client switchboard upgrade',
      );

      final estimate = TripTaxBackService.estimateTrip(
        trip: trip,
        useLogbookMethod: true,
        logbookBusinessPct: 80.0,
        annualRunningCostsAud: 12000.0,
        annualTotalKm: 10000.0, // $1.20/km
        marginalTaxRate: 0.37,
      );

      expect(estimate.deductibleAud, closeTo(60.0, 0.001));
      expect(estimate.estimatedTaxRefundAud, closeTo(22.20, 0.001));
      expect(estimate.headlineLabel, '+\$22.20 est. tax back');
      expect(estimate.methodBasis, contains('Logbook'));
    });

    test('Handles division-by-zero and personal trips safely', () {
      final personalTrip = Trip(
        id: 'p_1',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 22),
        distanceKm: 40.0,
        purpose: 'Weekend beach trip',
        classification: TripClassification.personal,
      );

      final personalEst = TripTaxBackService.estimateTrip(
        trip: personalTrip,
        useLogbookMethod: false,
      );
      expect(personalEst.deductibleAud, 0.0);
      expect(personalEst.estimatedTaxRefundAud, 0.0);
      expect(personalEst.headlineLabel, '\$0.00 (Personal)');

      final zeroKmLogbookTrip = Trip(
        id: 'lb_zero',
        vehicleId: 'veh_1',
        date: DateTime(2026, 9, 22),
        distanceKm: 40.0,
        purpose: 'Site inspection',
      );
      final zeroDivEst = TripTaxBackService.estimateTrip(
        trip: zeroKmLogbookTrip,
        useLogbookMethod: true,
        annualRunningCostsAud: 10000.0,
        annualTotalKm: 0.0,
      );
      expect(zeroDivEst.deductibleAud, 0.0);
      expect(zeroDivEst.estimatedTaxRefundAud, 0.0);
      expect(zeroDivEst.deductibleAud.isFinite, isTrue);
    });
  });

  group('AtoAuditShieldSheet Red Flags UI', () {
    testWidgets(
        'Surfaces forensicReport.redFlags with severity pill, ATO ruling ref, and remediation action',
        (tester) async {
      final report = ForensicAuditReport(
        auditStatus: AuditRiskStatus.highAuditRisk,
        auditRiskScore: 65.0,
        odometerGaps: const [],
        unlinkedExpenses: const [],
        missingReceiptExpenses: const [],
        totalSubstantiatedExpenseDeduction: 0.0,
        atRiskExpenseAmount: 0.0,
        estimatedMissedTaxDeductionDollars: 0.0,
        isAto12WeekPeriodComplete: true,
        completedConsecutiveWeeks: 12,
        recommendations: const [],
        redFlags: const [
          AuditRedFlag(
            code: 'TR_2021_1_COMMUTE_RISK',
            severity: AuditRedFlagSeverity.critical,
            category: AuditRedFlagCategory.commuteWithoutBulkyTools,
            title: 'Regular commute without bulky tools',
            description: '5 trips to depot without bulky tools.',
            atoRulingRef: 'ATO TR 2021/1',
            affectedTripIds: ['t1', 't2', 't3', 't4', 't5'],
            remediationAction: 'Confirm bulky tools (>20kg) were carried.',
            estimatedAtRiskAud: 127.40,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AtoAuditShieldSheet(
              slaReport: const ContemporaneousScoreReport(
                totalEvaluatedTrips: 10,
                confirmedWithin7DaysCount: 10,
                pendingWithin7DaysCount: 0,
                breachedCount: 0,
                integrityScorePercent: 100.0,
                tripStatuses: [],
              ),
              calibrationResult: const OdometerCalibrationResult(
                vehicleId: 'veh_1',
                calibrationFactor: 1.000,
                driftPercent: 0.0,
                requiresRecalibrationAlert: false,
                anchorCount: 2,
                totalPhysicalDeltaKm: 500,
                totalGpsDeltaKm: 500,
                advisoryMessage: 'Calibrated.',
              ),
              fuelPlausibility: const FuelPlausibilityResult(
                totalFuelLitres: 80,
                claimedKm: 700,
                estimatedLitresPer100Km: 11.4,
                expectedMinLPer100Km: 7.5,
                expectedMaxLPer100Km: 16.5,
                isPlausible: true,
                hasSufficientData: true,
                statusLabel: 'Plausible',
                advisoryMessage: 'Plausible.',
              ),
              ghostTrips: const [],
              watchdogReport: TrackingWatchdogService.evaluateHealth(
                now: DateTime(2026, 11, 25),
                platform: DevicePlatformKind.ios,
              ),
              forensicReport: report,
            ),
          ),
        ),
      );

      expect(find.text('ATO TR 2021/1 Stress-Test Red Flags'), findsOneWidget);
      expect(find.text('Regular commute without bulky tools'), findsOneWidget);
      expect(find.text('CRITICAL'), findsOneWidget);
      expect(find.text('ATO TR 2021/1'), findsOneWidget);
      expect(
        find.text('Action: Confirm bulky tools (>20kg) were carried.'),
        findsOneWidget,
      );
      expect(find.text('At risk: \$127.40 AUD'), findsOneWidget);
    });
  });
}
