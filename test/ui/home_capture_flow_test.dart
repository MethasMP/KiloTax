import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/driving_live_ticker.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/scan_receipt_screen.dart';
import 'package:kiloclaim/ui/screens/home/main_scaffold_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  var scannerCalls = 0;
  setUp(() {
    scannerCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('cunning_document_scanner'), (_) async {
      scannerCalls++;
      return null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('cunning_document_scanner'), null);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppState> state({TaxMethod method = TaxMethod.logbook}) async {
    final result = AppState();
    await result.addVehicle(Vehicle(
        id: 'car',
        make: 'Toyota',
        model: 'Corolla',
        taxMethod: method,
        initialOdometer: 42000,
        bluetoothDeviceName: 'Car audio'));
    addTearDown(result.dispose);
    return result;
  }

  test('a saved car connection does not claim verified hardware connectivity',
      () async {
    final app = await state();
    expect(app.isBluetoothLinked, isFalse);
    await app.checkRealBluetoothConnection();
    expect(app.isBluetoothLinked, isFalse);
  });

  test(
      'finished GPS drive remains unclassified for later review and cannot duplicate',
      () async {
    final app = await state();
    app.startLiveDrive();
    app.updateLiveDriveDistance(14.2);
    final trip = app.finishLiveDriveForReview();
    expect(trip, isNotNull);
    expect(app.trips.single.distanceKm, 14.2);
    expect(app.trips.single.classification, TripClassification.unclassified);
    expect(app.trips.single.purpose, isEmpty);
    expect(app.trips.single.evidenceSource, 'gps_recorded');
    expect(app.isDriving, isFalse);
    expect(app.finishLiveDriveForReview(), isNull);
    expect(app.trips, hasLength(1));
  });

  test('zero-distance finish preserves recording without inventing a trip',
      () async {
    final app = await state();
    app.startLiveDrive();
    expect(app.finishLiveDriveForReview(), isNull);
    expect(app.trips, isEmpty);
    expect(app.isDriving, isTrue);
    app.endLiveDrive();
  });

  for (final method in TaxMethod.values) {
    testWidgets(
        'Scan opens the camera and offers gallery after cancel for $method',
        (t) async {
      final app = await state(method: method);
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(home: MainScaffoldScreen()),
      ));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Scan receipt'));
      await t.pumpAndSettle();
      expect(scannerCalls, 1);
      expect(find.byType(ScanReceiptScreen), findsOneWidget);
      expect(find.text('Choose a photo'), findsOneWidget);
      expect(find.text('Add a past trip'), findsNothing);
      Navigator.of(t.element(find.byType(ScanReceiptScreen))).pop();
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Scan receipt'), findsOneWidget);
    });
  }

  testWidgets(
      'active drive shows distance and review action without money ticker',
      (t) async {
    final app = await state();
    app.startLiveDrive();
    app.updateLiveDriveDistance(14.2);
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: DrivingLiveTicker(appState: app))));
    await t.pump();
    expect(find.text('14.2 km'), findsOneWidget);
    expect(find.text('Finish & review'), findsOneWidget);
    expect(find.textContaining(r'$'), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    app.endLiveDrive();
  });

  for (final accept in [false, true]) {
    testWidgets('receipt trip suggestion requires explicit acceptance $accept',
        (t) async {
      final app = await state();
      app.recordTrip(Trip(
          id: 'suggested',
          vehicleId: 'car',
          date: DateTime.now(),
          distanceKm: 14.2,
          startOdometer: 42000,
          endOdometer: 42014.2,
          classification: TripClassification.business,
          purpose: 'Install client kitchen'));
      await t.pumpWidget(MaterialApp(
          home: ExpenseDetailScreen(
              appState: app,
              merchant: 'Bunnings',
              amount: 82.4,
              categoryName: ExpenseCategory.toolsMaterials.displayName,
              receiptDate: DateTime.now(),
              initialLinkedTripId: 'suggested',
              autoMatchReason: 'Same day as your drive')));
      await t.pumpAndSettle();
      final suggestion = find.byKey(const ValueKey('accept-suggested-trip'));
      await t.ensureVisible(suggestion);
      expect(find.textContaining('14.2 km'), findsNothing);
      if (accept) {
        await t.tap(suggestion);
        await t.pumpAndSettle();
        expect(find.textContaining('14.2 km'), findsOneWidget);
      }
      final save = find.text('Save');
      await t.ensureVisible(save);
      await t.runAsync(() async {
        await t.tap(save);
      });
      for (var i = 0; i < 100 && app.expenses.isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(app.expenses.single.linkedTripId, accept ? 'suggested' : isNull);
    });
  }
}
