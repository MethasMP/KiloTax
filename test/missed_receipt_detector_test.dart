import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/trade_persona.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/evidence/missed_receipt_detector.dart';
import 'package:kiloclaim/ui/screens/dashboard/task_home_body.dart';
import 'package:kiloclaim/ui/screens/expenses/scan_receipt_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/main_menu_fixtures.dart' show AuditState;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cunning_document_scanner'),
      (_) async => null,
    );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('cunning_document_scanner'),
      null,
    );
  });

  group('MissedReceiptDetector', () {
    test('flags business trip to trade merchant with no expenses', () {
      final tripTime = DateTime(2026, 11, 20, 14, 15);
      final bunningsTrip = Trip(
        id: 't_bunnings',
        vehicleId: 'veh_1',
        distanceKm: 11.4,
        date: tripTime,
        purpose: 'Job supplies',
        destinationAddress: 'Bunnings Alexandria, NSW',
      );

      final candidates = MissedReceiptDetector.detectMissedReceipts(
        trips: [bunningsTrip],
        expenses: const [],
      );

      expect(candidates, hasLength(1));
      expect(candidates.first.id, 'missed_receipt_t_bunnings');
      expect(candidates.first.trip.id, 't_bunnings');
      expect(candidates.first.merchantName, 'Bunnings Warehouse');
      expect(candidates.first.tripTimestamp, tripTime);
      expect(candidates.first.promptText, contains('Bunnings Warehouse'));
      expect(candidates.first.promptText, contains('14:15'));
    });

    test('matches trade and fuel merchants across destination, origin, and purpose',
        () {
      final base = DateTime(2026, 11, 20, 8, 0);
      final trips = [
        Trip(
          id: 't_reece',
          vehicleId: 'veh_1',
          date: base,
          purpose: 'Pickup fittings',
          originAddress: 'Reece Plumbing Penrith',
        ),
        Trip(
          id: 't_bp',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 2)),
          purpose: 'Refuel at BP Mascot',
        ),
        Trip(
          id: 't_shell',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 4)),
          purpose: 'Diesel run',
          destinationAddress: 'Shell Coles Express Parramatta',
        ),
        Trip(
          id: 't_ampol',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 6)),
          purpose: 'Ampol stop',
        ),
        Trip(
          id: 't_7eleven',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 8)),
          purpose: 'Fuel',
          destinationAddress: '7-Eleven Fitzroy',
        ),
        Trip(
          id: 't_caltex',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 10)),
          purpose: 'Fuel',
          destinationAddress: 'Caltex Woolworths',
        ),
        Trip(
          id: 't_mitre10',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 12)),
          purpose: 'Timber',
          destinationAddress: 'Mitre 10 Bondi',
        ),
        Trip(
          id: 't_total_tools',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 14)),
          purpose: 'Drill bits at Total Tools',
        ),
        Trip(
          id: 't_sydney_tools',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 16)),
          purpose: 'Blades at Sydney Tools',
        ),
        Trip(
          id: 't_false_positive',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 18)),
          purpose: 'Deliver seashell tiles to subpost site',
          destinationAddress: '12 Oak St',
        ),
      ];

      final candidates = MissedReceiptDetector.detectMissedReceipts(
        trips: trips,
        expenses: const [],
        persona: TradePersona.plumber,
      );

      expect(candidates.map((c) => c.trip.id), [
        't_sydney_tools',
        't_total_tools',
        't_mitre10',
        't_caltex',
        't_7eleven',
        't_ampol',
        't_shell',
        't_bp',
        't_reece',
      ]);
      expect(
        candidates.where((c) => c.trip.id == 't_false_positive'),
        isEmpty,
      );
    });

    test('ignores deleted and personal trips, keeps unclassified merchant trips',
        () {
      final now = DateTime(2026, 11, 20, 10, 0);
      final trips = [
        Trip(
          id: 'deleted_trip',
          vehicleId: 'veh_1',
          date: now,
          purpose: 'Bunnings',
          deletedAt: now,
        ),
        Trip(
          id: 'personal_trip',
          vehicleId: 'veh_1',
          date: now,
          purpose: 'Weekend Bunnings',
          classification: TripClassification.personal,
        ),
        Trip(
          id: 'unclassified_trip',
          vehicleId: 'veh_1',
          date: now,
          purpose: 'Bunnings Tempe',
          classification: TripClassification.unclassified,
        ),
      ];

      final candidates = MissedReceiptDetector.detectMissedReceipts(
        trips: trips,
        expenses: const [],
      );

      expect(candidates, hasLength(1));
      expect(candidates.single.trip.id, 'unclassified_trip');
    });

    test(
        'ignores trips linked via linkedTripId, linkedExpenseIds, or evidenceLinks',
        () {
      final base = DateTime(2026, 11, 20, 9, 0);
      final exp1 = VehicleExpense(
        id: 'exp_1',
        vehicleId: 'veh_1',
        amount: 45,
        category: ExpenseCategory.toolsMaterials,
        date: base.add(const Duration(days: 2)),
        linkedTripId: 'trip_by_expense',
      );
      final exp2 = VehicleExpense(
        id: 'exp_2',
        vehicleId: 'veh_1',
        amount: 60,
        category: ExpenseCategory.toolsMaterials,
        date: base.add(const Duration(days: 3)),
      );
      final exp3 = VehicleExpense(
        id: 'exp_3',
        vehicleId: 'veh_1',
        amount: 90,
        category: ExpenseCategory.fuel,
        date: base.add(const Duration(days: 4)),
      );

      final trips = [
        Trip(
          id: 'trip_by_expense',
          vehicleId: 'veh_1',
          date: base,
          purpose: 'Bunnings',
        ),
        Trip(
          id: 'trip_by_linked_ids',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 3)),
          purpose: 'Reece',
          linkedExpenseIds: const ['exp_2'],
        ),
        Trip(
          id: 'trip_by_evidence_link',
          vehicleId: 'veh_1',
          date: base.add(const Duration(hours: 6)),
          purpose: 'BP Fuel',
          evidenceLinks: [
            TripEvidenceLink(
              id: 'lnk_1',
              tripId: 'trip_by_evidence_link',
              expenseId: 'exp_3',
              linkKind: EvidenceLinkKind.corroboration,
            ),
          ],
        ),
      ];

      final candidates = MissedReceiptDetector.detectMissedReceipts(
        trips: trips,
        expenses: [exp1, exp2, exp3],
      );

      expect(candidates, isEmpty);
    });

    test(
        'respects ±45m window, same vehicleId, stoppedAt, and deleted expenses',
        () {
      final tripStart = DateTime(2026, 11, 20, 12, 0);
      final tripEnd = DateTime(2026, 11, 20, 13, 0);

      final tripMatchedByStop = Trip(
        id: 'trip_matched_stop',
        vehicleId: 'veh_1',
        date: tripStart,
        stoppedAt: tripEnd,
        purpose: 'Total Tools',
      );
      final tripOtherVehicle = Trip(
        id: 'trip_other_vehicle',
        vehicleId: 'veh_2',
        date: tripStart,
        purpose: 'Bunnings',
      );
      final tripOutsideWindow = Trip(
        id: 'trip_outside',
        vehicleId: 'veh_1',
        date: tripStart.add(const Duration(hours: 4)),
        purpose: 'Ampol',
      );

      final nearbyExp = VehicleExpense(
        id: 'exp_nearby',
        vehicleId: 'veh_1',
        amount: 55,
        category: ExpenseCategory.toolsMaterials,
        date: tripEnd.add(const Duration(minutes: 45)),
      );
      final deletedExpForOtherVeh = VehicleExpense(
        id: 'exp_deleted',
        vehicleId: 'veh_2',
        amount: 55,
        category: ExpenseCategory.toolsMaterials,
        date: tripStart,
        deletedAt: tripStart,
      );
      final outsideExp = VehicleExpense(
        id: 'exp_outside',
        vehicleId: 'veh_1',
        amount: 55,
        category: ExpenseCategory.fuel,
        date: tripStart.add(const Duration(hours: 4, minutes: 46)),
      );

      final candidates = MissedReceiptDetector.detectMissedReceipts(
        trips: [tripMatchedByStop, tripOtherVehicle, tripOutsideWindow],
        expenses: [nearbyExp, deletedExpForOtherVeh, outsideExp],
      );

      expect(
        candidates.map((c) => c.trip.id),
        containsAll(['trip_other_vehicle', 'trip_outside']),
      );
      expect(
        candidates.where((c) => c.trip.id == 'trip_matched_stop'),
        isEmpty,
      );
    });
  });

  group('TaskHomeBody MissedReceipt card wiring', () {
    testWidgets('shows missed receipt card and opens ScanReceiptScreen on tap',
        (tester) async {
      final state = AuditState();
      addTearDown(state.dispose);
      await state.addVehicle(Vehicle(
        id: 'veh-home',
        make: 'Ford',
        model: 'Ranger',
        initialOdometer: 1000,
        taxMethod: TaxMethod.logbook,
      ));
      state.recordTrip(Trip(
        id: 'trip-bunnings',
        vehicleId: 'veh-home',
        date: DateTime.now(),
        startOdometer: 1000,
        endOdometer: 1014,
        distanceKm: 14,
        purpose: 'Timber pickup',
        destinationAddress: 'Bunnings Alexandria, NSW',
        classification: TripClassification.business,
        taxMethod: TaxMethod.logbook,
      ));

      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: TaskHomeBody(appState: state)),
        ),
      ));
      await tester.pumpAndSettle();

      final cardFinder =
          find.byKey(const ValueKey('home-missed-receipt-card'));
      await tester.scrollUntilVisible(
        cardFinder,
        200.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(cardFinder, findsOneWidget);
      expect(find.text('MISSED RECEIPT?'), findsOneWidget);
      expect(find.textContaining('Bunnings Warehouse'), findsAtLeastNWidgets(1));

      final buttonFinder = find.descendant(
        of: cardFinder,
        matching: find.byType(FilledButton),
      );
      expect(buttonFinder, findsOneWidget);
      final buttonSize = tester.getSize(buttonFinder);
      expect(buttonSize.height, greaterThanOrEqualTo(48.0));
      expect(buttonSize.width, greaterThanOrEqualTo(48.0));

      await tester.ensureVisible(buttonFinder);
      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();

      expect(find.byType(ScanReceiptScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
