import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/layout/app_text_scale.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';

class LedgerWeekStrip extends StatelessWidget {
  const LedgerWeekStrip({
    super.key,
    required this.day,
    required this.anchor,
    this.recordDays = const {},
    required this.onChanged,
  });

  final DateTime? day;
  final DateTime anchor;
  final Set<DateTime> recordDays;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final current = day ?? anchor;
    final monday = DateTime(
      current.year,
      current.month,
      current.day - current.weekday + 1,
    );
    DateTime offset(int days) =>
        DateTime(monday.year, monday.month, monday.day + days);
    final sunday = offset(6);

    return Container(
      padding: const EdgeInsets.fromLTRB(S.sm, S.xs, S.sm, S.sm),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => onChanged(offset(current.weekday - 8)),
                icon: const Icon(Icons.chevron_left, color: AppColor.inkMuted),
              ),
              Expanded(
                child: Text(
                  '${DateFormat.MMMd().format(monday)} – ${DateFormat.MMMd().format(sunday)}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.cardTitle,
                ),
              ),
              IconButton(
                tooltip: 'Next week',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => onChanged(offset(current.weekday + 6)),
                icon: const Icon(Icons.chevron_right, color: AppColor.inkMuted),
              ),
            ],
          ),
          const SizedBox(height: S.xs),
          if (day != null)
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: () => onChanged(null),
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('Show all dates'))),
          LayoutBuilder(
            builder: (context, constraints) {
              final useWrap = AppTextScale.bodyScale(context) >= 1.3 ||
                  constraints.maxWidth < 280;
              final cells = [
                for (var i = 0; i < 7; i++)
                  _DayCell(
                    date: offset(i),
                    hasRecords: recordDays.contains(offset(i)),
                    selected: DateUtils.isSameDay(offset(i), day),
                    isToday: DateUtils.isSameDay(offset(i), now),
                    onTap: () {
                      final date = offset(i);
                      final selected = DateUtils.isSameDay(date, day);
                      onChanged(selected ? null : date);
                    },
                  ),
              ];
              if (useWrap) {
                return Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  spacing: S.xs,
                  runSpacing: S.xs,
                  children: cells,
                );
              }
              return Row(
                children: [
                  for (final cell in cells) Expanded(child: cell),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.selected,
    required this.isToday,
    required this.hasRecords,
    required this.onTap,
  });

  final DateTime date;
  final bool selected;
  final bool isToday;
  final bool hasRecords;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primaryColor =
        selected ? Colors.white : (isToday ? AppColor.brand : AppColor.ink);
    final weekdayColor = selected
        ? Colors.white.withValues(alpha: 0.85)
        : (isToday ? AppColor.brand : AppColor.inkSubtle);

    return Semantics(
      selected: selected,
      hint: hasRecords ? "Has records" : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(40, 52),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            shape: RoundedRectangleBorder(
              borderRadius: R.controlR,
              side: !selected && isToday
                  ? BorderSide(color: AppColor.brand.withValues(alpha: 0.45))
                  : BorderSide.none,
            ),
            foregroundColor: primaryColor,
            backgroundColor: selected
                ? AppColor.brand
                : (isToday ? AppColor.brandTint : Colors.transparent),
          ),
          onPressed: onTap,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${DateFormat.E().format(date)}\n',
                    style: AppType.eyebrow.copyWith(
                      color: weekdayColor,
                      letterSpacing: 0.2,
                    ),
                  ),
                  TextSpan(
                    text: '${date.day}',
                    style: AppType.cardNumeric.copyWith(
                      color: primaryColor,
                      fontWeight: (selected || isToday)
                          ? FontWeight.w700
                          : FontWeight.w600,
                    ),
                  ),
                ],
              ),
              style: AppType.cardNumeric.copyWith(color: primaryColor),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            DecoratedBox(
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: !hasRecords
                        ? Colors.transparent
                        : selected
                            ? AppColor.onNavy
                            : AppColor.brandBright),
                child: const SizedBox.square(dimension: 5))
          ]),
        ),
      ),
    );
  }
}
