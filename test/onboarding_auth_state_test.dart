import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_flow_screen.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_slides_screen.dart';
import 'package:kiloclaim/ui/screens/onboarding/widgets/permission_preprompt_screen.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/first_trip_card.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_telemetry_capsule.dart';
import 'package:kiloclaim/ui/screens/tracking/tracking_setup_screen.dart';
import 'package:provider/provider.dart';

void main() {
  late AppState state;
  setUp(() => state = AppState());
  Widget wrap(Widget child) => ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(home: Scaffold(body: child)),
      );

  testWidgets(
      'Welcome enters local-first vehicle setup without login or permission gate',
      (tester) async {
    await tester.pumpWidget(wrap(const OnboardingFlowScreen()));
    expect(find.byType(OnboardingSlidesScreen), findsOneWidget);
    expect(find.text('No account needed to get started.'), findsNothing);
    expect(find.textContaining('Step 1 of'), findsNothing);
    await tester.ensureVisible(find.text('Get started'));
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(state.isGuestMode, isTrue);
    expect(find.text('Continue without an account'), findsNothing);
    expect(find.byType(PermissionPrepromptScreen), findsNothing);
    expect(find.byType(VehicleSetupFlow), findsOneWidget);
    expect(
        tester
            .widget<VehicleSetupFlow>(find.byType(VehicleSetupFlow))
            .includeBluetoothSetup,
        isFalse);
  });

  testWidgets(
      'Initial vehicle setup finishes without Bluetooth or account gate',
      (tester) async {
    Vehicle? result;
    await tester.pumpWidget(wrap(VehicleSetupFlow(
      initialStage: VehicleSetupStage.taxMethod,
      includeBluetoothSetup: false,
      allowDeferredTaxMethod: true,
      onVehicleCreated: (vehicle) => result = vehicle,
    )));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.text('Save vehicle without choosing tax method'));
    await tester.tap(find.text('Save vehicle without choosing tax method'));
    await tester.pump();
    expect(result, isNotNull);
    expect(result!.bluetoothDeviceName, isNull);
    expect(result!.payloadKg, isNull);
    expect(result!.autoCompareBoth, isFalse);
    expect(find.text('Car Bluetooth'), findsNothing);
  });

  testWidgets(
      'Local-first user saves first vehicle without account or permission gate',
      (tester) async {
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
          home: Consumer<AppState>(
        builder: (_, appState, __) => appState.hasVehicle
            ? const Scaffold(body: Text('Home destination'))
            : const OnboardingFlowScreen(initialStep: 1),
      )),
    ));
    expect(find.byType(VehicleSetupFlow), findsOneWidget);
    expect(find.byType(PermissionPrepromptScreen), findsNothing);
    final setup =
        tester.widget<VehicleSetupFlow>(find.byType(VehicleSetupFlow));
    await setup
        .onVehicleCreated(Vehicle(id: 'first', make: 'Toyota', model: 'Yaris'));
    await tester.pumpAndSettle();
    expect(state.hasVehicle, isTrue);
    expect(state.isGuestMode, isTrue);
    expect(state.isAuthenticated, isFalse);
    expect(find.text('Home destination'), findsOneWidget);
    expect(find.byType(PermissionPrepromptScreen), findsNothing);
  });

  testWidgets(
      'Home telemetry opens PermissionPreprompt just-in-time and denied foreground avoids background request',
      (tester) async {
    const location = MethodChannel('flutter.baseflow.com/geolocator');
    var requests = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(location, (call) async {
      if (call.method == 'isLocationServiceEnabled') return true;
      if (call.method == 'checkPermission') return 0;
      if (call.method == 'requestPermission') {
        requests++;
        return 0;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(location, null));
    await state.addVehicle(Vehicle(id: 'car', make: 'Toyota', model: 'HiLux'));
    await tester.pumpWidget(wrap(HomeTelemetryCapsule(appState: state)));
    await tester.tap(find.text('Turn on auto-tracking'));
    await tester.pumpAndSettle();
    expect(find.byType(PermissionPrepromptScreen), findsOneWidget);
    await tester.tap(find.text('Enable automatic tracking'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.byType(TrackingSetupScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'First trip entry exposes GPS and manual paths before requesting access',
      (tester) async {
    await tester.pumpWidget(wrap(FirstTripCard(appState: state)));
    await tester.tap(find.text('Record your first trip'));
    await tester.pumpAndSettle();
    expect(find.text('Record with GPS'), findsOneWidget);
    expect(find.text('Add a past trip'), findsOneWidget);
  });

  testWidgets(
      'Paired Bluetooth alone never claims automatic recording is armed',
      (tester) async {
    await state.addVehicle(Vehicle(
        id: 'car',
        make: 'Toyota',
        model: 'HiLux',
        bluetoothDeviceName: 'Car audio'));
    await tester.pumpWidget(wrap(HomeTelemetryCapsule(appState: state)));
    expect(find.text('Location setup incomplete'), findsOneWidget);
    expect(find.text('Auto-Track Armed'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Automatic setup keeps manual fallback and gates background access',
      (tester) async {
    await tester.pumpWidget(wrap(const TrackingSetupScreen()));
    await tester.pumpAndSettle();
    expect(find.text('1. Location access'), findsOneWidget);
    expect(find.text('2. Background access'), findsOneWidget);
    // Background access action is gated until foreground location is granted.
    expect(find.text('Allow'), findsOneWidget);
    expect(find.text('Settings'), findsNothing);
    expect(find.text('Pair Bluetooth'), findsOneWidget);
    expect(find.text('No Bluetooth'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
