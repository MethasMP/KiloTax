import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/ocr/australian_business_register_service.dart';
import '../../../../services/ocr/receipt_pre_db_validator.dart';

/// Displays ATO 5-point substantiation readiness, missing item chips,
/// $82.50 / $1,000 tax-invoice thresholds, and live ABR GST status.
class AtoSubstantiationCard extends StatelessWidget {
  final AtoSubstantiationReport report;
  final double amount;
  final String? abn;
  final AbrEntityRecord? abrRecord;
  final bool isAbrLookupPending;

  const AtoSubstantiationCard({
    super.key,
    required this.report,
    required this.amount,
    this.abn,
    this.abrRecord,
    this.isAbrLookupPending = false,
  });

  @override
  Widget build(BuildContext context) {
    final clampedScore = report.score.clamp(0, 5);
    final isAuditReady = report.isAuditReady;
    final abnDigits = (abn ?? abrRecord?.abn ?? '').replaceAll(RegExp(r'\D'), '');
    final isAbnMissingOrUnverified =
        abnDigits.length != 11 || (abrRecord != null && !abrRecord!.isVerified);

    final showTaxInvoiceWarning = amount > 82.50 && isAbnMissingOrUnverified;
    final showBuyerAbnReminder = amount >= 1000.0;
    final abrBadge = _resolveAbrBadge();

    final meterColor = isAuditReady
        ? AppColor.positive
        : clampedScore >= 3
            ? AppColor.attention
            : AppColor.critical;

    return Container(
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(
          color: isAuditReady ? AppColor.positiveTintStrong : AppColor.line,
        ),
        boxShadow: AppElevation.card,
      ),
      padding: const EdgeInsets.all(S.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                isAuditReady ? LucideIcons.shieldCheck : LucideIcons.shieldAlert,
                size: 18,
                color: meterColor,
              ),
              const SizedBox(width: S.sm),
              Expanded(
                child: Text(
                  isAuditReady ? 'ATO Audit Ready' : 'ATO Substantiation',
                  style: AppType.cardTitle,
                ),
              ),
              Container(
                key: const ValueKey('ato-substantiation-score'),
                padding: const EdgeInsets.symmetric(
                  horizontal: S.sm,
                  vertical: S.xs,
                ),
                decoration: BoxDecoration(
                  color: isAuditReady
                      ? AppColor.positiveTint
                      : clampedScore >= 3
                          ? AppColor.attentionTint
                          : AppColor.criticalTint,
                  borderRadius: R.chipR,
                ),
                child: Text(
                  '$clampedScore/5 Audit Ready',
                  style: AppType.eyebrow.copyWith(
                    color: isAuditReady
                        ? AppColor.positiveInk
                        : clampedScore >= 3
                            ? AppColor.attentionInk
                            : AppColor.criticalInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.md),
          Row(
            children: List.generate(5, (index) {
              final filled = index < clampedScore;
              return Expanded(
                child: Container(
                  height: 6,
                  margin: EdgeInsets.only(right: index < 4 ? S.xs : 0),
                  decoration: BoxDecoration(
                    color: filled ? meterColor : AppColor.surfaceSunken,
                    borderRadius: R.chipR,
                  ),
                ),
              );
            }),
          ),
          if (abrBadge != null ||
              showTaxInvoiceWarning ||
              showBuyerAbnReminder) ...[
            const SizedBox(height: S.md),
            Wrap(
              spacing: S.sm,
              runSpacing: S.sm,
              children: [
                if (abrBadge != null) abrBadge,
                if (showTaxInvoiceWarning)
                  const _StatusPill(
                    icon: LucideIcons.triangleAlert,
                    label: r'$82.50+ Tax Invoice: ABN required',
                    backgroundColor: AppColor.attentionTint,
                    foregroundColor: AppColor.attentionInk,
                  ),
                if (showBuyerAbnReminder)
                  const _StatusPill(
                    icon: LucideIcons.fileCheck2,
                    label: r'$1,000+ Invoice: Buyer ABN required',
                    backgroundColor: AppColor.brandTint,
                    foregroundColor: AppColor.brand,
                  ),
              ],
            ),
          ],
          if (report.missingItems.isNotEmpty) ...[
            const SizedBox(height: S.md),
            Text(
              'Missing for 5/5 substantiation',
              style: AppType.eyebrow,
            ),
            const SizedBox(height: S.sm),
            Wrap(
              key: const ValueKey('ato-missing-items'),
              spacing: S.sm,
              runSpacing: S.xs,
              children: [
                for (final item in report.missingItems)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: S.sm,
                      vertical: S.xs,
                    ),
                    decoration: BoxDecoration(
                      color: AppColor.surfaceMuted,
                      borderRadius: R.chipR,
                      border: Border.all(color: AppColor.hairline),
                    ),
                    child: Text(
                      item,
                      style: AppType.secondary.copyWith(color: AppColor.ink),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget? _resolveAbrBadge() {
    if (isAbrLookupPending) {
      return const _StatusPill(
        icon: LucideIcons.clock,
        label: 'ABR Check Pending',
        backgroundColor: AppColor.surfaceMuted,
        foregroundColor: AppColor.inkMuted,
      );
    }
    final record = abrRecord;
    if (record == null) return null;

    if (!record.isVerified) {
      return const _StatusPill(
        icon: LucideIcons.circleX,
        label: 'ABN Invalid',
        backgroundColor: AppColor.criticalTint,
        foregroundColor: AppColor.criticalInk,
      );
    }
    if (record.isGstRegistered == true) {
      return const _StatusPill(
        icon: LucideIcons.badgeCheck,
        label: 'ABR Verified · GST Registered',
        backgroundColor: AppColor.positiveTint,
        foregroundColor: AppColor.positiveInk,
      );
    }
    if (record.isGstRegistered == false) {
      return const _StatusPill(
        icon: LucideIcons.circleAlert,
        label: 'ABR Active · NOT GST Registered',
        backgroundColor: AppColor.attentionTint,
        foregroundColor: AppColor.attentionInk,
      );
    }
    return const _StatusPill(
      icon: LucideIcons.clock,
      label: 'ABR Check Pending',
      backgroundColor: AppColor.surfaceMuted,
      foregroundColor: AppColor.inkMuted,
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  const _StatusPill({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.sm, vertical: S.xs),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: R.chipR,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: S.xs),
          Flexible(
            child: Text(
              label,
              style: AppType.secondary.copyWith(
                color: foregroundColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
