import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/layout/app_text_scale.dart';
import 'package:kiloclaim/core/layout/viewport_budget.dart';
import 'package:kiloclaim/core/theme/app_space.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/ui/widgets/adaptive_row.dart';
import 'package:kiloclaim/ui/widgets/layout/adaptive_action_page.dart';

void main() {
  group('AppTextScale & DisplayTextClamp', () {
    test('clamp enforces 0.85..2.0 bounds', () {
      expect(
        AppTextScale.clamp(const TextScaler.linear(0.5)).scale(14.0) / 14.0,
        closeTo(AppTextScale.minScale, 0.001),
      );
      expect(
        AppTextScale.clamp(const TextScaler.linear(1.25)).scale(14.0) / 14.0,
        closeTo(1.25, 0.001),
      );
      expect(
        AppTextScale.clamp(const TextScaler.linear(3.0)).scale(14.0) / 14.0,
        closeTo(AppTextScale.maxScale, 0.001),
      );
    });

    testWidgets('isAccessibility flips above 1.35 and DisplayTextClamp caps at 1.25',
        (tester) async {
      late bool at115;
      late bool at135;
      late bool at150;
      late double clampedScale;

      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.15)),
                child: Builder(builder: (ctx) {
                  at115 = AppTextScale.isAccessibility(ctx);
                  return const SizedBox.shrink();
                }),
              ),
              MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
                child: Builder(builder: (ctx) {
                  at135 = AppTextScale.isAccessibility(ctx);
                  return const SizedBox.shrink();
                }),
              ),
              MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: Builder(builder: (ctx) {
                  at150 = AppTextScale.isAccessibility(ctx);
                  return DisplayTextClamp(
                    child: Builder(builder: (inner) {
                      clampedScale = AppTextScale.bodyScale(inner);
                      return const SizedBox.shrink();
                    }),
                  );
                }),
              ),
            ],
          ),
        ),
      );

      expect(at115, isFalse);
      expect(at135, isFalse);
      expect(at150, isTrue);
      expect(clampedScale, closeTo(1.25, 0.001));
    });
  });

  group('ViewportBudget', () {
    test('classifies OPPO compact, Redmi regular, spacious, and micro landscape',
        () {
      const oppo = ViewportBudget(
        maxWidth: 360,
        maxHeight: 614,
        textScaler: TextScaler.linear(1.0),
      );
      expect(oppo.widthClass, WidthClass.compactNarrow);
      expect(oppo.density, DensityTier.compact);
      expect(oppo.heroCanvasHeight, 72.0);
      expect(oppo.sectionGap, S.md);
      expect(oppo.isCompact, isTrue);
      expect(oppo.isNarrow, isTrue);

      const redmi = ViewportBudget(
        maxWidth: 393,
        maxHeight: 740,
        textScaler: TextScaler.linear(1.0),
      );
      expect(redmi.widthClass, WidthClass.regular);
      expect(redmi.density, DensityTier.regular);
      expect(redmi.heroCanvasHeight, 92.0);
      expect(redmi.sectionGap, S.xl);
      expect(redmi.isCompact, isFalse);
      expect(redmi.isNarrow, isFalse);

      const spacious = ViewportBudget(
        maxWidth: 430,
        maxHeight: 780,
        textScaler: TextScaler.linear(1.0),
      );
      expect(spacious.density, DensityTier.spacious);
      expect(spacious.heroCanvasHeight, 108.0);
      expect(spacious.sectionGap, S.xxl);

      const landscape = ViewportBudget(
        maxWidth: 780,
        maxHeight: 260,
        textScaler: TextScaler.linear(1.0),
      );
      expect(landscape.widthClass, WidthClass.expanded);
      expect(landscape.density, DensityTier.micro);
      expect(landscape.heroCanvasHeight, 0.0);
      expect(landscape.isCompact, isTrue);

      const accessibility = ViewportBudget(
        maxWidth: 360,
        maxHeight: 614,
        textScaler: TextScaler.linear(1.5),
      );
      expect(accessibility.isAccessibilityText, isTrue);
      expect(accessibility.density, DensityTier.micro);
    });
  });

  group('AdaptiveRow', () {
    testWidgets('uses local LayoutBuilder constraints rather than window width',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(900, 800),
              textScaler: TextScaler.linear(1.6),
            ),
            child: Scaffold(
              body: SizedBox(
                width: 320,
                child: AdaptiveRow(
                  children: [Text('A'), Text('B')],
                ),
              ),
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(AdaptiveRow),
          matching: find.byType(Wrap),
        ),
        findsOneWidget,
      );
    });
  });

  group('AdaptiveActionPage', () {
    testWidgets('omits scroll affordances when content fits above CTA',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      late ViewportBudget capturedBudget;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              padding: EdgeInsets.only(top: 38, bottom: 48),
              viewPadding: EdgeInsets.only(top: 38, bottom: 48),
            ),
            child: AdaptiveActionPage(
              bodyBuilder: (context, budget) {
                capturedBudget = budget;
                return const SizedBox(height: 300, child: Text('Fits'));
              },
              bottomAction: FilledButton(
                onPressed: () {},
                child: const Text('Continue'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(capturedBudget.widthClass, WidthClass.compactNarrow);
      expect(capturedBudget.density, DensityTier.compact);
      expect(
        find.byKey(const ValueKey('adaptive-scroll-top-affordance')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('adaptive-scroll-bottom-affordance')),
        findsNothing,
      );
    });

    testWidgets('shows bottom and top affordances dynamically on overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              padding: EdgeInsets.only(top: 38, bottom: 48),
              viewPadding: EdgeInsets.only(top: 38, bottom: 48),
            ),
            child: AdaptiveActionPage(
              scrollController: controller,
              bodyBuilder: (context, budget) => const SizedBox(
                height: 1200,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text('Tall Content'),
                ),
              ),
              bottomAction: FilledButton(
                onPressed: () {},
                child: const Text('Continue'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('adaptive-scroll-top-affordance')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('adaptive-scroll-bottom-affordance')),
        findsOneWidget,
      );

      controller.jumpTo(200);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('adaptive-scroll-top-affordance')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('adaptive-scroll-bottom-affordance')),
        findsOneWidget,
      );

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('adaptive-scroll-top-affordance')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('adaptive-scroll-bottom-affordance')),
        findsNothing,
      );
    });
  });
}
