import 'logbook_period.dart';

/// The open period stores an exclusive end date. Both boundaries are local calendar days.
class LogbookSchedule {
  static DateTime day(DateTime d, [int offset = 0]) =>
      DateTime(d.year, d.month, d.day + offset);
  static int between(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day))
          .inDays;
  final LogbookPeriod period;
  final DateTime today;
  LogbookSchedule(this.period, this.today);
  bool get saved =>
      period.endOdometer != null && period.certifiedBusinessPercentage != null;
  DateTime get lastDay => saved ? day(period.endDate) : day(period.endDate, -1);
  int get weeks =>
      ((between(period.startDate, lastDay) + 1) / 7).ceil().clamp(1, 10000);
  int get week => (between(period.startDate, today) ~/ 7 + 1).clamp(1, weeks);
  bool get due => !saved && day(today).isAfter(lastDay);
  bool get finalWeek => !saved && !due && week == weeks;
}
