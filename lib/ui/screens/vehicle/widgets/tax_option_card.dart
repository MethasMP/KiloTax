import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/vehicle.dart';

class TaxOptionCard extends StatelessWidget {
  final TaxMethod method;
  final bool isSelected;
  final VoidCallback onSelect;
  final String? titleOverride;
  final String? subtitleOverride;
  final String? badgeOverride;
  final String? metricLabel;

  const TaxOptionCard({
    super.key,
    required this.method,
    required this.isSelected,
    required this.onSelect,
    this.titleOverride,
    this.subtitleOverride,
    this.badgeOverride,
    this.metricLabel,
  });

  @override
  Widget build(BuildContext context) {
    final title = titleOverride ?? method.title;
    final description = subtitleOverride ??
        switch (method) {
          TaxMethod.logbook =>
            'Work trips, odometer readings and vehicle expenses.',
          TaxMethod.centsPerKm =>
            'Work kilometres and trip purposes.\nClaim limit: 5,000 km per car per year.',
          TaxMethod.actualExpenses =>
            'Record expenses and business use for your commercial vehicle.',
        };
    final badge = badgeOverride?.trim();
    final metric = metricLabel?.trim();
    return Semantics(
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: Material(
        color: isSelected ? AppColor.brandTint : AppColor.surface,
        borderRadius: R.cardR,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onSelect();
          },
          borderRadius: R.cardR,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(
              horizontal: S.lg,
              vertical: S.md,
            ),
            decoration: BoxDecoration(
              borderRadius: R.cardR,
              border: Border.all(
                color: isSelected ? AppColor.brand : AppColor.line,
                width: 1.5,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: S.xxs),
                    child: Icon(
                      isSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      size: 22,
                      color: isSelected ? AppColor.brand : AppColor.inkSubtle,
                    ),
                  ),
                ),
                const SizedBox(width: S.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: S.sm,
                        runSpacing: S.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: AppType.cardTitle.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColor.ink,
                            ),
                          ),
                          if (badge != null && badge.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: S.sm,
                                vertical: S.xxs,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColor.brand
                                    : AppColor.brandTint,
                                borderRadius: R.chipR,
                              ),
                              child: Text(
                                badge,
                                style: AppType.eyebrow.copyWith(
                                  color: isSelected
                                      ? Colors.white
                                      : AppColor.brand,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (metric != null && metric.isNotEmpty) ...[
                        const SizedBox(height: S.xs),
                        Text(
                          metric,
                          style: AppType.secondary.copyWith(
                            fontWeight: FontWeight.w600,
                            color:
                                isSelected ? AppColor.brand : AppColor.ink,
                          ),
                        ),
                      ],
                      const SizedBox(height: S.xs),
                      Text(
                        description,
                        style: AppType.secondary.copyWith(
                          color: AppColor.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
