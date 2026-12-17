import 'package:flutter/material.dart';

import '../../core/theme/app_color.dart';
import '../../core/theme/app_typography.dart';

class LedgerHeader extends StatelessWidget {
  const LedgerHeader({
    super.key,
    required this.title,
    required this.calendarVisible,
    required this.onToggleCalendar,
    this.action,
  });

  final String title;
  final bool calendarVisible;
  final VoidCallback onToggleCalendar;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Semantics(
                header: true, child: Text(title, style: AppType.title))),
        if (action != null) action!,
        IconButton(
          tooltip: 'Filter by date',
          isSelected: calendarVisible,
          selectedIcon: const Icon(Icons.calendar_month, color: AppColor.brand),
          icon: const Icon(Icons.calendar_today_outlined, size: 21),
          onPressed: onToggleCalendar,
        ),
      ]);
}
