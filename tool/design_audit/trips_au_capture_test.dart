import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:kiloclaim/ui/screens/home/widgets/scaffold_bottom_nav_bar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../test/support/main_menu_fixtures.dart';

void main() {
  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
  });
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
    }
    await inter.load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
    await (FontLoader('packages/lucide_icons_flutter/Lucide')
          ..addFont(rootBundle
              .load('packages/lucide_icons_flutter/assets/lucide.ttf')))
        .load();
  });
  testWidgets('AU logbook ledger on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await seed(TaxMethod.logbook, empty: true);
    addTearDown(state.dispose);
    for (final (i, purpose, use) in [
      (
        0,
        'Deliver timber for the Wilson deck repair',
        TripClassification.business
      ),
      (1, '', TripClassification.unclassified),
      (2, 'Personal', TripClassification.personal),
    ]) {
      final date = DateTime(2026, 12, 7, 15 - i * 2);
      state.recordTrip(Trip(
          id: 'trip-$i',
          vehicleId: 'audit',
          date: date,
          enteredEndDate: date,
          startOdometer: 42000 - i * 20,
          endOdometer: 42012 - i * 20,
          distanceKm: 12,
          purpose: purpose,
          classification: use,
          taxMethod: TaxMethod.logbook,
          originAddress: 'Alexandria',
          destinationAddress: 'Bondi'));
    }
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
            theme: AppTheme.light,
            home: RepaintBoundary(
                key: const ValueKey('capture'),
                child: Scaffold(
                    body: TripsLedgerTab(
                        appState: state, financialYear: '2026-27'),
                    bottomNavigationBar: ScaffoldBottomNavBar(
                        currentIndex: 1,
                        taxMethod: TaxMethod.logbook,
                        onTabSelected: (_) {},
                        onCenterActionTap: () {}))))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(find.byKey(const ValueKey('capture')),
        matchesGoldenFile('trips_au_captures/logbook.png'));
  });
}
