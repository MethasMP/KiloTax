import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_color.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/ui/widgets/app_bottom_sheet.dart';

void main() {
  testWidgets('AppBottomSheet.show opens sheet with drag handle and child', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                AppBottomSheet.show<void>(
                  context,
                  builder: (_) => const AppBottomSheet(
                    child: Text('Sheet Body Content'),
                  ),
                );
              },
              child: const Text('Open Sheet'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    expect(find.text('Sheet Body Content'), findsOneWidget);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(AppBottomSheet),
        matching: find.byType(Material),
      ).first,
    );
    expect(material.color, AppColor.surface);

    final handle = tester.widget<Container>(
      find.descendant(
        of: find.byType(AppBottomSheet),
        matching: find.byType(Container),
      ).first,
    );
    final handleDecoration = handle.decoration as BoxDecoration;
    expect(handleDecoration.color, AppColor.line);
  });

  testWidgets('AppBottomSheet pads above Android 3-button nav bar viewPadding',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 780),
            viewPadding: EdgeInsets.only(top: 38, bottom: 48),
            padding: EdgeInsets.only(top: 38, bottom: 48),
            viewInsets: EdgeInsets.zero,
          ),
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: AppBottomSheet(
                child: Text('Android Sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    final paddingWidget = tester.widget<Padding>(
      find.descendant(
        of: find.byType(AppBottomSheet),
        matching: find.byType(Padding),
      ).first,
    );
    final insets = paddingWidget.padding.resolve(TextDirection.ltr);
    expect(insets.bottom, greaterThanOrEqualTo(48 + 16));
  });
}
