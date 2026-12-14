import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_typography.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/ui/screens/home/widgets/scaffold_bottom_nav_bar.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('Inter');
    for (final weight in ['Regular', 'SemiBold']) {
      loader.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
    }
    await loader.load();
  });
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('Navigation remains readable at $width / $scale', (t) async {
        t.view.physicalSize = Size(width, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        var tapped = false;
        var captured = false;
        await t.pumpWidget(MaterialApp(
          theme: ThemeData(fontFamily: 'Inter', textTheme: AppType.textTheme),
          home: MediaQuery(
            data: MediaQueryData(
                size: Size(width, 844), textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: const SizedBox.expand(key: ValueKey('page-body')),
              bottomNavigationBar: ScaffoldBottomNavBar(
                currentIndex: 0,
                taxMethod: TaxMethod.logbook,
                onTabSelected: (index) => tapped = index == 2,
                onCenterActionTap: () => captured = true,
              ),
            ),
          ),
        ));
        final semantics = t.ensureSemantics();
        try {
          expect(t.takeException(), isNull);
          for (final label in ['Home', 'Trips', 'Expenses', 'Tax']) {
            expect(find.text(label), findsOneWidget);
            final bounds = t.getRect(find.text(label));
            expect(bounds.left, greaterThanOrEqualTo(0));
            expect(bounds.right, lessThanOrEqualTo(width));
            expect(bounds.bottom, lessThanOrEqualTo(844));
          }
          final centerAction = find.bySemanticsLabel('Scan receipt');
          expect(centerAction, findsOneWidget);
          final centerBounds = t.getRect(centerAction);
          expect(centerBounds.size, const Size(48, 48));
          expect(centerBounds.left, greaterThanOrEqualTo(0));
          expect(centerBounds.right, lessThanOrEqualTo(width));
          final barBounds = t.getRect(find.byType(ScaffoldBottomNavBar));
          final bodyBounds = t.getRect(find.byKey(const ValueKey('page-body')));
          expect(barBounds.bottom, 844);
          expect(bodyBounds.height, greaterThan(844 * 0.8));
          expect(bodyBounds.bottom, barBounds.top);
          expect(barBounds.contains(centerBounds.center), isTrue);
          await t.tap(find.text('Expenses'));
          expect(tapped, isTrue);
          await t.tapAt(centerBounds.topCenter + const Offset(0, 4));
          expect(captured, isTrue);
        } finally {
          semantics.dispose();
        }
      });
    }
  }
  testWidgets('CPK has five balanced slots and preserves Tax and Scan actions',
      (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var selected = -1;
    var added = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: ScaffoldBottomNavBar(
          currentIndex: 0,
          onTabSelected: (index) => selected = index,
          onCenterActionTap: () => added++,
        ),
      ),
    ));
    final destinations = [
      find.text('Home'),
      find.text('Trips'),
      find.bySemanticsLabel('Scan receipt'),
      find.text('Expenses'),
      find.text('Tax'),
    ];
    final centers = destinations.map((item) => t.getCenter(item).dx).toList();
    final spacing = centers[1] - centers[0];
    expect(centers[2] - centers[1], closeTo(spacing, 1));
    expect(centers[3] - centers[2], closeTo(spacing, 1));
    expect(centers[4] - centers[3], closeTo(spacing, 1));
    await t.tap(find.text('Tax'));
    expect(selected, 3);
    await t.tap(find.bySemanticsLabel('Scan receipt'));
    expect(added, 1);
    expect(t.takeException(), isNull);
  });
}
