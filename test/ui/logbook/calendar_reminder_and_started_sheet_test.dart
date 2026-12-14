import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/services/calendar/calendar_reminder_service.dart';
import 'package:kiloclaim/ui/screens/logbook/widgets/logbook_started_sheet.dart';

void main() {
  group('CalendarReminderService', () {
    test('generates valid RFC 5545 .ics payload for Day 84 closing odometer',
        () {
      final ics = CalendarReminderService.buildDay84Ics(
        vehicleName: 'Toyota HiLux, SR5',
        startDate: DateTime(2026, 7, 1),
        closingDate: DateTime(2026, 9, 22),
        startingOdometer: 45000,
      );

      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('DTSTART;VALUE=DATE:20260922'));
      expect(ics, contains('DTEND;VALUE=DATE:20260923'));
      expect(ics, contains(r'Toyota HiLux\, SR5'));
      expect(ics, contains('BEGIN:VALARM'));
      expect(ics, contains('END:VCALENDAR'));
    });
  });

  group('LogbookStartedSheet', () {
    testWidgets(
        'renders modern milestone card and invokes calendar callback cleanly at 320px 2x',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);

      var exported = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 844),
              textScaler: TextScaler.linear(2.0),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: LogbookStartedSheet(
                  vehicleName: 'Toyota HiLux',
                  startDate: DateTime(2026, 7, 1),
                  closingDate: DateTime(2026, 9, 22),
                  startingOdometer: 45000,
                  onAddCalendarReminder: () async {
                    exported = true;
                    return true;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('logbook-started-milestone-card')),
          findsOneWidget);
      expect(find.text('12-week logbook started'), findsOneWidget);
      expect(find.text('84 DAYS'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('logbook-add-calendar-cta')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('logbook-started-done-cta')), findsOneWidget);

      final cta = find.byKey(const ValueKey('logbook-add-calendar-cta'));
      await tester.ensureVisible(cta);
      await tester.pumpAndSettle();
      await tester.tap(cta);
      await tester.pumpAndSettle();
      expect(exported, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
