import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_telemetry_capsule.dart';
import 'package:kiloclaim/ui/screens/trips/trip_live_tracking_screen.dart';
import 'package:flutter/services.dart';
import 'package:kiloclaim/ui/screens/tracking/tracking_setup_screen.dart';

void main() {
  group('HomeTelemetryCapsule Tests', () {
    late AppState appState;
    var appStateDisposed = false;

    TestWidgetsFlutterBinding.ensureInitialized();
    const location = MethodChannel('flutter.baseflow.com/geolocator');
    var permission = 2;
    setUp(() {
      permission = 2;
      appStateDisposed = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(location, (call) async {
        if (call.method == 'isLocationServiceEnabled') return true;
        if (call.method == 'checkPermission') return permission;
        return null;
      });
      appState = AppState();
      appState.addVehicle(
        Vehicle(
          id: 'v_tesla',
          make: 'Tesla',
          model: 'Model Y Long Range',
          regoPlate: 'TESLA-1',
          initialOdometer: 1000.0,
          bluetoothDeviceName: 'Tesla Model Y BT',
        ),
      );
    });

    tearDown(() {
      if (!appStateDisposed) {
        appState.dispose();
        appStateDisposed = true;
      }
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(location, null);
    });

    Widget createTestWidget() {
      return ChangeNotifierProvider<AppState>.value(
        value: appState,
        child: MaterialApp(
          home: Scaffold(
            body: HomeTelemetryCapsule(appState: appState),
          ),
        ),
      );
    }

    testWidgets(
        'Paired car with foreground access still requires background setup',
        (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('home-auto-detect-card')), findsOneWidget);
      expect(find.text('Location setup incomplete'), findsOneWidget);
      expect(find.text('Background location access is needed'), findsOneWidget);
      expect(find.byKey(const ValueKey('turn-on-auto-tracking-cta')), findsOneWidget);
      expect(find.text('Fix location access'), findsOneWidget);
      expect(find.text('Auto-Track Armed'), findsNothing);
    });

    testWidgets('Unpaired car offers an actionable auto-tracking setup CTA',
        (tester) async {
      appState.updatePrimaryVehicleBluetoothDevice(null);
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('home-auto-detect-card')), findsOneWidget);
      expect(find.text('Auto-tracking is off'), findsOneWidget);
      expect(
        find.text(
          'Allow location all the time & physical activity so drives log automatically',
        ),
        findsOneWidget,
      );
      final cta = find.byKey(const ValueKey('turn-on-auto-tracking-cta'));
      expect(cta, findsOneWidget);
      expect(find.text('Turn on auto-tracking'), findsOneWidget);
      expect(tester.getSize(cta).height, greaterThanOrEqualTo(44));
    });

    testWidgets(
        'Active drive shows GPS distance and defers deduction until review',
        (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      // Captured distance is provisional until the trip is reviewed.
      appState.startLiveDrive();
      appState.updateLiveDriveDistance(5.0);
      await tester.pump();

      expect(find.text('RECORDING YOUR DRIVE'), findsOneWidget);
      expect(find.text('5.0 km'), findsOneWidget);
      expect(find.text('+\$4.55'), findsNothing);
      expect(find.textContaining('Your deduction is calculated after review.'),
          findsOneWidget);
      expect(find.text('Finish & review'), findsOneWidget);
    });

    testWidgets(
        'Open tracking navigates from the active drive to TripLiveTrackingScreen',
        (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      // Trigger driving and tap capsule to navigate to HUD
      appState.startLiveDrive();
      await tester.pump();

      await tester.tap(find.text('Open tracking'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TripLiveTrackingScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      appState.dispose();
      appStateDisposed = true;
    });

    testWidgets(
        'Setup opens permission-aware tracking setup before car pairing',
        (tester) async {
      appState.updatePrimaryVehicleBluetoothDevice(null);
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byKey(const ValueKey('turn-on-auto-tracking-cta')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(TrackingSetupScreen), findsOneWidget);
      expect(find.text('1. Location access'), findsOneWidget);
      expect(find.text('LINK BY BLUETOOTH NAME'), findsNothing);
    });

    testWidgets('Tapping auto-detect card opens TrackingSetupScreen',
        (tester) async {
      permission = 3;
      await appState.refreshLocationPermission();
      appState.updatePrimaryVehicleBluetoothDevice(null);
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Auto-tracking active'), findsOneWidget);
      expect(
        find.text(
            'Listening for drives · Pair car Bluetooth for higher accuracy'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('turn-on-auto-tracking-cta')),
          findsNothing);

      await tester.tap(find.byKey(const ValueKey('home-auto-detect-card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(TrackingSetupScreen), findsOneWidget);
    });

    testWidgets('With background access an unlinked car shows waiting state',
        (tester) async {
      permission = 3;
      await appState.refreshLocationPermission();
      appState.toggleBluetoothLink(false);
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('home-auto-detect-card')), findsOneWidget);
      expect(find.text('Auto-tracking active'), findsOneWidget);
      expect(
        find.text('Waiting for Tesla Model Y BT · Drives log automatically'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('turn-on-auto-tracking-cta')),
          findsNothing);
    });

    testWidgets('With background access and linked car shows connected state',
        (tester) async {
      permission = 3;
      await appState.refreshLocationPermission();
      appState.toggleBluetoothLink(true);
      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('home-auto-detect-card')), findsOneWidget);
      expect(find.text('Auto-tracking active'), findsOneWidget);
      expect(
        find.text('Connected to Tesla Model Y BT · Drives log automatically'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('turn-on-auto-tracking-cta')),
          findsNothing);
    });

    testWidgets('Renders cleanly at 320px width and 2x textScale without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      appState.updatePrimaryVehicleBluetoothDevice(null);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: appState,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: HomeTelemetryCapsule(appState: appState),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });
  });
}
