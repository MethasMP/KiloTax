import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../services/calendar/calendar_reminder_service.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/app_toast.dart';

/// Modern Post-Start confirmation sheet shown immediately after a user starts
/// a 12-week ATO logbook. Surfaces the Day 84 closing odometer target date and
/// offers a permission-free 1-tap Calendar reminder export.
class LogbookStartedSheet extends StatefulWidget {
  final String vehicleName;
  final DateTime startDate;
  final DateTime closingDate;
  final double startingOdometer;
  final Future<bool> Function()? onAddCalendarReminder;

  const LogbookStartedSheet({
    super.key,
    required this.vehicleName,
    required this.startDate,
    required this.closingDate,
    required this.startingOdometer,
    this.onAddCalendarReminder,
  });

  static Future<void> show(
    BuildContext context, {
    required String vehicleName,
    required DateTime startDate,
    required DateTime closingDate,
    required double startingOdometer,
    Future<bool> Function()? onAddCalendarReminder,
  }) =>
      AppBottomSheet.show<void>(
        context,
        isDismissible: false,
        builder: (_) => LogbookStartedSheet(
          vehicleName: vehicleName,
          startDate: startDate,
          closingDate: closingDate,
          startingOdometer: startingOdometer,
          onAddCalendarReminder: onAddCalendarReminder,
        ),
      );

  @override
  State<LogbookStartedSheet> createState() => _LogbookStartedSheetState();
}

class _LogbookStartedSheetState extends State<LogbookStartedSheet> {
  bool _exporting = false;

  Future<void> _exportReminder() async {
    if (_exporting) return;
    AppHaptic.light();
    setState(() => _exporting = true);
    final ok = widget.onAddCalendarReminder != null
        ? await widget.onAddCalendarReminder!()
        : await CalendarReminderService.exportDay84Reminder(
            vehicleName: widget.vehicleName,
            startDate: widget.startDate,
            closingDate: widget.closingDate,
            startingOdometer: widget.startingOdometer,
          );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (!ok) {
      AppToast.show(context, 'Could not open calendar export');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(S.xl, S.sm, S.xl, S.xl),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColor.positiveTint,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColor.positive.withValues(alpha: 0.24),
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  LucideIcons.shieldCheck,
                  size: AppIconSize.control,
                  color: AppColor.positive,
                ),
              ),
              const SizedBox(width: S.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DAY 1 OF 84 · STARTED',
                      style: AppType.eyebrow.copyWith(
                        color: AppColor.positiveInk,
                      ),
                    ),
                    const SizedBox(height: S.xxs),
                    const Text(
                      '12-week logbook started',
                      style: AppType.titleSmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: S.lg),
          DecoratedBox(
            key: const ValueKey('logbook-started-milestone-card'),
            decoration: BoxDecoration(
              color: AppColor.surfaceNavy,
              borderRadius: R.cardR,
            ),
            child: Padding(
              padding: const EdgeInsets.all(S.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'START DATE',
                              style: AppType.eyebrow
                                  .copyWith(color: AppColor.onNavyMuted),
                            ),
                            const SizedBox(height: S.xs),
                            Text(
                              Formatters.date(widget.startDate),
                              style: AppType.bodyStrong.copyWith(
                                color: AppColor.onNavy,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                            const SizedBox(height: S.xxs),
                            Text(
                              '${Formatters.odometer(widget.startingOdometer)} km',
                              style: AppType.secondary.copyWith(
                                color: AppColor.onNavyMuted,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: S.sm),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColor.navyRaised,
                            borderRadius: R.chipR,
                            border: Border.all(color: AppColor.navyLine),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.sm,
                              vertical: S.xs,
                            ),
                            child: Text(
                              '84 DAYS',
                              style: AppType.eyebrow.copyWith(
                                color: AppColor.onNavyMuted,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'DAY 84 DUE',
                              style: AppType.eyebrow
                                  .copyWith(color: AppColor.brandBright),
                            ),
                            const SizedBox(height: S.xs),
                            Text(
                              Formatters.date(widget.closingDate),
                              textAlign: TextAlign.right,
                              style: AppType.bodyStrong.copyWith(
                                color: AppColor.onNavy,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                            const SizedBox(height: S.xxs),
                            Text(
                              'Closing odometer',
                              textAlign: TextAlign.right,
                              style: AppType.secondary.copyWith(
                                color: AppColor.onNavyMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: S.lg),
          FilledButton.icon(
            key: const ValueKey('logbook-add-calendar-cta'),
            onPressed: _exporting ? null : _exportReminder,
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.brand,
              foregroundColor: AppColor.onNavy,
              minimumSize: const Size(S.huge, 52),
              shape: RoundedRectangleBorder(borderRadius: R.controlR),
              textStyle: AppType.bodyStrong,
            ),
            icon: const Icon(
              LucideIcons.calendarPlus,
              size: AppIconSize.control,
            ),
            label: Text(
              _exporting
                  ? 'Opening calendar…'
                  : 'Add Day 84 reminder to Calendar',
            ),
          ),
          const SizedBox(height: S.xs),
          Text(
            'Opens Apple or Google Calendar · No account access needed',
            textAlign: TextAlign.center,
            style: AppType.secondary.copyWith(color: AppColor.inkSubtle),
          ),
          const SizedBox(height: S.md),
          OutlinedButton(
            key: const ValueKey('logbook-started-done-cta'),
            onPressed: () {
              AppHaptic.select();
              Navigator.of(context).pop();
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColor.ink,
              side: const BorderSide(color: AppColor.line),
              minimumSize: const Size(S.huge, S.huge),
              shape: RoundedRectangleBorder(borderRadius: R.controlR),
              textStyle: AppType.bodyStrong,
            ),
            child: const Text('Done, go to Home'),
          ),
        ],
      ),
    ),
    );
  }
}
