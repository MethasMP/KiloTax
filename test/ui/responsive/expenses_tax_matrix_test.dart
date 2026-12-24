import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/engine/evidence_review_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/evidence_expenses_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'package:kiloclaim/ui/screens/logbook/logbook_progress_screen.dart';
import 'package:kiloclaim/ui/screens/tax/tax_summary_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/device_matrix_harness.dart';

class _TestAppState extends AppState {
  @override
  void prewarmAuthConnection() {}
}

class _StubEvidenceReviewService extends EvidenceReviewService {
  const _StubEvidenceReviewService();

  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
    List<VehicleExpense> expenses,
  ) async {
    return {};
  }
}

Future<AppState> _buildSampleLogbookState() async {
  final state = _TestAppState();
  final now = DateTime.now();
  final logbookStart = DateTime(now.year, now.month, now.day)
      .subtract(const Duration(days: 28));

  await state.addVehicle(
    Vehicle(
      payloadKg: 900, seatingCapacity: 5, id: 'matrix-car',
      make: 'Toyota',
      model: 'HiLux SR5',
      regoPlate: 'TRD888',
      initialOdometer: 82421,
      taxMethod: TaxMethod.logbook,
      logbookStartDate: logbookStart,
    ),
  );

  state.startLogbookPeriod(
    startDate: logbookStart,
    startingOdometer: 82421,
  );

  state.recordTrip(
    Trip(
      id: 'matrix-trip-1',
      vehicleId: 'matrix-car',
      date: now,
      distanceKm: 28.4,
      startOdometer: 82421,
      endOdometer: 82449.4,
      classification: TripClassification.business,
      purpose: 'Deliver framing timber to Parramatta job site',
      originAddress: 'Bunnings Rydalmere',
      destinationAddress: '42 Church St, Parramatta NSW',
      taxMethod: TaxMethod.logbook,
    ),
  );

  state.recordTrip(
    Trip(
      id: 'matrix-trip-2',
      vehicleId: 'matrix-car',
      date: now.subtract(const Duration(days: 1)),
      distanceKm: 19.2,
      startOdometer: 82449.4,
      endOdometer: 82468.6,
      classification: TripClassification.business,
      purpose: '',
      originAddress: 'Home Depot',
      destinationAddress: 'Blacktown Industrial Park',
      taxMethod: TaxMethod.logbook,
    ),
  );

  state.recordExpense(
    VehicleExpense(
      id: 'matrix-exp-1',
      vehicleId: 'matrix-car',
      date: now,
      category: ExpenseCategory.toolsMaterials,
      amount: 184.50,
      supplier: 'Bunnings Warehouse Rydalmere',
      notes: 'Structural pine & galvanized bolts for deck frame',
      linkedTripId: 'matrix-trip-1',
    ),
  );

  state.recordExpense(
    VehicleExpense(
      id: 'matrix-exp-2',
      vehicleId: 'matrix-car',
      date: now.subtract(const Duration(days: 2)),
      category: ExpenseCategory.fuel,
      amount: 112.40,
      supplier: 'BP Service Station Silverwater',
      notes: 'Diesel refill',
      isVaultOnly: true,
    ),
  );

  return state;
}

Future<AppState> _buildSampleCpkState() async {
  final state = _TestAppState();
  final now = DateTime.now();

  await state.addVehicle(
    Vehicle(
      payloadKg: 900, seatingCapacity: 5, id: 'matrix-cpk-car',
      make: 'Ford',
      model: 'Ranger Wildtrak',
      regoPlate: 'CPK123',
      initialOdometer: 41200,
      taxMethod: TaxMethod.centsPerKm,
    ),
  );

  state.recordTrip(
    Trip(
      id: 'matrix-cpk-trip-1',
      vehicleId: 'matrix-cpk-car',
      date: now,
      distanceKm: 42.5,
      startOdometer: 41200,
      endOdometer: 41242.5,
      classification: TripClassification.business,
      purpose: 'Client quote and site inspection',
      originAddress: 'Penrith Depot',
      destinationAddress: 'Castle Hill Site',
      taxMethod: TaxMethod.centsPerKm,
    ),
  );

  return state;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Phase 1B device matrix — Expenses, Tax & Logbook', () {
    testWidgets(
      'EvidenceExpensesScreen renders cleanly across all 11 device profiles',
      (tester) async {
        final state = await _buildSampleLogbookState();
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: EvidenceExpensesScreen(onOpenPack: () {}),
          ),
          primaryCtaFinder: find.widgetWithText(FilledButton, 'Enter expense'),
          requireScrollAffordanceOnOverflow: true,
        );
      },
    );

    testWidgets(
      'ExpenseDetailScreen renders cleanly across all 11 device profiles',
      (tester) async {
        final state = await _buildSampleLogbookState();
        addTearDown(state.dispose);
        final sampleExpense = state.expenses.first;

        await pumpDeviceMatrix(
          tester,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: ExpenseDetailScreen(
              appState: state,
              merchant: sampleExpense.supplier ?? 'Bunnings Warehouse',
              amount: sampleExpense.amount,
              categoryName: sampleExpense.category.displayName,
              receiptDate: sampleExpense.date,
              existingExpense: sampleExpense,
              initialLinkedTripId: sampleExpense.linkedTripId,
            ),
          ),
          requireScrollAffordanceOnOverflow: false,
        );
      },
    );

    testWidgets(
      'TaxSummaryScreen (Logbook) renders cleanly across all 11 device profiles',
      (tester) async {
        final state = await _buildSampleLogbookState();
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: TaxSummaryScreen(
              evidenceService: const _StubEvidenceReviewService(),
              onSend: (_, __) async {},
            ),
          ),
          primaryCtaFinder: find.byKey(const ValueKey('tax-primary-action')),
          requireScrollAffordanceOnOverflow: true,
        );
      },
    );

    testWidgets(
      'TaxSummaryScreen (CPK) renders cleanly across all 11 device profiles',
      (tester) async {
        final state = await _buildSampleCpkState();
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: TaxSummaryScreen(
              evidenceService: const _StubEvidenceReviewService(),
              onSend: (_, __) async {},
            ),
          ),
          primaryCtaFinder: find.byKey(const ValueKey('tax-primary-action')),
          requireScrollAffordanceOnOverflow: true,
        );
      },
    );

    testWidgets(
      'LogbookProgressScreen renders cleanly across all 11 device profiles',
      (tester) async {
        final state = await _buildSampleLogbookState();
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const LogbookProgressScreen(),
          ),
          requireScrollAffordanceOnOverflow: false,
        );
      },
    );
  });
}
