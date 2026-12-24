import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kiloclaim/core/constants/app_constants.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/services/evidence/passive_trip_ingestion_service.dart';
import 'package:kiloclaim/ui/screens/trips/weekly_swipe_review_screen.dart';

void main() {
  const service = PassiveTripIngestionService();

  group('PassiveTripIngestionService.detectSource', () {
    test('detects Linkt, e-TAG, EastLink, ServiceM8, Tradify, Simpro, generic',
        () {
      expect(
        service.detectSource(
          fromAddress: 'statements@linkt.com.au',
          subject: 'Your weekly toll statement',
          bodyText: 'Thank you for travelling with Linkt.',
        ),
        PassiveIngestionSource.linktToll,
      );
      expect(
        service.detectSource(
          fromAddress: 'noreply@mye-toll.com.au',
          subject: 'e-TAG Trip Statement',
          bodyText: 'Sydney Harbour Bridge toll charge.',
        ),
        PassiveIngestionSource.etagToll,
      );
      expect(
        service.detectSource(
          fromAddress: 'billing@eastlink.com.au',
          subject: 'EastLink Statement',
          bodyText: '12/05/2026 EastLink Ringwood to Dandenong \$5.85',
        ),
        PassiveIngestionSource.eastLinkToll,
      );
      expect(
        service.detectSource(
          fromAddress: 'invoices@servicem8.com',
          subject: 'Invoice INV-4412 from Sparky Co',
          bodyText: 'Job #4412 completed.',
        ),
        PassiveIngestionSource.serviceM8Invoice,
      );
      expect(
        service.detectSource(
          fromAddress: 'notifications@tradifyhq.com',
          subject: 'Tradify Job #8821 Invoice',
          bodyText: 'Site Address: 42 George St Parramatta NSW',
        ),
        PassiveIngestionSource.tradifyInvoice,
      );
      expect(
        service.detectSource(
          fromAddress: 'billing@simprosuite.com',
          subject: 'Simpro Invoice #9012',
          bodyText: 'Client: Acme Builders',
        ),
        PassiveIngestionSource.simproInvoice,
      );
      expect(
        service.detectSource(
          fromAddress: 'accounts@localhardware.com.au',
          subject: 'Receipt #123',
          bodyText: 'Thank you for your purchase.',
        ),
        PassiveIngestionSource.genericEmail,
      );
    });
  });

  group('PassiveTripIngestionService toll parsing & confidence routing', () {
    test('parses Linkt dash-route and pipe-delimited toll lines', () {
      const body = '''
Your Linkt Trip Summary
12/05/2026 M7 Westlink - Eastern Creek to Norwest \$6.42
12 May 2026 | CityLink | Burnley Tunnel | \$7.10
''';

      final candidates = service.parseInboundEmail(
        fromAddress: 'statements@linkt.com.au',
        subject: 'Linkt Weekly Statement',
        bodyText: body,
        existingTrips: const [],
        marginalTaxRate: 0.325,
      );

      expect(candidates, hasLength(2));

      // First line: explicit origin -> destination => autoApproved (>= 0.85)
      final m7 = candidates[0];
      expect(m7.source, PassiveIngestionSource.linktToll);
      expect(m7.date, DateTime(2026, 5, 12));
      expect(m7.originLabel, 'Eastern Creek');
      expect(m7.destinationLabel, 'Norwest');
      expect(m7.amountAud, closeTo(6.42, 0.001));
      expect(m7.estimatedDistanceKm, 18.0);
      expect(m7.confidenceScore, greaterThanOrEqualTo(0.85));
      expect(m7.status, PassiveCandidateStatus.autoApproved);
      final expectedTaxBack =
          ((18.0 * AppConstants.centsPerKmRate2026 * 0.325) * 100).round() /
              100.0;
      expect(m7.estimatedTaxBackAud, closeTo(expectedTaxBack, 0.001));

      // Second line: single tunnel/gantry => pendingReview (< 0.85)
      final cityLink = candidates[1];
      expect(cityLink.source, PassiveIngestionSource.linktToll);
      expect(cityLink.date, DateTime(2026, 5, 12));
      expect(cityLink.originLabel, 'CityLink');
      expect(cityLink.destinationLabel, 'Burnley Tunnel');
      expect(cityLink.amountAud, closeTo(7.10, 0.001));
      expect(cityLink.confidenceScore, lessThan(0.85));
      expect(cityLink.status, PassiveCandidateStatus.pendingReview);
    });

    test('parses e-TAG toll line with timestamp', () {
      const body =
          '14/05/2026 08:15 M2 Hills - Pennant Hills to Lane Cove \$9.20';

      final candidates = service.parseInboundEmail(
        fromAddress: 'noreply@mye-toll.com.au',
        subject: 'e-TAG Statement',
        bodyText: body,
        existingTrips: const [],
      );

      expect(candidates, hasLength(1));
      expect(candidates.first.source, PassiveIngestionSource.etagToll);
      expect(candidates.first.date, DateTime(2026, 5, 14, 8, 15));
      expect(candidates.first.originLabel, 'Pennant Hills');
      expect(candidates.first.destinationLabel, 'Lane Cove');
      expect(candidates.first.amountAud, closeTo(9.20, 0.001));
      expect(candidates.first.status, PassiveCandidateStatus.autoApproved);
    });
  });

  group('PassiveTripIngestionService job invoice extraction', () {
    test('extracts ServiceM8 invoice with job ref, client, site, date & total',
        () {
      const body = '''
Tax Invoice
Job #4821
Client: Harbourview Strata Pty Ltd
Site Address: 88 Pacific Hwy, North Sydney NSW 2060
Date: 15/05/2026
Total: \$1,240.00
''';

      final candidates = service.parseInboundEmail(
        fromAddress: 'invoices@servicem8.com',
        subject: 'Invoice for Job #4821',
        bodyText: body,
        existingTrips: const [],
      );

      expect(candidates, hasLength(1));
      final c = candidates.first;
      expect(c.source, PassiveIngestionSource.serviceM8Invoice);
      expect(c.jobReference, 'Job #4821');
      expect(c.merchantOrClientName, 'Harbourview Strata Pty Ltd');
      expect(c.destinationLabel, '88 Pacific Hwy, North Sydney NSW 2060');
      expect(c.date, DateTime(2026, 5, 15));
      expect(c.amountAud, closeTo(1240.0, 0.01));
      expect(c.confidenceScore, greaterThanOrEqualTo(0.85));
      expect(c.status, PassiveCandidateStatus.autoApproved);
    });

    test('routes partial Tradify invoice (no site address) to pendingReview',
        () {
      const body = '''
Tradify Invoice
Invoice #TR-904
Client: Bayside Plumbing
Date: 16 May 2026
Amount Due: \$450.00
''';

      final candidates = service.parseInboundEmail(
        fromAddress: 'billing@tradifyhq.com',
        subject: 'Tradify Invoice #TR-904',
        bodyText: body,
        existingTrips: const [],
      );

      expect(candidates, hasLength(1));
      final c = candidates.first;
      expect(c.source, PassiveIngestionSource.tradifyInvoice);
      expect(c.jobReference, 'INV-TR-904');
      expect(c.merchantOrClientName, 'Bayside Plumbing');
      expect(c.confidenceScore, lessThan(0.85));
      expect(c.status, PassiveCandidateStatus.pendingReview);
    });
  });

  group('PassiveTripIngestionService deduplication', () {
    test('skips candidate when active trip exists within ±45 minutes', () {
      final existing = [
        Trip(
          id: 'trip_1',
          vehicleId: 'veh_1',
          distanceKm: 19.2,
          date: DateTime(2026, 5, 14, 8, 35),
          purpose: 'Morning site run',
        ),
      ];

      final candidates = service.parseInboundEmail(
        fromAddress: 'noreply@mye-toll.com.au',
        subject: 'e-TAG Statement',
        bodyText:
            '14/05/2026 08:15 M2 Hills - Pennant Hills to Lane Cove \$9.20',
        existingTrips: existing,
      );

      expect(candidates, isEmpty);
    });

    test('skips candidate on same date with matching destination substring',
        () {
      final existing = [
        Trip(
          id: 'trip_2',
          vehicleId: 'veh_1',
          distanceKm: 16.0,
          date: DateTime(2026, 5, 12, 14, 30),
          purpose: 'Client quote',
          destinationAddress: 'Norwest Business Park NSW',
        ),
      ];

      final candidates = service.parseInboundEmail(
        fromAddress: 'statements@linkt.com.au',
        subject: 'Linkt Statement',
        bodyText: '12/05/2026 M7 Westlink - Eastern Creek to Norwest \$6.42',
        existingTrips: existing,
      );

      expect(candidates, isEmpty);
    });

    test('ignores soft-deleted trips during deduplication', () {
      final existing = [
        Trip(
          id: 'trip_deleted',
          vehicleId: 'veh_1',
          distanceKm: 16.0,
          date: DateTime(2026, 5, 12, 14, 30),
          purpose: 'Client quote',
          destinationAddress: 'Norwest Business Park NSW',
          deletedAt: DateTime(2026, 5, 12, 15, 0),
        ),
      ];

      final candidates = service.parseInboundEmail(
        fromAddress: 'statements@linkt.com.au',
        subject: 'Linkt Statement',
        bodyText: '12/05/2026 M7 Westlink - Eastern Creek to Norwest \$6.42',
        existingTrips: existing,
      );

      expect(candidates, hasLength(1));
    });
  });

  group('PassiveTripIngestionService state transitions & serialization', () {
    final sampleCandidate = PassiveTripCandidate(
      id: 'cand_1',
      source: PassiveIngestionSource.serviceM8Invoice,
      date: DateTime(2026, 5, 15, 9, 0),
      originLabel: 'Base / Depot',
      destinationLabel: '88 Pacific Hwy, North Sydney',
      estimatedDistanceKm: 15.0,
      amountAud: 890.0,
      merchantOrClientName: 'Harbourview Strata',
      jobReference: 'Job #4821',
      confidenceScore: 0.76,
      suggestedClassification: TripClassification.business,
      status: PassiveCandidateStatus.pendingReview,
      estimatedTaxBackAud: 4.44,
      rawReferenceId: 'servicem8_20260515_job_4821',
    );

    test('approveCandidate transitions to userApproved and builds Trip', () {
      final result = service.approveCandidate(
        sampleCandidate,
        classification: TripClassification.business,
        vehicleId: 'ute_hilux_1',
      );

      expect(result.candidate.status, PassiveCandidateStatus.userApproved);
      expect(
        result.candidate.suggestedClassification,
        TripClassification.business,
      );
      expect(result.trip.vehicleId, 'ute_hilux_1');
      expect(result.trip.classification, TripClassification.business);
      expect(result.trip.distanceKm, 15.0);
      expect(result.trip.evidenceSource, 'passive_servicem8_invoice');
      expect(result.trip.purpose, contains('Inferred from ServiceM8'));
      expect(result.trip.purpose, contains('Job #4821'));
      expect(result.trip.jobReference, 'Job #4821');
    });

    test('dismissCandidate transitions to dismissed', () {
      final dismissed = service.dismissCandidate(sampleCandidate);
      expect(dismissed.status, PassiveCandidateStatus.dismissed);
    });

    test('PassiveTripCandidate JSON round-trip preserves all fields', () {
      final decoded = PassiveTripCandidate.fromJson(sampleCandidate.toJson());
      expect(decoded, sampleCandidate);
    });
  });

  group('WeeklySwipeReviewScreen widget tests', () {
    List<PassiveTripCandidate> buildSampleQueue() => [
          PassiveTripCandidate(
            id: 'c_linkt',
            source: PassiveIngestionSource.linktToll,
            date: DateTime(2026, 5, 12),
            originLabel: 'CityLink',
            destinationLabel: 'Burnley Tunnel',
            estimatedDistanceKm: 12.0,
            amountAud: 7.10,
            merchantOrClientName: 'Linkt (CityLink)',
            confidenceScore: 0.78,
            suggestedClassification: TripClassification.business,
            status: PassiveCandidateStatus.pendingReview,
            estimatedTaxBackAud: 3.55,
            rawReferenceId: 'linkt_1',
          ),
          PassiveTripCandidate(
            id: 'c_sm8',
            source: PassiveIngestionSource.serviceM8Invoice,
            date: DateTime(2026, 5, 15),
            originLabel: 'Base / Depot',
            destinationLabel: '42 George St Parramatta',
            estimatedDistanceKm: 15.0,
            amountAud: 540.0,
            merchantOrClientName: 'Bayside Strata',
            jobReference: 'Job #8821',
            confidenceScore: 0.76,
            suggestedClassification: TripClassification.business,
            status: PassiveCandidateStatus.pendingReview,
            estimatedTaxBackAud: 4.44,
            rawReferenceId: 'sm8_1',
          ),
          PassiveTripCandidate(
            id: 'c_tradify',
            source: PassiveIngestionSource.tradifyInvoice,
            date: DateTime(2026, 5, 16),
            originLabel: 'Base / Depot',
            destinationLabel: '19 Pitt St Sydney',
            estimatedDistanceKm: 10.0,
            amountAud: 320.0,
            merchantOrClientName: 'Metro Retail',
            jobReference: 'INV-302',
            confidenceScore: 0.74,
            suggestedClassification: TripClassification.business,
            status: PassiveCandidateStatus.pendingReview,
            estimatedTaxBackAud: 2.96,
            rawReferenceId: 'tradify_1',
          ),
        ];

    testWidgets(
      'displays provenance badge, metrics, and supports Business/Personal/Skip button flows',
      (tester) async {
        final approvals = <(String, TripClassification)>[];
        final dismissals = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: WeeklySwipeReviewScreen(
              candidates: buildSampleQueue(),
              showCarEstimate: true,
              onApprove: (c, cls) => approvals.add((c.id, cls)),
              onDismiss: (c) => dismissals.add(c.id),
            ),
          ),
        );

        // Card 1: Linkt provenance badge + metrics
        expect(find.text('Inferred from Linkt'), findsOneWidget);
        expect(find.text('Burnley Tunnel'), findsOneWidget);
        expect(find.text('12.0 km'), findsOneWidget);
        expect(find.text('+\$3.55'), findsOneWidget);

        // Verify 48dp+ tradie-ergonomic touch targets
        final businessSize = tester.getSize(
          find.byKey(const ValueKey('passive_action_business')),
        );
        final personalSize = tester.getSize(
          find.byKey(const ValueKey('passive_action_personal')),
        );
        final skipSize = tester.getSize(
          find.byKey(const ValueKey('passive_action_skip')),
        );
        expect(businessSize.height, greaterThanOrEqualTo(48));
        expect(personalSize.height, greaterThanOrEqualTo(48));
        expect(skipSize.height, greaterThanOrEqualTo(48));

        // Tap Business on Card 1
        await tester.tap(find.byKey(const ValueKey('passive_action_business')));
        await tester.pumpAndSettle();
        expect(approvals, [('c_linkt', TripClassification.business)]);

        // Card 2: ServiceM8 provenance badge
        expect(find.text('Inferred from ServiceM8'), findsOneWidget);
        expect(find.text('42 George St Parramatta'), findsOneWidget);

        // Tap Personal on Card 2
        await tester.tap(find.byKey(const ValueKey('passive_action_personal')));
        await tester.pumpAndSettle();
        expect(approvals, [
          ('c_linkt', TripClassification.business),
          ('c_sm8', TripClassification.personal),
        ]);

        // Card 3: Tradify provenance badge -> tap Skip
        expect(find.text('Inferred from Tradify'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('passive_action_skip')));
        await tester.pumpAndSettle();
        expect(dismissals, ['c_tradify']);

        // Completed state shown
        expect(find.text('All caught up'), findsOneWidget);
      },
    );

    testWidgets(
      'supports Dismissible swipe right (Business) and swipe left (Personal)',
      (tester) async {
        final approvals = <(String, TripClassification)>[];
        final queue = buildSampleQueue().take(2).toList();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: WeeklySwipeReviewScreen(
              candidates: queue,
              onApprove: (c, cls) => approvals.add((c.id, cls)),
              onDismiss: (_) {},
            ),
          ),
        );

        // Swipe right on Card 1 => Business
        await tester.drag(
          find.byKey(const ValueKey('passive_swipe_card_c_linkt')),
          const Offset(500, 0),
        );
        await tester.pumpAndSettle();
        expect(approvals, [('c_linkt', TripClassification.business)]);

        // Swipe left on Card 2 => Personal
        await tester.drag(
          find.byKey(const ValueKey('passive_swipe_card_c_sm8')),
          const Offset(-500, 0),
        );
        await tester.pumpAndSettle();
        expect(approvals, [
          ('c_linkt', TripClassification.business),
          ('c_sm8', TripClassification.personal),
        ]);

        // Completed state shown
        expect(find.text('All caught up'), findsOneWidget);
      },
    );
  });
}
