import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_slides_screen.dart';
import 'package:kiloclaim/ui/widgets/folio_assembly_mark.dart';

void main() {
  Widget welcome({bool reduced = false, required VoidCallback onComplete}) =>
      MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!),
        home: OnboardingSlidesScreen(onComplete: onComplete),
      );

  testWidgets('Welcome action works immediately while entrance is running',
      (tester) async {
    var started = false;
    await tester.pumpWidget(welcome(onComplete: () => started = true));
    expect(
        tester
            .widget<FolioAssemblyMark>(find.byType(FolioAssemblyMark))
            .progress
            .value,
        0);
    await tester.ensureVisible(find.text('Get started'));
    await tester.tap(find.text('Get started'));
    expect(started, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
      'Reduced motion shows completed artwork immediately with no ticker',
      (tester) async {
    await tester.pumpWidget(welcome(reduced: true, onComplete: () {}));
    expect(
        tester
            .widget<FolioAssemblyMark>(find.byType(FolioAssemblyMark))
            .progress
            .value,
        1);
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('Get started'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pack details are optional on a compact screen with large text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: OnboardingSlidesScreen(onComplete: () {}),
    ));

    expect(find.text('Work trip · 24.6 km'), findsNothing);
    expect(
      find.text(
          'Link work trips and dockets automatically into clean packs for your tax agent.',
          skipOffstage: false),
      findsOneWidget,
    );
    final sample = find.text('View example records');
    await tester.scrollUntilVisible(sample, 80);
    await tester.ensureVisible(sample);
    await tester.pumpAndSettle();
    await tester.tap(sample);
    await tester.pumpAndSettle();
    expect(find.text('Work trip · 24.6 km'), findsOneWidget);
    expect(find.text(r'Materials receipt · $86.40'), findsOneWidget);
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Get started').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Enabling reduced motion during entrance settles it immediately',
      (tester) async {
    await tester.pumpWidget(welcome(onComplete: () {}));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpWidget(welcome(reduced: true, onComplete: () {}));
    await tester.pump();
    expect(
        tester
            .widget<FolioAssemblyMark>(find.byType(FolioAssemblyMark))
            .progress
            .value,
        1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
