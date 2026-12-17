import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/receipts/receipt_inbox_service.dart';
import 'package:kiloclaim/services/receipts/receipt_workflow_policy.dart';
import 'package:kiloclaim/ui/screens/expenses/widgets/receipt_inbox_draft_card.dart';

void main() {
  group('ReceiptWorkflowPolicy non-receipt POI guard', () {
    const policy = ReceiptWorkflowPolicy();
    final tripTime = DateTime(2026, 5, 12, 14, 15);
    final bunningsTrip = Trip(
      id: 'trip-1',
      vehicleId: 'veh-1',
      date: tripTime,
      stoppedAt: tripTime,
      originAddress: 'Home Depot',
      destinationAddress: 'Bunnings Warehouse Alexandria',
      distanceKm: 12.4,
      purpose: 'Bunnings Warehouse',
      classification: TripClassification.business,
      detectedPoi: const {'merchantName': 'Bunnings Warehouse'},
    );

    test('does not inject nearby trip POI merchant onto a non-receipt image',
        () {
      final result = policy.analyseWithContext(
        'TOYOTA HILUX',
        fallbackDate: tripTime,
        trips: [bunningsTrip],
      );

      expect(result.merchant, isNot(contains('Bunnings')));
      expect(result.amount, 0.0);
    });

    test('still injects nearby trip POI merchant on a real smudged receipt',
        () {
      final result = policy.analyseWithContext(
        'TAX INVOICE\n12/05/2026 14:20\nTOTAL \$42.50\nGST \$3.86\nEFTPOS',
        fallbackDate: tripTime,
        trips: [bunningsTrip],
      );

      expect(result.merchant, 'Bunnings Warehouse');
      expect(result.amount, closeTo(42.50, 0.001));
      expect(result.category, ExpenseCategory.toolsMaterials);
    });
  });

  group('ReceiptDraft suspectedNonReceipt serialization & card UI', () {
    test('round-trips suspectedNonReceipt through JSON', () {
      final draft = ReceiptDraft(
        VehicleExpense(
          id: 'exp-1',
          vehicleId: 'veh-1',
          amount: 0,
          category: ExpenseCategory.otherBusiness,
          date: DateTime(2026, 5, 12),
        ),
        processed: true,
        suspectedNonReceipt: true,
      );

      final restored = ReceiptDraft.fromJson(draft.toJson());
      expect(restored.suspectedNonReceipt, isTrue);
    });

    testWidgets('renders Not a receipt? pill and triggers 1-tap Discard',
        (tester) async {
      var discarded = false;
      final draft = ReceiptDraft(
        VehicleExpense(
          id: 'exp-2',
          vehicleId: 'veh-1',
          amount: 0,
          category: ExpenseCategory.otherBusiness,
          date: DateTime(2026, 5, 12),
        ),
        processed: true,
        suspectedNonReceipt: true,
        issues: const [
          'This photo may not be a receipt — verify details or discard',
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptInboxDraftCard(
              draft: draft,
              onDiscard: () => discarded = true,
            ),
          ),
        ),
      );

      expect(find.text('Not a receipt?'), findsWidgets);
      expect(find.text('Discard'), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await tester.pump();

      expect(discarded, isTrue);
    });
  });
}
