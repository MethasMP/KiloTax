import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_motion.dart';
import 'package:kiloclaim/ui/screens/launch/launch_reveal.dart';

void main() {
  final overlay = find.descendant(
    of: find.byType(LaunchReveal),
    matching: find.byType(CustomPaint),
  );

  testWidgets('Input is live during reveal and rebuilds do not replay it',
      (tester) async {
    var taps = 0;
    Widget screen() => LaunchReveal(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
          ),
        );
    await tester.pumpWidget(screen());
    expect(overlay, findsOneWidget);
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
    await tester.pump(AppMotion.release + const Duration(milliseconds: 16));
    expect(overlay, findsNothing);
    await tester.pumpWidget(screen());
    expect(overlay, findsNothing);
  });

  testWidgets('Reduced motion shows the destination immediately', (tester) async {
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: LaunchReveal(child: SizedBox.expand()),
    ));
    expect(overlay, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
