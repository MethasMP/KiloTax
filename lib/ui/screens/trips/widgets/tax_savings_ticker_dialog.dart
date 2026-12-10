import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../widgets/tactile_primary_button.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../state/app_state.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';

/// SIGNATURE KILLER INTERACTION:
/// Tax Savings Ticker Dialog providing immediate positive emotional reinforcement
/// showing the exact dollar value gained towards tax deductions.
class TaxSavingsTickerDialog extends StatelessWidget {
  final double tripDistanceKm;
  final double incrementalClaim;
  final double totalFyClaim;
  final bool isLogbook;
  final bool bulkyToolsCarried;
  final String tipText;
  final VoidCallback? onDismiss;

  const TaxSavingsTickerDialog({
    super.key,
    required this.tripDistanceKm,
    required this.incrementalClaim,
    required this.totalFyClaim,
    required this.isLogbook,
    this.bulkyToolsCarried = false,
    required this.tipText,
    this.onDismiss,
  });

  static Future<void> show(
    BuildContext context, {
    required double tripDistanceKm,
    required AppState appState,
    bool bulkyToolsCarried = false,
  }) {
    final vehicle = appState.primaryVehicle;
    final isLogbook = vehicle?.taxMethod == TaxMethod.logbook;
    final rate = appState.activeTaxRule.centsPerKmRate;
    final summary = appState.taxSummary;

    double incremental;
    if (isLogbook) {
      final currentRunning = summary.totalRunningExpenses;
      final newTotalKm = summary.totalKm + tripDistanceKm;
      final newBusinessKm = summary.businessKm + tripDistanceKm;
      final newPct =
          (newBusinessKm / (newTotalKm > 0 ? newTotalKm : 1.0)) * 100.0;
      final newClaim =
          (currentRunning * (newPct / 100.0)) + summary.totalDirectDeductions;
      incremental = (newClaim - summary.logbookClaim).clamp(0.0, 9999.0);
      if (incremental <= 0.0) {
        incremental = tripDistanceKm * rate;
      }
    } else {
      final remainingKm =
          (appState.activeTaxRule.centsPerKmMaxKm - summary.businessKm)
              .clamp(0.0, appState.activeTaxRule.centsPerKmMaxKm);
      final eligibleDist =
          tripDistanceKm > remainingKm ? remainingKm : tripDistanceKm;
      incremental = eligibleDist * rate;
    }

    final totalClaim =
        isLogbook ? summary.logbookClaim : summary.centsPerKmClaim;

    String smartTip;
    if (bulkyToolsCarried) {
      smartTip =
          'Bulky tools exemption claimed (ITAA 1997 s 8-1). Home-to-work trip validated for ATO.';
    } else if (!isLogbook && summary.businessKm + tripDistanceKm >= 4500) {
      smartTip =
          'You are nearing the 5,000 km statutory CPK cap. Consider switching to Logbook for unlimited claims.';
    } else if (isLogbook && summary.taxSavingsDiff > 200) {
      smartTip =
          'Logbook is currently saving you ${Formatters.currency(summary.taxSavingsDiff)} more than Cents-per-km.';
    } else {
      smartTip =
          'Contemporaneous drive entry secured in your encrypted audit ledger.';
    }

    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => TaxSavingsTickerDialog(
        tripDistanceKm: tripDistanceKm,
        incrementalClaim: incremental,
        totalFyClaim: totalClaim + incremental,
        isLogbook: isLogbook,
        bulkyToolsCarried: bulkyToolsCarried,
        tipText: smartTip,
        onDismiss: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(
                    color: AppColor.positiveTint,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(LucideIcons.check,
                      color: AppColor.positive, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TRIP RECORDED',
                        style: AppType.eyebrow.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColor.positive,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        '${tripDistanceKm.toStringAsFixed(1)} km Work Drive',
                        style: AppType.cardTitle.copyWith(
                          fontWeight: FontWeight.w900,
                          color: AppColor.surfaceNavy,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColor.surfaceNavy, AppColor.navyRaised],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: AppColor.surfaceNavy.withValues(alpha: 0.15),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Estimated Tax Deduction Added',
                        style: AppType.navLabel.copyWith(
                          color: AppColor.line,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColor.positive.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'ATO ITEM D1',
                          style: AppType.eyebrow.copyWith(
                            color: Colors.greenAccent,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '+${Formatters.currency(incrementalClaim)}',
                        style: AppType.metric.copyWith(
                          color: Colors.greenAccent,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'AUD',
                        style: AppType.secondary.copyWith(
                          color: AppColor.line,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(color: AppColor.navyLine, height: 1),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'FY26 Total Claim to Date',
                        style: AppType.secondary.copyWith(
                          color: AppColor.line,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        Formatters.currency(totalFyClaim),
                        style: AppType.bodyStrong.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColor.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColor.line),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(LucideIcons.lightbulb,
                      size: 16, color: AppColor.surfaceNavy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tipText,
                      style: AppType.navLabel.copyWith(
                        color: AppColor.ink,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            TactilePrimaryButton(
              label: 'Done',
              height: 48,
              baseColor: AppColor.surfaceNavy,
              onPressed: onDismiss ?? () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
