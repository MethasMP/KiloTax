import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kiloclaim/core/theme/app_motion.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/main.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/home/main_scaffold_screen.dart';
import 'package:kiloclaim/ui/screens/launch/launch_splash_screen.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_flow_screen.dart';
import 'package:kiloclaim/ui/widgets/folio_assembly_mark.dart';

void main() {
  testWidgets(
      'LaunchSplashScreen shows a progress indicator if bootstrap outlasts the motion',
      (tester) async {
    final bootstrap = Completer<void>();
    var completed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: LaunchSplashScreen(
          bootstrap: () => bootstrap.future,
          onComplete: () => completed = true,
        ),
      ),
    );

    expect(find.byType(FolioAssemblyMark), findsOneWidget);
    expect(find.text('KiloClaim'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(completed, isFalse);

    await tester.pump(AppMotion.welcome + const Duration(milliseconds: 50));
    expect(completed, isFalse);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    bootstrap.complete();
    await tester.pump();
    await tester.pump();
    expect(completed, isTrue);
  });

  testWidgets('Fast bootstrap can finish before the launch motion ends',
      (tester) async {
    final bootstrap = Completer<void>();
    var completed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: LaunchSplashScreen(
          bootstrap: () => bootstrap.future,
          onComplete: () => completed = true,
        ),
      ),
    );

    bootstrap.complete();
    await tester.pump();
    expect(completed, isTrue);
  });

  testWidgets('LaunchSplashScreen respects reduced motion', (tester) async {
    var completed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: LaunchSplashScreen(
            bootstrap: () async {},
            onComplete: () => completed = true,
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    expect(completed, isTrue);
  });

  testWidgets(
      'KiloClaimApp with showLaunchSplash transitions to root screen after bootstrap',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.init();
    final state = AppState(storageService: storage);
    addTearDown(state.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: KiloClaimApp(
          showLaunchSplash: true,
          bootstrap: () async {},
        ),
      ),
    );

    expect(find.byType(LaunchSplashScreen), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.byType(LaunchSplashScreen), findsNothing);
    expect(find.byType(OnboardingFlowScreen), findsOneWidget);
  });

  testWidgets(
      'KiloClaimApp defaults to rendering root screen directly without LaunchSplashScreen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.init();
    final state = AppState(storageService: storage);
    addTearDown(state.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: const KiloClaimApp(),
      ),
    );

    expect(find.byType(LaunchSplashScreen), findsNothing);
    expect(find.byType(OnboardingFlowScreen), findsOneWidget);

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
    final returningState = AppState(storageService: storage);
    addTearDown(returningState.dispose);
    await returningState.init();

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: returningState,
        child: const KiloClaimApp(),
      ),
    );

    expect(find.byType(LaunchSplashScreen), findsNothing);
    expect(find.byType(MainScaffoldScreen), findsOneWidget);
  });
}
