import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_slides_screen.dart';

import 'helpers/device_matrix_harness.dart';

void main() {
  testWidgets(
      'Welcome keeps the primary action reachable across 1,250 real-Inter layouts including Android 3-button nav',
      (tester) async {
    await loadKiloClaimTestFonts();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const widths = [320.0, 360.0, 393.0, 430.0, 600.0];
    const heights = [568.0, 640.0, 740.0, 812.0, 932.0];
    const scales = [1.0, 1.15, 1.3, 1.6, 2.0];
    const insets = [
      EdgeInsets.zero,
      EdgeInsets.only(top: 24, bottom: 24),
      EdgeInsets.only(top: 38, bottom: 48),
      EdgeInsets.only(top: 44, bottom: 34),
      EdgeInsets.only(top: 59, bottom: 34),
    ];
    var cases = 0;
    var taps = 0;
    void onComplete() => taps++;

    for (final width in widths) {
      for (final height in heights) {
        await tester.binding.setSurfaceSize(Size(width, height));
        for (final scale in scales) {
          for (final padding in insets) {
            for (final reducedMotion in [false, true]) {
              final scenario = '$width × $height, text $scale, '
                  'insets $padding, reduced motion $reducedMotion';
              await tester.pumpWidget(MaterialApp(
                theme: AppTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    padding: padding,
                    viewPadding: padding,
                    disableAnimations: reducedMotion,
                  ),
                  child: child!,
                ),
                home: OnboardingSlidesScreen(
                  key: ValueKey(reducedMotion),
                  onComplete: onComplete,
                ),
              ));
              final action = find.widgetWithText(FilledButton, 'Get started');
              expect(tester.takeException(), isNull, reason: scenario);
              expect(action.hitTestable(), findsOneWidget, reason: scenario);
              expect(tester.getSize(action).height, greaterThanOrEqualTo(48),
                  reason: scenario);
              expect(tester.getRect(action).bottom,
                  lessThanOrEqualTo(height - padding.bottom),
                  reason: scenario);
              await tester.tap(action);
              cases++;
            }
          }
        }
      }
    }
    expect(cases, 1250);
    expect(taps, cases);
  });
}
