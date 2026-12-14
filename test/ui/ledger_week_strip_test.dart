import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:kiloclaim/core/theme/app_color.dart';
import 'package:kiloclaim/ui/widgets/ledger_week_strip.dart';

void main() {
  testWidgets('Record indicators follow calendar days without selecting them',
      (tester) async {
    final date = DateTime(2026, 12, 31);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LedgerWeekStrip(
      anchor: date,
      day: null,
      recordDays: {date},
      onChanged: (_) {},
    ))));
    final marked = find.byWidgetPredicate((widget) =>
        widget is Semantics && widget.properties.hint == 'Has records');
    expect(marked, findsOneWidget);
    expect(find.descendant(of: marked, matching: find.text('Thu\n31')),
        findsOneWidget);
    expect(find.text('Show all dates'), findsNothing);
  });

  testWidgets('Select a day, move across years, and restore all dates',
      (tester) async {
    final anchor = DateTime(2026, 12, 31);
    DateTime? day;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (_, setState) => LedgerWeekStrip(
          day: day,
          anchor: anchor,
          onChanged: (value) => setState(() => day = value)),
    ))));
    await tester.tap(find.text('Fri\n1'));
    await tester.pump();
    expect(day, DateTime(2027, 1, 1));
    final selectedText = tester.widget<Text>(find.text('Fri\n1'));
    expect(selectedText.style?.color, Colors.white);

    await tester.tap(find.byTooltip('Previous week'));
    await tester.pump();
    expect(day, DateTime(2026, 12, 25));
    await tester.tap(find.byTooltip('Next week'));
    await tester.pump();
    expect(day, DateTime(2027, 1, 1));
    await tester.tap(find.text('Show all dates'));
    await tester.pump();
    expect(day, isNull);
  });

  testWidgets('Highlights today without auto-filtering when day is null',
      (tester) async {
    final now = DateTime.now();
    final todayLabel = '${DateFormat.E().format(now)}\n${now.day}';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LedgerWeekStrip(
          day: null,
          anchor: now,
          onChanged: (_) {},
        ),
      ),
    ));

    final todayText = tester.widget<Text>(find.text(todayLabel));
    expect(todayText.style?.color, AppColor.brand);
  });
}
