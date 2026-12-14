import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/models/logbook_habit_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/task_home_body.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_recent_activity.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_record_hero.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/logbook_habit_vault_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/main_menu_fixtures.dart' show AuditState;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('LogbookHabitState', () {
    test('computes truthful week statuses and Never Miss Twice recovery step',
        () {
      final now = DateTime(2026, 7, 25); // Day 25 -> Week 4
      final vehicle = Vehicle(
        id: 'hilux',
        make: 'Toyota',
        model: 'HiLux',
        initialOdometer: 50000,
        taxMethod: TaxMethod.logbook,
        logbookStartDate: DateTime(2026, 7, 1),
      );
      final trips = [
        Trip(
          id: 't1',
          vehicleId: 'hilux',
          date: DateTime(2026, 7, 2), // Week 1 verified
          distanceKm: 20,
          purpose: 'Bunnings Alexandria materials pickup',
          classification: TripClassification.business,
        ),
        Trip(
          id: 't2',
          vehicleId: 'hilux',
          date: DateTime(2026, 7, 10), // Week 2 unclassified -> needsReview
          distanceKm: 15,
          purpose: '',
          classification: TripClassification.unclassified,
        ),
      ];

      final habit = LogbookHabitState.compute(
        vehicle: vehicle,
        trips: trips,
        now: now,
        isAutoTrackingHealthy: true,
      );

      expect(habit.currentWeek, 4);
      expect(habit.weeks[0].status, HabitWeekStatus.verified);
      expect(habit.weeks[1].status, HabitWeekStatus.needsReview);
      expect(habit.weeks[2].status, HabitWeekStatus.verified);
      expect(habit.weeks[3].status, HabitWeekStatus.active);
      expect(habit.weeks[4].status, HabitWeekStatus.future);
      expect(habit.nextStep.kind, HabitActionKind.recoverMissed);
      expect(habit.nextStep.durationBadge, '10 sec');
    });

    test('shows allClear when auto-tracking is healthy and no pending work',
        () {
      final now = DateTime(2026, 7, 15);
      final vehicle = Vehicle(
        id: 'hilux',
        make: 'Toyota',
        model: 'HiLux',
        initialOdometer: 50000,
        taxMethod: TaxMethod.logbook,
        logbookStartDate: DateTime(2026, 7, 1),
      );

      final habit = LogbookHabitState.compute(
        vehicle: vehicle,
        trips: const [],
        now: now,
        isAutoTrackingHealthy: true,
      );

      expect(habit.nextStep.kind, HabitActionKind.allClear);
      expect(habit.nextStep.tone, HabitNextStepTone.positive);
    });
  });

  group('Home Redesign Integration', () {
    testWidgets(
        'renders Reward Hero above Habit Vault and supports 1-tap inline quick-sort at 320px 2x',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);

      final state = AuditState();
      addTearDown(state.dispose);
      final now = DateTime.now();
      await state.addVehicle(Vehicle(
        id: 'ute-1',
        make: 'Ford',
        model: 'Ranger',
        initialOdometer: 20000,
        taxMethod: TaxMethod.logbook,
        logbookStartDate: now.subtract(const Duration(days: 10)),
      ));
      state.recordTrip(Trip(
        id: 'unclassified-trip',
        vehicleId: 'ute-1',
        date: now.subtract(const Duration(hours: 2)),
        distanceKm: 18.5,
        destinationAddress: 'Bunnings Port Melbourne',
        purpose: '',
        classification: TripClassification.unclassified,
      ));

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            theme: AppTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 844),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: TaskHomeBody(appState: state),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Reward-first: Hero appears above Habit Vault.
      await tester.scrollUntilVisible(find.byType(LogbookHabitVaultCard), 150);
      final heroTop = tester.getTopLeft(find.byType(HomeRecordHero)).dy;
      final vaultTop = tester.getTopLeft(find.byType(LogbookHabitVaultCard)).dy;
      expect(heroTop, lessThan(vaultTop));

      // 12-Week Vault & Inline Quick-Sort present without overflow.
      expect(find.text('12-week logbook'), findsOneWidget);
      final workButton = find.widgetWithText(FilledButton, 'Work');
      await tester.scrollUntilVisible(workButton, 150);
      expect(find.byType(HomeRecentActivity), findsOneWidget);
      expect(workButton, findsOneWidget);

      await tester.ensureVisible(workButton);
      await tester.pumpAndSettle();
      expect(workButton.hitTestable(), findsOneWidget);
      await tester.tap(workButton);
      await tester.pumpAndSettle();

      final updated =
          state.trips.firstWhere((t) => t.id == 'unclassified-trip');
      expect(updated.classification, TripClassification.business);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'renders AutoTrackingStatusPill and bold Start Logbook Hero CTA when not started',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);

      final state = AuditState();
      addTearDown(state.dispose);
      await state.addVehicle(Vehicle(
        id: 'ute-2',
        make: 'Toyota',
        model: 'HiLux',
        initialOdometer: 45000,
        taxMethod: TaxMethod.logbook,
        logbookStartDate: null,
      ));

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            theme: AppTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 844),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: TaskHomeBody(appState: state),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home-auto-tracking-pill')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('home-logbook-start-hero-card')),
          findsOneWidget);
      expect(find.text('Start your 12-week logbook'), findsOneWidget);
      expect(find.text('Start logbook'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
