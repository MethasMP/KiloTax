import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/home/main_scaffold_screen.dart';
import 'package:kiloclaim/ui/screens/home/widgets/scaffold_bottom_nav_bar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/device_matrix_harness.dart';
import '../../support/main_menu_fixtures.dart' as fixtures;

void main() {
  setUpAll(loadKiloClaimTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Widget wrapApp({
    required Widget home,
    double textScale = 1.0,
  }) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: home,
    );
  }

  Widget wrapScaffold(
    AppState state, {
    double textScale = 1.0,
  }) {
    return ChangeNotifierProvider<AppState>.value(
      value: state,
      child: wrapApp(
        home: const MainScaffoldScreen(),
        textScale: textScale,
      ),
    );
  }

  testWidgets(
      'compact 360x780 renders ScaffoldBottomNavBar and no NavigationRail',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 780);
    tester.view.viewPadding = const FakeViewPadding(top: 38, bottom: 48);
    tester.view.padding = const FakeViewPadding(top: 38, bottom: 48);
    addTearDown(tester.view.reset);

    final state = await fixtures.seed(TaxMethod.centsPerKm);
    addTearDown(state.dispose);

    await tester.pumpWidget(wrapScaffold(state));
    await tester.pumpAndSettle();

    expect(find.byType(ScaffoldBottomNavBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in <(String, Size, FakeViewPadding)>[
    (
      'foldable 673x841',
      const Size(673, 841),
      const FakeViewPadding(top: 24, bottom: 24),
    ),
    (
      'tablet 1024x768',
      const Size(1024, 768),
      const FakeViewPadding(top: 24, bottom: 20),
    ),
    (
      'landscape phone 780x360',
      const Size(780, 360),
      const FakeViewPadding(top: 24, bottom: 24),
    ),
  ]) {
    testWidgets(
        'expanded ${scenario.$1} renders NavigationRail and no ScaffoldBottomNavBar',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = scenario.$2;
      tester.view.viewPadding = scenario.$3;
      tester.view.padding = scenario.$3;
      addTearDown(tester.view.reset);

      final state = await fixtures.seed(TaxMethod.centsPerKm);
      addTearDown(state.dispose);

      await tester.pumpWidget(wrapScaffold(state));
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(ScaffoldBottomNavBar), findsNothing);
      expect(find.byType(VerticalDivider), findsOneWidget);

      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.destinations.length, 4);
      expect(rail.leading, isNotNull);

      final bodyRect = tester.getRect(find.byType(IndexedStack).first);
      expect(bodyRect.width, lessThanOrEqualTo(720.0 + 0.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'logbook method keeps capture leading button in expanded NavigationRail',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.reset);

    final state = await fixtures.seed(TaxMethod.logbook);
    addTearDown(state.dispose);

    await tester.pumpWidget(wrapScaffold(state));
    await tester.pumpAndSettle();

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.leading, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'resizing from compact to expanded preserves selected destination tab',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);

    final state = await fixtures.seed(TaxMethod.centsPerKm);
    addTearDown(state.dispose);

    await tester.pumpWidget(wrapScaffold(state));
    await tester.pumpAndSettle();

    expect(find.byType(ScaffoldBottomNavBar), findsOneWidget);

    await tester.tap(find.text('Expenses').hitTestable());
    await tester.pumpAndSettle();

    expect(
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
      2,
    );

    // Resize to unfolded foldable / tablet expanded width.
    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(ScaffoldBottomNavBar), findsNothing);
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      2,
    );
    expect(
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
      2,
    );
    expect(tester.takeException(), isNull);

    // Switch tab on rail, then resize back to compact portrait phone.
    await tester.tap(find.text('Tax').hitTestable());
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      3,
    );

    tester.view.physicalSize = const Size(360, 780);
    await tester.pumpAndSettle();

    expect(find.byType(ScaffoldBottomNavBar), findsOneWidget);
    expect(
      tester
          .widget<ScaffoldBottomNavBar>(find.byType(ScaffoldBottomNavBar))
          .currentIndex,
      3,
    );
    expect(
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
      3,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('zero overflow at 2.0x text scale on 360dp bottom nav bar',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 780);
    tester.view.viewPadding = const FakeViewPadding(top: 38, bottom: 48);
    tester.view.padding = const FakeViewPadding(top: 38, bottom: 48);
    addTearDown(tester.view.reset);

    var selectedIndex = 0;

    await tester.pumpWidget(
      wrapApp(
        textScale: 2.0,
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: const SizedBox.expand(),
            bottomNavigationBar: ScaffoldBottomNavBar(
              currentIndex: selectedIndex,
              taxMethod: TaxMethod.centsPerKm,
              onTabSelected: (index) => setState(() => selectedIndex = index),
              onCenterActionTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final label in const ['Home', 'Trips', 'Expenses', 'Tax']) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('Expenses').hitTestable());
    await tester.pumpAndSettle();
    expect(selectedIndex, 2);
    expect(tester.takeException(), isNull);
  });
}
