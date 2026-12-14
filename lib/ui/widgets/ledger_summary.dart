import 'package:flutter/material.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';

/// Shared scope and totals for the ledger and its review screens.
class LedgerSummary extends StatelessWidget {
  const LedgerSummary(
      {super.key,
      required this.icon,
      required this.heading,
      this.title,
      this.metrics = const []});
  final IconData icon;
  final Widget heading;
  final String? title;
  final List<String> metrics;
  @override
  Widget build(BuildContext context) => Container(
        decoration:
            BoxDecoration(color: AppColor.surfaceNavy, borderRadius: R.cardR),
        padding: const EdgeInsets.all(S.lg),
        child: Row(children: [
          Container(
              padding: const EdgeInsets.all(S.sm),
              decoration: BoxDecoration(
                  color: AppColor.navyRaised, borderRadius: R.controlR),
              child: Icon(icon, color: AppColor.brandTintStrong, size: 22)),
          const SizedBox(width: S.md),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                if (title != null) ...[
                  Text(title!,
                      style: AppType.section.copyWith(color: AppColor.onNavy)),
                  const SizedBox(height: S.xs)
                ],
                DefaultTextStyle.merge(
                    style:
                        AppType.secondary.copyWith(color: AppColor.onNavyMuted),
                    child: heading),
                if (metrics.isNotEmpty) const SizedBox(height: S.xs),
                for (final value in metrics)
                  Text(value,
                      style: AppType.section.copyWith(
                          color: AppColor.onNavy,
                          fontFeatures: AppType.tabular)),
              ])),
        ]),
      );
}
