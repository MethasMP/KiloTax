import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_slides_screen.dart';
import 'package:kiloclaim/ui/screens/onboarding/widgets/welcome_evidence_preview.dart';

import 'helpers/device_matrix_harness.dart';

void main() {
  testWidgets(
      'Welcome fits above the fold across standard portrait profiles and shows scroll affordance on overflow',
      (tester) async {
    var starts = 0;

    await pumpDeviceMatrix(
      tester,
      build: (_) => OnboardingSlidesScreen(onComplete: () => starts++),
      primaryCtaFinder: find.widgetWithText(FilledButton, 'Get started'),
      lastAboveFoldElementFinder: find.text('1-tap export'),
      requireAboveFoldAtStandardScale: true,
      requireScrollAffordanceOnOverflow: true,
      onProfileVerified: (profile) async {
        expect(find.text('EXAMPLE JOB'), findsOneWidget, reason: profile.id);
        expect(
          find.text('Richmond kitchen fit-out'),
          findsOneWidget,
          reason: profile.id,
        );
        expect(
          find.descendant(
            of: find.byType(WelcomeEvidencePreview),
            matching: find.text('ATO-ready'),
          ),
          findsOneWidget,
          reason: profile.id,
        );
        expect(find.text('24.6 km'), findsOneWidget, reason: profile.id);
        expect(find.text(r'$86.40'), findsOneWidget, reason: profile.id);
        expect(
          find.text('View example records'),
          findsOneWidget,
          reason: profile.id,
        );

        if (profile == DeviceProfile.oppoColorOs3Button_100 ||
            profile == DeviceProfile.oppoColorOs3Button_115) {
          final titleRect = tester.getRect(find.text('Richmond kitchen fit-out'));
          final pillRect = tester.getRect(
            find.descendant(
              of: find.byType(WelcomeEvidencePreview),
              matching: find.text('ATO-ready'),
            ),
          );
          expect(
            pillRect.top,
            lessThan(titleRect.bottom),
            reason:
                '[${profile.id}] ATO-ready pill must stay beside the title on 360dp',
          );

          final atoRect = tester.getRect(find.text('ATO-ready').last);
          final autoRect = tester.getRect(find.text('Auto-linked'));
          final exportRect = tester.getRect(find.text('1-tap export'));
          expect(
            (atoRect.center.dy - autoRect.center.dy).abs(),
            lessThanOrEqualTo(2.0),
            reason: '[${profile.id}] Trust chips must share one row on 360dp',
          );
          expect(
            (atoRect.center.dy - exportRect.center.dy).abs(),
            lessThanOrEqualTo(2.0),
            reason: '[${profile.id}] Trust chips must share one row on 360dp',
          );
        }

        if (profile == DeviceProfile.androidAccessibility200 ||
            profile == DeviceProfile.landscapePhone) {
          expect(
            find.byKey(kAdaptiveScrollBottomAffordanceKey),
            findsOneWidget,
            reason:
                '[${profile.id}] Overflowing welcome screen must render bottom scroll affordance',
          );
        }

        final previousStarts = starts;
        await tester.tap(find.widgetWithText(FilledButton, 'Get started'));
        await tester.pump();
        expect(starts, previousStarts + 1, reason: profile.id);
      },
    );

    expect(starts, kStandardDeviceProfiles.length);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
        'Welcome keeps actions reachable and opens example records at 320x568, text scale $scale',
        (tester) async {
      await loadKiloClaimTestFonts();
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var starts = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: OnboardingSlidesScreen(onComplete: () => starts++),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final start = find.widgetWithText(FilledButton, 'Get started');
      expect(tester.getRect(start).bottom, lessThanOrEqualTo(568));
      await tester.tap(start);
      expect(starts, 1);

      final detailsButton = find.text('View example records');
      await tester.scrollUntilVisible(
        detailsButton,
        100,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();
      expect(find.text('EXAMPLE JOB'), findsOneWidget);
      expect(find.text('Richmond kitchen fit-out'), findsOneWidget);
      expect(find.text('24.6 km'), findsOneWidget);
      expect(find.text(r'$86.40'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(WelcomeEvidencePreview),
          matching: find.text('ATO-ready'),
        ),
        findsOneWidget,
      );

      await tester.tap(detailsButton);
      await tester.pumpAndSettle();
      expect(find.text('Work trip · 24.6 km'), findsOneWidget);
      expect(find.text(r'Materials receipt · $86.40'), findsOneWidget);
      expect(starts, 1, reason: 'Exploring examples does not start setup');
      expect(tester.takeException(), isNull);
    });
  }
}
