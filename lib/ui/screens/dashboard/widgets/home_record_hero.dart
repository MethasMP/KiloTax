import '../../../../services/vehicle/vehicle_classification_engine.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/layout/app_text_scale.dart';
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
  final Widget? emptyAction, trackingStatus;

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
    this.trackingStatus,
  });

  @override
  Widget build(BuildContext context) {
    final hasRecords = summary.report.hasRecords;
    final vehicle = summary.report.vehicle;
    final canIllustrate = summary.taxRule.isVerified &&
        VehicleClassificationEngine.canIllustrateCarMethods(vehicle);
    final displayAmount =
        canIllustrate ? summary.deduction ?? totalClaimOverride : null;
    final criticalFlags = forensicReport?.redFlags
            .where((f) => f.severity == AuditRedFlagSeverity.critical)
            .length ??
        0;
    final warningFlags = forensicReport?.redFlags
            .where((f) => f.severity == AuditRedFlagSeverity.warning)
            .length ??
        0;
    final actionableFlags = criticalFlags + warningFlags;
    final isAuditReady = actionableFlags == 0 &&
        (vehicle == null ||
            VehicleClassificationEngine.canIssueCarClaim(vehicle));

    final shieldIcon =
        isAuditReady ? LucideIcons.shieldCheck : LucideIcons.shieldAlert;
    final shieldColor = isAuditReady
        ? AppColor.positiveTintStrong
        : criticalFlags > 0
            ? AppColor.red400
            : AppColor.brandTintStrong;
    final shieldLabel = vehicle != null &&
            !VehicleClassificationEngine.canIssueCarClaim(vehicle)
        ? 'Check vehicle capacity'
        : isAuditReady
            ? 'Checks clear'
            : '$actionableFlags ${actionableFlags == 1 ? 'alert' : 'alerts'}';

    final deltaAud = canIllustrate ? weeklyTaxBackDeltaAud ?? 0.0 : 0.0;
    final methodName = vehicle != null &&
            !VehicleClassificationEngine.canIssueCarClaim(vehicle)
        ? "Tax method not confirmed"
        : _methodDisplayName(vehicle?.taxMethod);
    final methodPrefix = methodName == null
        ? 'FY ${summary.report.financialYear}'
        : '$methodName · FY ${summary.report.financialYear}';
    final maxKm = summary.taxRule.centsPerKmMaxKm;
    final km = summary.reviewed.businessKm;
    final hasVehicle = summary.report.vehicle != null;
    final showCap = canIllustrate && summary.isCpk && hasRecords && maxKm > 0;

    return Column(
      key: const ValueKey('home-record-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: homeHeroColor,
          borderRadius: R.sheetR,
          clipBehavior: Clip.antiAlias,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              key: const ValueKey('home-record-summary-tap'),
              onTap: hasVehicle
                  ? () {
                      AppHaptic.light();
                      (onViewSummary ?? onViewBasis)();
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(S.xl, S.sm, S.xl, S.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: S.huge),
                        child: Wrap(
                            spacing: S.sm,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                  canIllustrate || vehicle == null
                                      ? 'ESTIMATED TAX DEDUCTION'
                                      : 'RECORDS',
                                  style: AppType.eyebrow
                                      .copyWith(color: AppColor.onNavyMuted)),
                              if (hasRecords && onAuditShieldTap != null)
                                TextButton.icon(
                                    key: const ValueKey(
                                        'home-audit-shield-pill'),
                                    style: TextButton.styleFrom(
                                        foregroundColor: shieldColor,
                                        padding: EdgeInsets.zero,
                                        minimumSize:
                                            const Size(S.huge, S.huge)),
                                    onPressed: () {
                                      AppHaptic.light();
                                      onAuditShieldTap!();
                                    },
                                    icon: Icon(shieldIcon,
                                        size: AppIconSize.inline,
                                        color: shieldColor),
                                    label: Text(shieldLabel,
                                        style: AppType.secondary
                                            .copyWith(color: shieldColor)))
                              else if (hasVehicle)
                                const Icon(LucideIcons.arrowUpRight,
                                    color: AppColor.onNavy, size: 18),
                            ])),
                    Row(children: [
                      Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if ((!canIllustrate && vehicle != null) ||
                              (hasRecords && displayAmount == null))
                            Text(
                                canIllustrate
                                    ? 'More records needed'
                                    : 'Records',
                                style: AppType.section
                                    .copyWith(color: AppColor.onNavy))
                          else
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                    hasRecords
                                        ? Formatters.currency(displayAmount!)
                                        : r'$0',
                                    style: AppType.metricHero
                                        .copyWith(color: AppColor.onNavy))),
                          const SizedBox(height: S.sm),
                          Text(methodPrefix,
                              style: AppType.secondary
                                  .copyWith(color: AppColor.onNavyMuted)),
                        ],
                      )),
                      if (!AppTextScale.isAccessibility(context)) ...[
                        const SizedBox(width: S.sm),
                        const CustomPaint(
                            size: Size(76, 72), painter: _RouteMark()),
                      ],
                    ]),
                    if (summary.isEstimatedBenchmark) ...[
                      const SizedBox(height: S.sm),
                      Text('Based on estimated ute running costs',
                          style: AppType.secondary
                              .copyWith(color: AppColor.onNavyMuted)),
                    ],
                    if (hasRecords) ...[
                      const SizedBox(height: S.lg),
                      const Divider(height: 1, color: AppColor.navyLine),
                      const SizedBox(height: S.md),
                      SizedBox(
                          width: double.infinity,
                          child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: S.md,
                              runSpacing: S.xs,
                              children: [
                                Text('${Formatters.distance(km)} for work',
                                    style: AppType.secondary.copyWith(
                                        color: AppColor.onNavy,
                                        fontFeatures: AppType.tabular)),
                                Text(
                                    showCap
                                        ? '${Formatters.odometer(maxKm)} km annual cap'
                                        : '${summary.reviewed.businessPercentage.toStringAsFixed(0)}% work use',
                                    style: AppType.secondary
                                        .copyWith(color: AppColor.onNavyMuted)),
                              ])),
                      if (showCap) ...[
                        const SizedBox(height: S.xs),
                        LinearProgressIndicator(
                            value: (km / maxKm).clamp(0.0, 1.0),
                            minHeight: 6,
                            borderRadius: R.chipR,
                            color: AppColor.brandBright,
                            backgroundColor: AppColor.navyLine),
                      ],
                      if (deltaAud > 0) ...[
                        const SizedBox(height: S.md),
                        Text(
                            'Est. tax back over 7 days · ${Formatters.currency(deltaAud)}',
                            style: AppType.secondary
                                .copyWith(color: AppColor.positiveTintStrong)),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            if (trackingStatus != null) trackingStatus!,
          ]),
        ),
        if (!hasRecords && (!summary.isLogbook || summary.hasLogbookStart)) ...[
          const SizedBox(height: S.xxl),
          Text(
              hasVehicle
                  ? 'Log your first trip'
                  : 'Which vehicle do you drive?',
              style: AppType.title),
          const SizedBox(height: S.sm),
          Text(
              hasVehicle
                  ? 'Your work kilometres will appear here as you log trips.'
                  : 'Add your vehicle to start logging trips and estimating your deduction.',
              style: AppType.body.copyWith(color: AppColor.inkSubtle)),
        ],
        if (isCheckingReceipts) ...[
          const SizedBox(height: S.md),
          const LinearProgressIndicator(
            minHeight: 2,
            color: AppColor.brand,
            backgroundColor: AppColor.surfaceSunken,
          ),
          const SizedBox(height: S.xs),
          Text(
            'Checking receipt files…',
            style: AppType.secondary.copyWith(color: AppColor.inkMuted),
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
                style: AppType.secondary.copyWith(color: AppColor.inkMuted),
              ),
              if (onRetryReceiptCheck != null)
                TextButton(
                  onPressed: onRetryReceiptCheck,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColor.brand,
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
    );
  }
}

/// Decorative route drawn in a fixed space outside the balance text.
class _RouteMark extends CustomPainter {
  const _RouteMark();
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = -3; i <= 3; i++) {
      final offset = i * 8.0;
      canvas.drawPath(
          Path()
            ..moveTo(0, 45 + offset)
            ..cubicTo(24, 65 + offset, 54, 6 + offset, 76, 27 + offset),
          line
            ..color = AppColor.navyLine
            ..strokeWidth = 1);
    }
    const start = Offset(10, 56);
    const end = Offset(66, 15);
    canvas.drawPath(
        Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(18, 30, 57, 61, 39, 37)
          ..cubicTo(24, 17, 55, 30, end.dx, end.dy),
        line
          ..color = AppColor.brandBright
          ..strokeWidth = 3.5);
    canvas.drawCircle(start, 4, Paint()..color = AppColor.onNavy);
    canvas.drawCircle(
        end, 10, Paint()..color = AppColor.brandBright.withValues(alpha: 0.24));
    canvas.drawCircle(end, 6, Paint()..color = AppColor.brandBright);
    canvas.drawCircle(end, 2.5, Paint()..color = AppColor.onNavy);
  }

  @override
  bool shouldRepaint(_RouteMark oldDelegate) => false;
}
