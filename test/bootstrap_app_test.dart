import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/main.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'bootstrapApp returns immediately for returning users even when Supabase init hangs',
      () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.init();
    await storage.saveVehicles([
      Vehicle(
        id: 'v1',
        make: 'Toyota',
        model: 'Hilux',
        regoPlate: 'ABC123',
        initialOdometer: 10000,
        isPrimary: true,
      ),
    ]);
    await storage.savePrimaryVehicleId('v1');

    final state = AppState(storageService: storage);
    addTearDown(state.dispose);
    final stalledSupabase = Completer<void>();

    await bootstrapApp(
      state,
      initSupabase: () => stalledSupabase.future,
      authGraceTimeout: const Duration(seconds: 10),
    ).timeout(const Duration(seconds: 3));

    expect(state.hasVehicle, isTrue);
    expect(state.isInitialized, isTrue);

    stalledSupabase.complete();
    await Future<void>.delayed(Duration.zero);
  });

  test(
      'bootstrapApp caps Supabase wait to authGraceTimeout when no vehicle is saved',
      () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.init();
    final state = AppState(storageService: storage);
    addTearDown(state.dispose);
    final stalledSupabase = Completer<void>();

    await bootstrapApp(
      state,
      initSupabase: () => stalledSupabase.future,
      authGraceTimeout: const Duration(milliseconds: 50),
    ).timeout(const Duration(seconds: 3));

    expect(state.hasVehicle, isFalse);
    expect(state.isInitialized, isTrue);

    stalledSupabase.complete();
    await Future<void>.delayed(Duration.zero);
  });
}
