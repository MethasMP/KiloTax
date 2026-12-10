import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/tracking/hardware_bluetooth_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/tracking/tracking_setup_screen.dart';

void main() {
  group('P0 Bluetooth Filtering & Vehicle Recommendation', () {
    final service = HardwareBluetoothService();

    test('rejects headphones and wearables even when active audio route', () {
      const rejectedDevices = [
        HardwareBluetoothDevice(
          id: 'audio_1',
          name: 'AirPods Pro',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_2',
          name: "Carl's AirPods Max",
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_3',
          name: 'Beats Studio Pro',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_4',
          name: 'Bose QuietComfort 45',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_5',
          name: 'Sony WH-1000XM5',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_6',
          name: 'Sony WF-1000XM5',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_7',
          name: 'Galaxy Buds2 Pro',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_8',
          name: 'Jabra Elite 7 Active',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_9',
          name: 'Sennheiser Momentum 4',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_10',
          name: 'Work Earbuds',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_11',
          name: 'Wireless Headphones',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'audio_12',
          name: 'Apple Watch Ultra',
          isAudioRoute: true,
        ),
        HardwareBluetoothDevice(
          id: 'ble_13',
          name: 'Garmin Fenix 7',
          isAudioRoute: false,
        ),
      ];

      for (final dev in rejectedDevices) {
        final classified = service.classifyDevice(
          name: dev.name,
          isAudioRoute: dev.isAudioRoute,
        );
        expect(
          classified,
          isNot(BluetoothDeviceCategory.carAudio),
          reason: '${dev.name} must never classify as carAudio',
        );
        expect(
          service.isRecommendedForVehicle(dev, 'Toyota'),
          isFalse,
          reason: '${dev.name} must be rejected by isRecommendedForVehicle',
        );
      }
    });

    test('recommends Aussie ute and aftermarket car stereos', () {
      const recommendedDevices = [
        HardwareBluetoothDevice(
          id: 'ble_ford',
          name: 'Ford SYNC',
          isAudioRoute: false,
        ),
        HardwareBluetoothDevice(
          id: 'ble_toyota',
          name: 'Toyota HiLux',
          isAudioRoute: false,
        ),
        HardwareBluetoothDevice(
          id: 'ble_kenwood',
          name: 'KENWOOD DMX8021S',
          isAudioRoute: false,
        ),
        HardwareBluetoothDevice(
          id: 'ble_pioneer',
          name: 'Pioneer AVH-Z5250BT',
          isAudioRoute: false,
        ),
        HardwareBluetoothDevice(
          id: 'ble_sony_car',
          name: 'Sony XAV-AX5000',
          isAudioRoute: false,
        ),
        HardwareBluetoothDevice(
          id: 'audio_isuzu',
          name: 'Isuzu D-Max Audio',
          isAudioRoute: true,
          category: BluetoothDeviceCategory.carAudio,
        ),
      ];

      for (final dev in recommendedDevices) {
        expect(
          service.classifyDevice(
            name: dev.name,
            isAudioRoute: dev.isAudioRoute,
          ),
          BluetoothDeviceCategory.carAudio,
          reason: '${dev.name} should classify as carAudio',
        );
        expect(
          service.isRecommendedForVehicle(dev, null),
          isTrue,
          reason: '${dev.name} should be recommended for a vehicle',
        );
      }
    });
  });

  group('P0 TrackingSetupScreen Older Ute / No Bluetooth Path', () {
    const locationChannel = MethodChannel('flutter.baseflow.com/geolocator');
    late AppState appState;
    int permission = 3; // grantedBackground (always)

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      permission = 3;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(locationChannel, (call) async {
        if (call.method == 'isLocationServiceEnabled') return true;
        if (call.method == 'checkPermission') return permission;
        return null;
      });
      appState = AppState();
    });

    tearDown(() {
      appState.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(locationChannel, null);
    });

    testWidgets(
        'Shows positive GPS & Motion status without Bluetooth when background location is granted',
        (tester) async {
      await appState.addVehicle(
        Vehicle(
          id: 'v_hilux_old',
          make: 'Toyota',
          model: 'HiLux 2009',
          regoPlate: 'OLD-UTE',
        ),
      );
      await appState.refreshLocationPermission();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: appState,
          child: const MaterialApp(
            home: TrackingSetupScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('3. Car Bluetooth (optional)'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('3. Car Bluetooth (optional)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tracking-no-bluetooth-btn')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const ValueKey('tracking-no-bluetooth-btn')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.textContaining('Auto-tracking active via GPS & Motion'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('Auto-tracking active via GPS & Motion'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Automatic setup is incomplete'),
        findsNothing,
      );
    });

    testWidgets(
        'No-Bluetooth 1-tap button clears stale pairing and pops back cleanly',
        (tester) async {
      await appState.addVehicle(
        Vehicle(
          id: 'v_ranger',
          make: 'Ford',
          model: 'Ranger',
          bluetoothDeviceName: 'Old Head Unit',
        ),
      );
      await appState.refreshLocationPermission();

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: appState,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const TrackingSetupScreen(),
                        ),
                      );
                    },
                    child: const Text('Open setup'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open setup'));
      await tester.pumpAndSettle();
      expect(find.byType(TrackingSetupScreen), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tracking-no-bluetooth-btn')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('tracking-no-bluetooth-btn')));
      await tester.pumpAndSettle();

      expect(find.byType(TrackingSetupScreen), findsNothing);
      expect(appState.primaryVehicle?.bluetoothDeviceName, isNull);
    });
  });
}
