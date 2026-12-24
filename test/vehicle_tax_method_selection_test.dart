import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/constants/app_constants.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/vehicle/australian_vehicle_catalog.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Vehicle Setup Flow - Stage 3: Tax Method Selection (Gestalt & Poteto)',
      () {
    testWidgets(
        'Renders CPK and Logbook with Gestalt visual parity and domain substantiation',
        (tester) async {
      Vehicle? createdVehicle;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleSetupFlow(
              initialStage: VehicleSetupStage.taxMethod,
              initialVehicle: const AustralianVehicleCatalogEntry(
                  make: 'Fixture',
                  model: 'Car',
                  vehicleType: VehicleType.car,
                  fuelType: 'Diesel',
                  payloadKg: 999,
                  seatingCapacity: 8),
              onVehicleCreated: (v) => createdVehicle = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Maximise your ATO claim'), findsOneWidget);
      expect(find.text('Logbook method'), findsOneWidget);
      expect(find.text('Recommended'), findsOneWidget);
      expect(find.text('Cents per kilometre'), findsOneWidget);
      expect(find.text('Compare methods'), findsNothing);
      expect(find.text('RECOMMENDED FOR UTES'), findsNothing);
      expect(find.textContaining('business-use percentage of actual car costs'),
          findsOneWidget);

      await tester.ensureVisible(find.text('Logbook method'));
      await tester.tap(find.text('Logbook method'));
      await tester.pumpAndSettle();
      final nextBtn = find.text('Continue to Auto-Track');
      await tester.ensureVisible(nextBtn);
      await tester.pump();
      await tester.tap(nextBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Finish vehicle creation from Bluetooth screen
      final finishBtn = find.text('Save car connection');
      await tester.ensureVisible(finishBtn);
      await tester.pump();
      await tester.tap(finishBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify the recommended Auto-Compare logbook method is saved.
      expect(createdVehicle, isNotNull);
      expect(createdVehicle!.taxMethod, equals(TaxMethod.logbook));
      expect(createdVehicle!.autoCompareBoth, isTrue);
      expect(createdVehicle!.logbookStartDate, isNull);
    });

    testWidgets(
        'Explicitly selecting Cents per Km produces CPK vehicle when submitted',
        (tester) async {
      Vehicle? createdVehicle;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleSetupFlow(
              initialStage: VehicleSetupStage.taxMethod,
              initialVehicle: const AustralianVehicleCatalogEntry(
                  make: 'Fixture',
                  model: 'Car',
                  vehicleType: VehicleType.car,
                  fuelType: 'Diesel',
                  payloadKg: 999,
                  seatingCapacity: 8),
              onVehicleCreated: (v) => createdVehicle = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select CPK method
      final cpkCard = find.text('Cents per kilometre');
      await tester.ensureVisible(cpkCard);
      await tester.pumpAndSettle();
      await tester.tap(cpkCard);
      await tester.pumpAndSettle();

      // Proceed with the explicitly selected CPK method.
      final nextBtn = find.text('Continue to Auto-Track');
      await tester.ensureVisible(nextBtn);
      await tester.pump();
      await tester.tap(nextBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Finish vehicle creation
      final finishBtn = find.text('Save car connection');
      await tester.ensureVisible(finishBtn);
      await tester.pump();
      await tester.tap(finishBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(createdVehicle, isNotNull);
      expect(createdVehicle!.taxMethod, equals(TaxMethod.centsPerKm));
      expect(createdVehicle!.logbookStartDate, isNull);
    });

    testWidgets(
        'Commercial vehicle (truck) displays Section 8-1 Actual Expenses instead of CPK',
        (tester) async {
      Vehicle? createdVehicle;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleSetupFlow(
              initialStage: VehicleSetupStage.taxMethod,
              initialVehicle: const AustralianVehicleCatalogEntry(
                make: 'Isuzu',
                model: 'NPR 45-155',
                payloadKg: 1000,
                vehicleType: VehicleType.truck,
                fuelType: 'Diesel',
              ),
              onVehicleCreated: (v) => createdVehicle = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your vehicle uses actual costs'), findsOneWidget);
      expect(find.text('Actual costs method'), findsOneWidget);
      expect(find.text('No car limit'), findsOneWidget);
      expect(
          find.textContaining('business-use portion of actual running costs'),
          findsOneWidget);

      expect(find.text('Cents per kilometre'), findsNothing);

      await tester.tap(find.text('Actual costs method'));
      await tester.pumpAndSettle();
      final nextBtn = find.text('Continue to Auto-Track');
      await tester.ensureVisible(nextBtn);
      await tester.pump();
      await tester.tap(nextBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Finish vehicle creation
      final finishBtn = find.text('Save car connection');
      await tester.ensureVisible(finishBtn);
      await tester.pump();
      await tester.tap(finishBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(createdVehicle, isNotNull);
      expect(createdVehicle!.taxMethod, equals(TaxMethod.actualExpenses));
    });

    testWidgets(
        'Ute uncertain capacity requires confirmation; 1 tonne persists actual costs',
        (tester) async {
      Vehicle? createdVehicle;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleSetupFlow(
              initialStage: VehicleSetupStage.taxMethod,
              includeBluetoothSetup: false,
              initialVehicle: const AustralianVehicleCatalogEntry(
                make: 'Toyota',
                model: 'HiLux',
                vehicleType: VehicleType.ute,
                fuelType: 'Diesel',
              ),
              onVehicleCreated: (v) => createdVehicle = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Logbook method'), findsNothing);
      final payloadField =
          find.byKey(const ValueKey('vehicle-designed-payload'));
      expect(payloadField, findsOneWidget);
      await tester.ensureVisible(payloadField);
      await tester.enterText(payloadField, '1000');
      await tester.pumpAndSettle();

      expect(find.text('Your vehicle uses actual costs'), findsOneWidget);
      expect(find.text('Actual costs method'), findsOneWidget);
      expect(find.text('No car limit'), findsOneWidget);
      expect(find.text('Logbook method'), findsNothing);
      expect(find.text('Cents per kilometre'), findsNothing);

      await tester.tap(find.text('Save vehicle'));
      await tester.pumpAndSettle();

      expect(createdVehicle, isNotNull);
      expect(createdVehicle!.taxMethod, equals(TaxMethod.actualExpenses));
      expect(createdVehicle!.autoCompareBoth, isFalse);
      expect(createdVehicle!.payloadKg, equals(1000.0));
    });

    testWidgets(
        'Renders dynamic ATO rate from active rule, Logbook benchmark, and fits bottom helper text on 390x844',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const futureRule = AtoTaxRule(
        financialYear: '2027-28',
        centsPerKmRate: 0.95,
        centsPerKmMaxKm: 5000.0,
        carDepreciationLimit: 72000.0,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleSetupFlow(
              initialStage: VehicleSetupStage.taxMethod,
              includeBluetoothSetup: false,
              taxRule: futureRule,
              initialVehicle: const AustralianVehicleCatalogEntry(
                payloadKg: 999,
                seatingCapacity: 8,
                make: 'Toyota',
                model: 'HiLux',
                vehicleType: VehicleType.ute,
                fuelType: 'Diesel',
              ),
              onVehicleCreated: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Capped at \$4,750/yr · 95c/km'), findsOneWidget);
      expect(find.text('No claim cap · Valid 5 years'), findsOneWidget);
      expect(
        find.textContaining('fuel, rego'),
        findsOneWidget,
      );
      expect(
        find.textContaining('without expense receipts'),
        findsOneWidget,
      );

      final helperFinder =
          find.text('You can change this anytime in Vehicle Settings.');
      final ctaFinder = find.text('Save vehicle');
      expect(helperFinder, findsOneWidget);
      expect(ctaFinder, findsOneWidget);

      final helperBottom = tester.getBottomLeft(helperFinder).dy;
      final ctaTop = tester.getTopLeft(ctaFinder).dy;
      expect(helperBottom, lessThan(ctaTop));
    });
  });
}
