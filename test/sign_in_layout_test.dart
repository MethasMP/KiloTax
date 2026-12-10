import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/auth/sign_in_screen.dart';
import 'package:provider/provider.dart';
import 'helpers/device_matrix_harness.dart';

class _State extends Fake with ChangeNotifier implements AppState {
  @override
  void prewarmAuthConnection() {}
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final compact in [false, true]) {
      testWidgets(
          '$platform compact=$compact exposes account and guest choices',
          (tester) async {
        await loadKiloClaimTestFonts();
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize =
              compact ? const Size(320, 568) : const Size(390, 844);
          await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
              value: _State(),
              child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.light,
                  home: Builder(
                      builder: (context) => MediaQuery(
                          data: MediaQuery.of(context).copyWith(
                              textScaler: TextScaler.linear(compact ? 2 : 1)),
                          child: const SignInScreen())))));
          await tester.pumpAndSettle();
          expect(find.text('Every work km, ATO-ready.'), findsOneWidget);
          expect(
            find.text('Track your trips and receipts in one place.'),
            findsNothing,
          );
          expect(find.text('Example trip'), findsOneWidget);
          expect(find.text('ATO logbook'), findsNothing);
          expect(find.text('24.6'), findsOneWidget);
          expect(find.text('km'), findsOneWidget);
          expect(find.text('Workshop → Richmond'), findsOneWidget);
          expect(find.text('1 fuel receipt attached'), findsOneWidget);
          expect(find.text('Sign in to back up your logbook.'), findsOneWidget);
          expect(find.text('Continue with Apple'), findsOneWidget);
          expect(find.text('Continue with Google'), findsOneWidget);

          final appleCenter = tester.getCenter(find.text('Continue with Apple'));
          final googleCenter =
              tester.getCenter(find.text('Continue with Google'));
          if (platform == TargetPlatform.iOS) {
            expect(appleCenter.dy, lessThan(googleCenter.dy));
          } else {
            expect(googleCenter.dy, lessThan(appleCenter.dy));
          }

          if (!compact) {
            final primary = find.text(platform == TargetPlatform.iOS
                ? 'Continue with Apple'
                : 'Continue with Google');
            expect(
              tester.getCenter(find.text('Workshop → Richmond')).dy,
              inInclusiveRange(844 * .32, 844 * .65),
            );
            expect(tester.getCenter(primary).dy, greaterThan(844 * .55));
            expect(
              tester.getBottomLeft(find.text('Privacy Policy')).dy,
              greaterThan(844 - 64),
            );
          }
          final guest = find.text('Continue without an account');
          await tester.ensureVisible(guest);
          await tester.pumpAndSettle();
          await tester.tap(guest);
          await tester.pumpAndSettle();
          expect(find.text('Continue on this device'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }
      });
    }
  }
}
