import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../services/audit/forensic_audit_analyzer.dart';
import '../models/home_record_summary.dart';

const homeHeroColor = AppColor.surfaceNavy;

String? _methodDisplayName(TaxMethod? taxMethod) => switch (taxMethod) {
      TaxMethod.logbook => 'Logbook',
      TaxMethod.centsPerKm => 'Cents per km',
      TaxMethod.actualExpenses => 'Actual expenses',
      null => null,
    };

BoxDecoration _style1HeroDecoration() => BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF232329), AppColor.surfaceNavy],
      ),
      borderRadius: R.sheetR,
      border: Border.all(
        color: AppColor.navyLine.withValues(alpha: 0.7),
        width: 1,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1F000000),
          blurRadius: 16,
          offset: Offset(0, 8),
        ),
      ],
    );

class HomeRecordHero extends StatelessWidget {
  final HomeRecordSummary summary;
  final VoidCallback onViewBasis;
  final VoidCallback onLogbook;
  final VoidCallback? onViewSummary;
  final double? totalClaimOverride;
  final double? weeklyTaxBackDeltaAud;
  final ForensicAuditReport? forensicReport;
  final VoidCallback? onAuditShieldTap;
  final bool isCheckingReceipts;
  final bool receiptCheckFailed;
  final VoidCallback? onRetryReceiptCheck;
  final int? currentLogbookWeek;
  final Widget? emptyAction;

  const HomeRecordHero({
    super.key,
    required this.summary,
    required this.onViewBasis,
    required this.onLogbook,
    this.onViewSummary,
    this.totalClaimOverride,
    this.weeklyTaxBackDeltaAud,
    this.forensicReport,
    this.onAuditShieldTap,
    this.isCheckingReceipts = false,
    this.receiptCheckFailed = false,
    this.onRetryReceiptCheck,
    this.currentLogbookWeek,
    this.emptyAction,
  });

  @override
  Widget build(BuildContext context) {
    final hasRecords = summary.report.hasRecords;
    final displayAmount = summary.deduction ?? totalClaimOverride;
    final capDays = AppConstants.statutoryLogbookDays;
    final criticalFlags = forensicReport?.redFlags
            .where((f) => f.severity == AuditRedFlagSeverity.critical)
            .length ??
        0;
    final warningFlags = forensicReport?.redFlags
            .where((f) => f.severity == AuditRedFlagSeverity.warning)
            .length ??
        0;
    final actionableFlags = criticalFlags + warningFlags;
    final isAuditReady = actionableFlags == 0;

    final shieldIcon =
        isAuditReady ? LucideIcons.shieldCheck : LucideIcons.shieldAlert;
    final shieldColor = isAuditReady
        ? AppColor.positiveBright
        : criticalFlags > 0
            ? AppColor.red400
            : AppColor.attention;
    final shieldLabel = isAuditReady
        ? 'ATO Ready'
        : '$actionableFlags ${actionableFlags == 1 ? 'flag' : 'flags'}';

    final deltaAud = weeklyTaxBackDeltaAud ?? 0.0;
    final completedWeeks = summary.hasLogbookStart
        ? (summary.elapsedDays ~/ 7).clamp(0, 12)
        : 0;
    final resolvedWeek = currentLogbookWeek ??
        (summary.hasLogbookStart
            ? ((summary.elapsedDays - 1) ~/ 7 + 1).clamp(1, 12)
            : 1);
    final methodName = _methodDisplayName(summary.report.vehicle?.taxMethod);
    final methodPrefix = methodName == null
        ? 'FY ${summary.report.financialYear}'
        : '$methodName · FY ${summary.report.financialYear}';
    final contextSubtitle = !hasRecords
        ? (summary.report.vehicle == null
            ? 'FY ${summary.report.financialYear} · Add your vehicle to start'
            : '$methodPrefix · No trips yet')
        : '$methodPrefix · ${summary.reviewed.businessPercentage.toStringAsFixed(0)}% work · ${Formatters.distance(summary.reviewed.businessKm)}';

    return Container(
      key: const ValueKey('home-record-summary'),
      padding: const EdgeInsets.symmetric(horizontal: S.lg, vertical: S.md),
      decoration: _style1HeroDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: S.sm,
            runSpacing: S.sm,
            children: [
              Text(
                'ESTIMATED TAX DEDUCTION',
                style: AppType.eyebrow.copyWith(color: AppColor.onNavyMuted),
              ),
              Material(
                color: AppColor.navyRaised,
                shape: RoundedRectangleBorder(
                  borderRadius: R.chipR,
                  side: const BorderSide(color: AppColor.navyLine),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('home-audit-shield-pill'),
                  onTap: onAuditShieldTap == null
                      ? null
                      : () {
                          AppHaptic.light();
                          onAuditShieldTap!();
                        },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 30,
                      minWidth: S.huge,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.sm,
                        vertical: S.xs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            shieldIcon,
                            size: AppIconSize.inline,
                            color: shieldColor,
                          ),
                          const SizedBox(width: S.xs),
                          Flexible(
                            child: Text(
                              shieldLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.eyebrow.copyWith(
                                color: AppColor.onNavy,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.sm),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('home-record-summary-tap'),
              borderRadius: R.controlR,
              onTap: () {
                AppHaptic.light();
                (onViewSummary ?? onViewBasis)();
              },
              child: Padding(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: S.sm,
                      runSpacing: S.xs,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            !hasRecords
                                ? r'$0'
                                : displayAmount == null
                                    ? 'More records needed'
                                    : Formatters.currency(displayAmount),
                            style: (!hasRecords || displayAmount != null
                                    ? AppType.metric
                                    : AppType.titleSmall)
                                .copyWith(
                              color: AppColor.onNavy,
                              fontFeatures: AppType.tabular,
                            ),
                          ),
                        ),
                        if (hasRecords && deltaAud > 0)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColor.positiveBright
                                  .withValues(alpha: 0.14),
                              borderRadius: R.chipR,
                              border: Border.all(
                                color: AppColor.positiveBright
                                    .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: S.sm,
                                vertical: S.xs,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.trendingUp,
                                    size: AppIconSize.inline,
                                    color: AppColor.positiveBright,
                                  ),
                                  const SizedBox(width: S.xs),
                                  Flexible(
                                    child: Text(
                                      '+${Formatters.currency(deltaAud)} this week',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.secondary.copyWith(
                                        color: AppColor.positiveBright,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: AppType.tabular,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: S.xs),
                    Text(
                      contextSubtitle,
                      style: AppType.secondary.copyWith(
                        color: AppColor.onNavyMuted,
                        fontFeatures: AppType.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (summary.isLogbook || summary.isCpk) ...[
            const SizedBox(height: S.sm),
            Material(
              color: AppColor.navyRaised,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: AppColor.navyLine.withValues(alpha: 0.8),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: summary.isLogbook
                  ? InkWell(
                      onTap: () {
                        AppHaptic.light();
                        onLogbook();
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 38),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: S.md,
                            vertical: S.xs + 2,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: S.sm,
                                runSpacing: S.xs,
                                children: [
                                  Text(
                                    '12-WEEK LOGBOOK',
                                    style: AppType.eyebrow
                                        .copyWith(color: AppColor.onNavyMuted),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          summary.hasLogbookStart
                                              ? 'Week $resolvedWeek of 12'
                                              : 'Not started (0/12)',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppType.secondary.copyWith(
                                            color: AppColor.onNavy,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: AppType.tabular,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: S.xs),
                                      const Icon(
                                        LucideIcons.chevronRight,
                                        size: AppIconSize.inline,
                                        color: AppColor.onNavyMuted,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: S.xs + 2),
                              _SegmentedLogbookBar(
                                completedWeeks: completedWeeks,
                                hasStarted: summary.hasLogbookStart,
                                isComplete: summary.elapsedDays >= capDays,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.md,
                        vertical: S.xs + 2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: S.sm,
                            runSpacing: S.xs,
                            children: [
                              Text(
                                'ANNUAL CAP',
                                style: AppType.eyebrow
                                    .copyWith(color: AppColor.onNavyMuted),
                              ),
                              Text(
                                '${Formatters.odometer(summary.reviewed.businessKm.clamp(0, summary.taxRule.centsPerKmMaxKm))} / ${Formatters.odometer(summary.taxRule.centsPerKmMaxKm)} km',
                                style: AppType.secondary.copyWith(
                                  color: AppColor.onNavy,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: AppType.tabular,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: S.sm),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(S.xs),
                            child: LinearProgressIndicator(
                              value: summary.taxRule.centsPerKmMaxKm > 0
                                  ? (summary.reviewed.businessKm /
                                          summary.taxRule.centsPerKmMaxKm)
                                      .clamp(0.0, 1.0)
                                  : 0.0,
                              minHeight: 6,
                              color: AppColor.positiveBright,
                              backgroundColor: AppColor.surfaceNavy,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
          if (isCheckingReceipts) ...[
            const SizedBox(height: S.md),
            const LinearProgressIndicator(
              minHeight: 2,
              color: AppColor.brandBright,
              backgroundColor: AppColor.navyRaised,
            ),
            const SizedBox(height: S.xs),
            Text(
              'Checking receipt files…',
              style: AppType.secondary.copyWith(color: AppColor.onNavyMuted),
            ),
          ] else if (receiptCheckFailed) ...[
            const SizedBox(height: S.md),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: S.md,
              runSpacing: S.xs,
              children: [
                Text(
                  'Receipt files could not be checked',
                  style:
                      AppType.secondary.copyWith(color: AppColor.onNavyMuted),
                ),
                if (onRetryReceiptCheck != null)
                  TextButton(
                    onPressed: onRetryReceiptCheck,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColor.onNavyMuted,
                      minimumSize: const Size(S.huge, S.huge),
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text('Retry receipt check'),
                  ),
              ],
            ),
          ],
          if (emptyAction != null) ...[
            const SizedBox(height: S.lg),
            emptyAction!,
          ],
        ],
      ),
    );
  }
}

class _SegmentedLogbookBar extends StatelessWidget {
  final int completedWeeks;
  final bool hasStarted;
  final bool isComplete;

  const _SegmentedLogbookBar({
    required this.completedWeeks,
    required this.hasStarted,
    required this.isComplete,
  });

  @override
  Widget build(BuildContext context) {
    final activeIndex = hasStarted && !isComplete && completedWeeks < 12
        ? completedWeeks
        : -1;
    return Row(
      children: [
        for (var i = 0; i < 12; i++)
          Expanded(
            child: Container(
              height: 6,
              margin: EdgeInsets.only(right: i < 11 ? S.xs : 0),
              decoration: BoxDecoration(
                color: i < completedWeeks || isComplete
                    ? AppColor.positiveBright
                    : i == activeIndex
                        ? AppColor.brandBright
                        : AppColor.onNavy.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(S.xs),
              ),
            ),
          ),
      ],
    );
  }
}
