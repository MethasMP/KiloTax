import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Generates standard RFC 5545 `.ics` calendar events and opens the OS share /
/// calendar import sheet without requesting full device calendar permissions.
class CalendarReminderService {
  const CalendarReminderService._();

  /// Formats a local [DateTime] as an all-day `YYYYMMDD` value for iCalendar.
  static String formatIcsDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  /// Builds an RFC 5545 `.ics` payload for the ATO 12-week closing odometer
  /// reading on [closingDate].
  static String buildDay84Ics({
    required String vehicleName,
    required DateTime startDate,
    required DateTime closingDate,
    required double startingOdometer,
  }) {
    final dayStart = formatIcsDate(closingDate);
    final dayEnd = formatIcsDate(closingDate.add(const Duration(days: 1)));
    final startFormatted = formatIcsDate(startDate);
    final nowUtc = DateTime.now().toUtc();
    final stamp =
        '${formatIcsDate(nowUtc)}T${nowUtc.hour.toString().padLeft(2, '0')}${nowUtc.minute.toString().padLeft(2, '0')}${nowUtc.second.toString().padLeft(2, '0')}Z';
    final safeVehicle = _escapeIcsText(vehicleName);

    return [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//KiloClaim//ATO Logbook Reminder//EN',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'BEGIN:VEVENT',
      'UID:kiloclaim-day84-$startFormatted-$dayStart@kiloclaim.com.au',
      'DTSTAMP:$stamp',
      'DTSTART;VALUE=DATE:$dayStart',
      'DTEND;VALUE=DATE:$dayEnd',
      'SUMMARY:KiloClaim: Record closing odometer ($safeVehicle)',
      'DESCRIPTION:Your 12-week ATO logbook for $safeVehicle finishes today. Open KiloClaim to enter your dashboard odometer reading and lock in your 5-year car deduction rate. Opening reading: ${startingOdometer.toStringAsFixed(0)} km.',
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'DESCRIPTION:KiloClaim 12-week logbook closes today — record closing odometer',
      'TRIGGER:PT9H',
      'END:VALARM',
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'DESCRIPTION:KiloClaim 12-week logbook closes tomorrow',
      'TRIGGER:-PT15H',
      'END:VALARM',
      'END:VEVENT',
      'END:VCALENDAR',
    ].join('\r\n');
  }

  static String _escapeIcsText(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;')
      .replaceAll('\n', r'\n');

  /// Writes the `.ics` file to a temporary directory and launches the native
  /// calendar/share sheet so the user can save it to Apple or Google Calendar.
  static Future<bool> exportDay84Reminder({
    required String vehicleName,
    required DateTime startDate,
    required DateTime closingDate,
    required double startingOdometer,
  }) async {
    try {
      final ics = buildDay84Ics(
        vehicleName: vehicleName,
        startDate: startDate,
        closingDate: closingDate,
        startingOdometer: startingOdometer,
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/kiloclaim_day84_reminder.ics');
      await file.writeAsString(ics);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/calendar')],
          subject: 'KiloClaim Day 84 Odometer Reminder',
        ),
      );
      return true;
    } catch (e) {
      debugPrint('Could not export calendar reminder: $e');
      return false;
    }
  }
}
