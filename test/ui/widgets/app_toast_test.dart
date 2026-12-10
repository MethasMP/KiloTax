import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';

void main() {
  testWidgets(
    'AppToast on iOS respects root viewPadding.top even when called inside a modal bottom sheet',
    (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 47, bottom: 34),
            viewPadding: EdgeInsets.only(top: 47, bottom: 34),
          ),
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.iOS),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      builder: (sheetContext) => ElevatedButton(
                        onPressed: () {
                          AppToast.show(sheetContext, 'Local data cleared');
                        },
                        child: const Text('Trigger Toast'),
                      ),
                    );
                  },
                  child: const Text('Open Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Trigger Toast'));
      await tester.pump();

      final positioned = tester.widget<Positioned>(
        find.ancestor(
          of: find.text('Local data cleared'),
          matching: find.byType(Positioned),
        ),
      );

      expect(positioned.top, 57.0); // 47 (viewPadding.top) + 10
      expect(positioned.bottom, isNull);

      // Clean up active timer
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'AppToast on Android renders at the bottom above viewPadding.bottom',
    (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 24, bottom: 48),
            viewPadding: EdgeInsets.only(top: 24, bottom: 48),
          ),
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.android),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    AppToast.show(context, 'Saved');
                  },
                  child: const Text('Trigger Toast'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger Toast'));
      await tester.pump();

      final positioned = tester.widget<Positioned>(
        find.ancestor(
          of: find.text('Saved'),
          matching: find.byType(Positioned),
        ),
      );

      expect(positioned.top, isNull);
      expect(positioned.bottom, 72.0); // 48 (viewPadding.bottom) + 24

      // Clean up active timer
      await tester.pump(const Duration(seconds: 4));
    },
  );
}
