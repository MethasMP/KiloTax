import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/evidence_home_screen.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:kiloclaim/ui/screens/trips/trip_detail_screen.dart';
import 'package:kiloclaim/ui/screens/trips/trip_live_tracking_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/device_matrix_harness.dart';

Future<AppState> _createPopulatedState({
  required TaxMethod taxMethod,
}) async {
  final state = AppState();
  final now = DateTime.now();
  await state.addVehicle(
    Vehicle(
      id: 'hilux-1',
      make: 'Toyota',
      model: 'HiLux SR5',
      regoPlate: 'TRD-888',
      initialOdometer: 45000,
      taxMethod: taxMethod,
      logbookStartDate: now.subtract(const Duration(days: 22)),
      tradeToolsRegisteredAt: now.subtract(const Duration(days: 30)),
    ),
  );
  state.recordTrip(
    Trip(
      id: 'trip-bunnings',
      vehicleId: 'hilux-1',
      date: now.subtract(const Duration(hours: 3)),
      startOdometer: 45000,
      endOdometer: 45025,
      distanceKm: 25.4,
      originAddress: 'Home Workshop, Alexandria NSW',
      destinationAddress: 'Bunnings Warehouse Alexandria',
      purpose: 'Materials pickup for Bondi kitchen renovation',
      classification: TripClassification.business,
      startLat: -33.879163,
      startLng: 151.197150,
      endLat: -33.901350,
      endLng: 151.178339,
    ),
  );
  state.recordTrip(
    Trip(
      id: 'trip-review',
      vehicleId: 'hilux-1',
      date: now.subtract(const Duration(hours: 8)),
      startOdometer: 44980,
      endOdometer: 45000,
      distanceKm: 20.0,
      originAddress: 'Depot',
      destinationAddress: 'Marrickville Electrical',
      purpose: '',
      classification: TripClassification.unclassified,
    ),
  );
  state.recordTrip(
    Trip(
      id: 'trip-personal',
      vehicleId: 'hilux-1',
      date: now.subtract(const Duration(days: 1)),
      startOdometer: 44965,
      endOdometer: 44980,
      distanceKm: 15.0,
      originAddress: 'Home',
      destinationAddress: 'Coogee Beach',
      purpose: 'Personal',
      classification: TripClassification.personal,
    ),
  );
  state.recordExpense(
    VehicleExpense(
      id: 'exp-fuel',
      vehicleId: 'hilux-1',
      date: now.subtract(const Duration(hours: 2)),
      category: ExpenseCategory.fuel,
      amount: 165.0,
      supplier: 'BP Alexandria',
      receiptAudit: ReceiptAuditTrail(
        reviewStatus: ReceiptReviewStatus.confirmed,
        capturedAt: now,
        reviewedAt: now,
      ),
    ),
  );
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Home & Trips 11-profile device matrix', () {
    testWidgets(
      'EvidenceHomeScreen (CPK vehicle) renders cleanly across all 11 profiles',
      (tester) async {
        final state = await _createPopulatedState(
          taxMethod: TaxMethod.centsPerKm,
        );
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          requireScrollAffordanceOnOverflow: false,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const EvidenceHomeScreen(),
          ),
        );
      },
    );

    testWidgets(
      'EvidenceHomeScreen (Logbook vehicle) renders cleanly across all 11 profiles',
      (tester) async {
        final state = await _createPopulatedState(
          taxMethod: TaxMethod.logbook,
        );
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          requireScrollAffordanceOnOverflow: false,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const EvidenceHomeScreen(),
          ),
        );
      },
    );

    testWidgets(
      'TripsLedgerTab renders cleanly across all 11 profiles',
      (tester) async {
        final state = await _createPopulatedState(
          taxMethod: TaxMethod.logbook,
        );
        addTearDown(state.dispose);

        await pumpDeviceMatrix(
          tester,
          requireScrollAffordanceOnOverflow: false,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: TripsLedgerTab(appState: state),
          ),
        );
      },
    );

    testWidgets(
      'TripDetailScreen renders cleanly across all 11 profiles',
      (tester) async {
        final state = await _createPopulatedState(
          taxMethod: TaxMethod.logbook,
        );
        addTearDown(state.dispose);
        final sampleTrip = state.trips.firstWhere(
          (t) => t.id == 'trip-bunnings',
        );

        await pumpDeviceMatrix(
          tester,
          requireScrollAffordanceOnOverflow: false,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: TripDetailScreen(trip: sampleTrip, appState: state),
          ),
        );
      },
    );

    testWidgets(
      'TripLiveTrackingScreen renders cleanly across all 11 profiles',
      (tester) async {
        const geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
        const geolocatorUpdatesChannel =
            MethodChannel('flutter.baseflow.com/geolocator_updates');

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(geolocatorChannel, (call) async {
          switch (call.method) {
            case 'isLocationServiceEnabled':
              return true;
            case 'checkPermission':
            case 'requestPermission':
              return 3; // LocationPermission.always
            case 'getCurrentPosition':
              return <String, dynamic>{
                'latitude': -33.8688,
                'longitude': 151.2093,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
                'altitude': 10.0,
                'accuracy': 5.0,
                'heading': 0.0,
                'speed': 12.5,
                'speed_accuracy': 1.0,
                'is_mocked': false,
              };
            default:
              return null;
          }
        });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(geolocatorUpdatesChannel, (call) async {
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(geolocatorChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(geolocatorUpdatesChannel, null);
        });

        final state = await _createPopulatedState(
          taxMethod: TaxMethod.logbook,
        );
        addTearDown(() {
          state.endLiveDrive();
          state.dispose();
        });

        await pumpDeviceMatrix(
          tester,
          requireScrollAffordanceOnOverflow: false,
          build: (_) => ChangeNotifierProvider<AppState>.value(
            value: state,
            child: TripLiveTrackingScreen(appState: state),
          ),
        );
        state.endLiveDrive();
      },
    );
  });
}
