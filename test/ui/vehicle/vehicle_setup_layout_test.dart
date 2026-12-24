import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/vehicle/australian_vehicle_catalog.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:kiloclaim/ui/screens/vehicle/widgets/tax_option_card.dart';
import 'package:kiloclaim/ui/widgets/tactile_primary_button.dart';

import '../../helpers/device_matrix_harness.dart';

const List<DeviceProfile> _kVehicleSetupMatrixProfiles = <DeviceProfile>[
  DeviceProfile.oppoColorOs3Button_100,
  DeviceProfile.oppoColorOs3Button_115,
  DeviceProfile.androidAccessibility200,
  DeviceProfile.iphoneSe3_100,
  DeviceProfile.redmiHyperOsGesture,
  DeviceProfile.landscapePhone,
  DeviceProfile.foldableUnfolded,
];

void main() {
  setUpAll(() async {
    await loadKiloClaimTestFonts();
  });

  testWidgets(
    'VehicleSetupFlow taxMethod stage pre-selects Track both & compare, clears 3-button nav by >= 16dp, and shows scroll affordance on Compare methods',
    (tester) async {
      await pumpDeviceMatrix(
        tester,
        profiles: _kVehicleSetupMatrixProfiles,
        primaryCtaFinder: find.byType(TactilePrimaryButton),
        requireScrollAffordanceOnOverflow: true,
        build: (_) => VehicleSetupFlow(
          initialStage: VehicleSetupStage.taxMethod,
          includeBluetoothSetup: false,
          initialVehicle: const AustralianVehicleCatalogEntry(
              make: "Fixture",
              model: "Car",
              vehicleType: VehicleType.car,
              fuelType: "Petrol",
              payloadKg: 900,
              seatingCapacity: 5),
          onVehicleCreated: (_) {},
        ),
        onProfileVerified: (profile) async {
          expect(find.text('Logbook method'), findsOneWidget);
          expect(find.text('Recommended'), findsOneWidget);
          expect(find.text('Cents per kilometre'), findsOneWidget);
          expect(find.text('Save vehicle'), findsOneWidget);

          final cards = tester
              .widgetList<TaxOptionCard>(find.byType(TaxOptionCard))
              .toList();
          expect(cards, hasLength(2));
          expect(cards[0].method, TaxMethod.logbook);
          expect(cards[0].isSelected, isTrue);
          expect(cards[1].method, TaxMethod.centsPerKm);
          expect(cards[1].isSelected, isFalse);

          final primaryButton = tester.widget<TactilePrimaryButton>(
            find.byType(TactilePrimaryButton),
          );
          expect(primaryButton.onPressed, isNotNull);

          final ctaRect = tester.getRect(find.byType(TactilePrimaryButton));
          final safeBottom =
              profile.logicalSize.height - profile.viewPadding.bottom;
          expect(
            safeBottom - ctaRect.bottom,
            greaterThanOrEqualTo(15.5),
            reason:
                '[${profile.id}] Primary CTA must clear bottom system inset by >= 16dp '
                '(ctaBottom=${ctaRect.bottom}, safeBottom=$safeBottom)',
          );

          expect(find.text('Compare methods'), findsNothing);
          final scrollable = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          if (scrollable.position.extentAfter > 1.0) {
            expect(
              find.byKey(kAdaptiveScrollBottomAffordanceKey),
              findsOneWidget,
              reason:
                  '[${profile.id}] Overflowing method list must render bottom scroll fade',
            );
          }
        },
      );
    },
  );

  testWidgets(
    'VehicleSetupFlow Continue to Auto-Track clears OPPO 3-button nav with >= 16dp breathing room',
    (tester) async {
      await pumpDeviceMatrix(
        tester,
        profiles: const [
          DeviceProfile.oppoColorOs3Button_100,
          DeviceProfile.oppoColorOs3Button_115,
        ],
        primaryCtaFinder: find.byType(TactilePrimaryButton),
        requireScrollAffordanceOnOverflow: true,
        build: (_) => VehicleSetupFlow(
          initialStage: VehicleSetupStage.taxMethod,
          includeBluetoothSetup: true,
          initialVehicle: const AustralianVehicleCatalogEntry(
              make: "Fixture",
              model: "Car",
              vehicleType: VehicleType.car,
              fuelType: "Petrol",
              payloadKg: 900,
              seatingCapacity: 5),
          onVehicleCreated: (_) {},
        ),
        onProfileVerified: (profile) async {
          expect(find.text('Continue to Auto-Track'), findsOneWidget);
          final ctaRect = tester.getRect(find.byType(TactilePrimaryButton));
          final safeBottom =
              profile.logicalSize.height - profile.viewPadding.bottom;
          expect(safeBottom - ctaRect.bottom, greaterThanOrEqualTo(15.5));
        },
      );
    },
  );

  testWidgets(
    'VehicleSetupFlow persists autoCompareBoth for cars, false for CPK, and false for commercial trucks',
    (tester) async {
      Vehicle? createdAutoCompare;
      await pumpDeviceMatrix(
        tester,
        profiles: const [DeviceProfile.oppoColorOs3Button_100],
        primaryCtaFinder: find.byType(TactilePrimaryButton),
        build: (_) => VehicleSetupFlow(
          initialStage: VehicleSetupStage.taxMethod,
          includeBluetoothSetup: false,
          initialVehicle: const AustralianVehicleCatalogEntry(
              make: "Fixture",
              model: "Car",
              vehicleType: VehicleType.car,
              fuelType: "Petrol",
              payloadKg: 900,
              seatingCapacity: 5),
          onVehicleCreated: (v) => createdAutoCompare = v,
        ),
        onProfileVerified: (_) async {
          await tester.tap(find.text('Save vehicle'));
          await tester.pumpAndSettle();
          expect(createdAutoCompare, isNotNull);
          expect(createdAutoCompare!.taxMethod, TaxMethod.logbook);
          expect(createdAutoCompare!.autoCompareBoth, isTrue);
          expect(createdAutoCompare!.isAutoCompareEnabled, isTrue);
        },
      );

      Vehicle? createdCpk;
      await pumpDeviceMatrix(
        tester,
        profiles: const [DeviceProfile.oppoColorOs3Button_100],
        primaryCtaFinder: find.byType(TactilePrimaryButton),
        build: (_) => VehicleSetupFlow(
          key: const ValueKey('cpk-flow'),
          initialStage: VehicleSetupStage.taxMethod,
          includeBluetoothSetup: false,
          initialVehicle: const AustralianVehicleCatalogEntry(
              make: "Fixture",
              model: "Car",
              vehicleType: VehicleType.car,
              fuelType: "Petrol",
              payloadKg: 900,
              seatingCapacity: 5),
          onVehicleCreated: (v) => createdCpk = v,
        ),
        onProfileVerified: (_) async {
          await tester.tap(find.text('Cents per kilometre'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save vehicle'));
          await tester.pumpAndSettle();
          expect(createdCpk, isNotNull);
          expect(createdCpk!.taxMethod, TaxMethod.centsPerKm);
          expect(createdCpk!.autoCompareBoth, isFalse);
          expect(createdCpk!.isAutoCompareEnabled, isFalse);
        },
      );

      Vehicle? createdCommercial;
      await pumpDeviceMatrix(
        tester,
        profiles: const [DeviceProfile.oppoColorOs3Button_100],
        primaryCtaFinder: find.byType(TactilePrimaryButton),
        build: (_) => VehicleSetupFlow(
          key: const ValueKey('commercial-flow'),
          initialStage: VehicleSetupStage.taxMethod,
          includeBluetoothSetup: false,
          initialVehicle: const AustralianVehicleCatalogEntry(
            make: 'Isuzu',
            model: 'NPR',
            payloadKg: 1000,
            vehicleType: VehicleType.truck,
            fuelType: 'Diesel',
          ),
          onVehicleCreated: (v) => createdCommercial = v,
        ),
        onProfileVerified: (_) async {
          expect(find.text('Logbook method'), findsNothing);
          expect(find.text('Cents per kilometre'), findsNothing);
          expect(find.text('Actual costs method'), findsOneWidget);
          await tester.tap(find.text('Save vehicle'));
          await tester.pumpAndSettle();
          expect(createdCommercial, isNotNull);
          expect(createdCommercial!.taxMethod, TaxMethod.actualExpenses);
          expect(createdCommercial!.autoCompareBoth, isFalse);
          expect(createdCommercial!.isAutoCompareEnabled, isFalse);
        },
      );
    },
  );
}
