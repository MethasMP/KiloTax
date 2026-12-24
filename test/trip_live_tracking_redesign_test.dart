import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/trips/trip_live_tracking_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
  const geolocatorUpdatesChannel =
      MethodChannel('flutter.baseflow.com/geolocator_updates');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorChannel, (call) async {
      switch (call.method) {
        case 'isLocationServiceEnabled':
          return true;
        case 'checkPermission':
        case 'requestPermission':
          return 3;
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
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorUpdatesChannel, null);
  });

  Future<AppState> createAppState(TaxMethod method) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.init();
    final state = AppState(storageService: storage);
    await state.addVehicle(Vehicle(
      payloadKg: 900, seatingCapacity: 5, id: 'v-1',
      make: 'Toyota',
      model: 'HiLux',
      regoPlate: 'NSW123',
      taxMethod: method,
      initialOdometer: 10000,
    ));
    return state;
  }

  testWidgets('displays AU-first microcopy without engineering jargon',
      (tester) async {
    final appState = await createAppState(TaxMethod.centsPerKm);
    addTearDown(() {
      appState.endLiveDrive();
      appState.dispose();
    });

    appState.startLiveDrive(originAddress: 'Parramatta');
    appState.updateLiveDriveDistance(10.0);

    await tester.pumpWidget(MaterialApp(
      home: TripLiveTrackingScreen(appState: appState),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    final rateCents = (appState.activeTaxRule.centsPerKmRate * 100).round();
    expect(find.byTooltip('Minimise drive'), findsOneWidget);
    expect(find.text('KILOMETRES'), findsOneWidget);
    expect(find.text('Duration'), findsOneWidget);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Finish trip'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.textContaining('ATO ${rateCents}c/km'), findsOneWidget);

    expect(find.text('Drive in progress'), findsNothing);
    expect(find.text('Live Hardware GPS Tracking'), findsNothing);
    expect(find.text('Hardware Speed'), findsNothing);
    expect(find.text('KILOMETRES · GPS ESTIMATE'), findsNothing);

    appState.endLiveDrive();
  });

  testWidgets('pause toggles clear paused state and resume button',
      (tester) async {
    final appState = await createAppState(TaxMethod.logbook);
    addTearDown(() {
      appState.endLiveDrive();
      appState.dispose();
    });

    appState.startLiveDrive(originAddress: 'Brunswick');

    await tester.pumpWidget(MaterialApp(
      home: TripLiveTrackingScreen(appState: appState),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('ATO Logbook · 12-week log'), findsOneWidget);

    await tester.tap(find.text('Pause'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Trip paused'), findsOneWidget);
    expect(find.text('KILOMETRES · PAUSED'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);

    appState.endLiveDrive();
  });

  testWidgets('exit sheet shows clear action hierarchy and keeps in background',
      (tester) async {
    final appState = await createAppState(TaxMethod.centsPerKm);
    addTearDown(() {
      appState.endLiveDrive();
      appState.dispose();
    });

    appState.startLiveDrive(originAddress: 'Brisbane CBD');
    appState.updateLiveDriveDistance(5.2);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => TripLiveTrackingScreen(appState: appState),
                ));
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.byTooltip('Minimise drive'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Finish & log trip'), findsNothing);
    expect(find.text('Keep tracking in background'), findsOneWidget);
    expect(find.text('GPS stays on while you use other apps'), findsOneWidget);
    expect(find.text('Discard drive'), findsOneWidget);

    await tester.tap(find.text('Keep tracking in background'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(appState.isDriving, isTrue);
    expect(find.text('Open'), findsOneWidget);

    appState.endLiveDrive();
  });

  testWidgets('exit sheet discard ends active drive', (tester) async {
    final appState = await createAppState(TaxMethod.centsPerKm);
    addTearDown(() {
      appState.endLiveDrive();
      appState.dispose();
    });

    appState.startLiveDrive(originAddress: 'Adelaide');
    appState.updateLiveDriveDistance(3.4);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => TripLiveTrackingScreen(appState: appState),
                ));
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.byTooltip('Minimise drive'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.text('Discard drive'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(appState.isDriving, isFalse);
    expect(find.text('Open'), findsOneWidget);
  });
}
