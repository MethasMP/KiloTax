import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/layout/app_text_scale.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../services/audit/forensic_audit_analyzer.dart';
import '../../../../services/engine/evidence_review_service.dart';
import '../../../../services/engine/tax_calculator_service.dart';
import '../../../../services/tax/trip_tax_back_service.dart';
import '../../../../state/app_state.dart';
import '../../home/widgets/quick_capture_bottom_sheet.dart';
import '../../trips/trip_detail_screen.dart';

/// Money-first recent trip feed showing per-trip AUD tax-back and vector ATO
/// verification status.
class HomeRecentActivity extends StatelessWidget {
  static const BorderRadius _ledgerRadius = BorderRadius.all(
    Radius.circular(20),
  );

  final AppState appState;
  final VoidCallback? onViewAll;
  final VoidCallback? onLogDrive;
  final ForensicAuditReport? forensicReport;
  final double marginalTaxRate;
  final int maxTrips;

  const HomeRecentActivity({
    super.key,
    required this.appState,
    this.onViewAll,
    this.onLogDrive,
    this.forensicReport,
    this.marginalTaxRate = 0.325,
    this.maxTrips = 3,
  });

  String _place(String? value, String fallback) =>
      value == null || value.trim().isEmpty
          ? fallback
          : value.split(',').first.trim();

  @override
  Widget build(BuildContext context) {
    final review = appState.evidenceReview;
    final trips = review.trips.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final isLogbook = appState.primaryVehicle?.taxMethod == TaxMethod.logbook;
    final taxSummary = TaxCalculatorService.evaluateSummary(
      trips: review.trips,
      expenses: review.expenses,
      taxRule: appState.activeTaxRule,
    );

    final reviewFlaggedIds = review.items
        .whereType<TripReviewItem>()
        .map((item) => item.tripId)
        .toSet();
    final auditFlaggedIds = forensicReport?.redFlags
            .where((flag) => flag.severity != AuditRedFlagSeverity.advisory)
            .expand((flag) => flag.affectedTripIds)
            .toSet() ??
        const <String>{};
    final flaggedTripIds = {...reviewFlaggedIds, ...auditFlaggedIds};

    final visibleTrips = trips.take(maxTrips).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Recent trips', style: AppType.section),
            ),
            if (onViewAll != null && trips.isNotEmpty)
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.brand,
                  minimumSize: const Size(S.huge, S.huge),
                ),
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: S.xs),
        if (trips.isEmpty)
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColor.surface,
              borderRadius: _ledgerRadius,
              border: Border.all(color: AppColor.hairline),
              boxShadow: AppElevation.card,
            ),
            child: Padding(
              padding: S.cardPad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Log your first trip to see it here.',
                    style: AppType.body.copyWith(color: AppColor.inkMuted),
                  ),
                  const SizedBox(height: S.md),
                  OutlinedButton(
                    onPressed: onLogDrive ??
                        () => QuickCaptureBottomSheet.showTripCaptureModeSheet(
                              context,
                              appState,
                            ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(S.huge, S.huge),
                    ),
                    child: const Text('Add a trip'),
                  ),
                ],
              ),
            ),
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColor.surface,
              borderRadius: _ledgerRadius,
              border: Border.all(color: AppColor.hairline),
              boxShadow: AppElevation.card,
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: _ledgerRadius,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < visibleTrips.length; i++) ...[
                    if (i > 0)
                      const Divider(
                        height: 1,
                        thickness: 1,
                        indent: S.lg,
                        endIndent: S.lg,
                        color: AppColor.hairline,
                      ),
                    _buildTripRow(
                      context: context,
                      trip: visibleTrips[i],
                      isLogbook: isLogbook,
                      businessPct: taxSummary.businessPercentage,
                      annualRunningCostsAud: taxSummary.totalRunningExpenses,
                      annualTotalKm: taxSummary.totalKm,
                      isFlagged: flaggedTripIds.contains(visibleTrips[i].id),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTripRow({
    required BuildContext context,
    required Trip trip,
    required bool isLogbook,
    required double businessPct,
    required double annualRunningCostsAud,
    required double annualTotalKm,
    required bool isFlagged,
  }) {
    final isBusiness = trip.classification == TripClassification.business;
    final isPersonal = trip.classification == TripClassification.personal;
    final isUnclassified =
        trip.classification == TripClassification.unclassified;
    final dest = _place(
      trip.destinationAddress,
      trip.purpose.trim().isEmpty ? 'Trip' : trip.purpose.trim(),
    );

    final estimate = TripTaxBackService.estimateTrip(
      trip: trip,
      useLogbookMethod: isLogbook,
      logbookBusinessPct: businessPct,
      annualRunningCostsAud: annualRunningCostsAud,
      annualTotalKm: annualTotalKm,
      marginalTaxRate: marginalTaxRate,
    );
    final hasTaxBack = estimate.estimatedTaxRefundAud > 0;
    final amountText = hasTaxBack
        ? '+${Formatters.currency(estimate.estimatedTaxRefundAud)}'
        : Formatters.currency(0);
    final amountColor = hasTaxBack ? AppColor.positive : AppColor.inkSubtle;
    final isLargeText = AppTextScale.isAccessibility(context);

    final amountWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: isLargeText ? Alignment.centerLeft : Alignment.centerRight,
      child: Column(
          crossAxisAlignment:
              isLargeText ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [
            Text(amountText,
                style: AppType.cardNumeric.copyWith(color: amountColor)),
            if (hasTaxBack) const Text('Est. tax back', style: AppType.eyebrow),
          ]),
    );

    return InkWell(
      onTap: () {
        AppHaptic.light();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TripDetailScreen(trip: trip, appState: appState),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: S.lg,
            vertical: S.md,
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isFlagged
                        ? AppColor.attentionTintSoft
                        : AppColor.surfaceMuted,
                    borderRadius: R.controlR,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    isBusiness ? LucideIcons.route : LucideIcons.carFront,
                    size: AppIconSize.control,
                    color: isFlagged
                        ? AppColor.attentionStrong
                        : AppColor.inkMuted,
                  ),
                ),
                const SizedBox(width: S.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        dest,
                        style: AppType.cardTitle,
                        maxLines: isLargeText ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: S.xs),
                      Wrap(
                        spacing: S.sm,
                        runSpacing: S.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${trip.distanceKm.toStringAsFixed(1)} km · ${Formatters.date(trip.date)}',
                            style: AppType.secondary.copyWith(
                              fontFeatures: AppType.tabular,
                            ),
                          ),
                          if (isFlagged && !isUnclassified)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.circleAlert,
                                  size: AppIconSize.inline,
                                  color: AppColor.attentionStrong,
                                ),
                                const SizedBox(width: S.xs),
                                Flexible(
                                  child: Text(
                                    'Needs review',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppType.eyebrow.copyWith(
                                      color: AppColor.attentionInk,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else if (isBusiness)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.shieldCheck,
                                  size: AppIconSize.inline,
                                  color: AppColor.positive,
                                ),
                                const SizedBox(width: S.xs),
                                Flexible(
                                  child: Text(
                                    'Verified',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppType.eyebrow.copyWith(
                                      color: AppColor.positiveInk,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              isPersonal ? 'Personal' : 'Work or personal?',
                              style: AppType.eyebrow.copyWith(
                                color: AppColor.inkSubtle,
                              ),
                            ),
                          if (trip.linkedExpenseIds.isNotEmpty)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: AppColor.surfaceMuted,
                                borderRadius: R.chipR,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: S.sm,
                                  vertical: S.xxs,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      LucideIcons.paperclip,
                                      size: 12,
                                      color: AppColor.inkSubtle,
                                    ),
                                    const SizedBox(width: S.xs),
                                    Flexible(
                                      child: Text(
                                        trip.linkedExpenseIds.length == 1
                                            ? 'Receipt'
                                            : '${trip.linkedExpenseIds.length} receipts',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppType.eyebrow.copyWith(
                                          color: AppColor.inkMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (isLargeText && !isUnclassified) ...[
                        const SizedBox(height: S.xs),
                        amountWidget,
                      ],
                    ],
                  ),
                ),
                if (!isLargeText && !isUnclassified) ...[
                  const SizedBox(width: S.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: amountWidget,
                  ),
                ],
              ],
            ),
            if (isUnclassified) ...[
              const SizedBox(height: S.sm),
              _InlineQuickSortButtons(
                onMarkWork: () {
                  AppHaptic.commit();
                  final defaultPurpose = trip.purpose.trim().isNotEmpty
                      ? trip.purpose.trim()
                      : ((trip.destinationAddress ?? '').trim().isNotEmpty
                          ? trip.destinationAddress!.trim()
                          : 'Work trip');
                  appState.updateTrip(
                    trip.copyWith(
                      classification: TripClassification.business,
                      purpose: defaultPurpose,
                    ),
                  );
                },
                onMarkPersonal: () {
                  AppHaptic.select();
                  appState.updateTrip(
                    trip.copyWith(
                      classification: TripClassification.personal,
                      purpose: trip.purpose.trim().isEmpty
                          ? 'Personal'
                          : trip.purpose.trim(),
                    ),
                  );
                },
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _InlineQuickSortButtons extends StatelessWidget {
  final VoidCallback onMarkWork;
  final VoidCallback onMarkPersonal;

  const _InlineQuickSortButtons({
    required this.onMarkWork,
    required this.onMarkPersonal,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: S.sm,
      runSpacing: S.xs,
      children: [
        FilledButton.tonal(
          onPressed: onMarkWork,
          style: FilledButton.styleFrom(
            backgroundColor: AppColor.brandTint,
            foregroundColor: AppColor.brand,
            minimumSize: const Size(S.huge, S.huge),
            padding: const EdgeInsets.symmetric(horizontal: S.md),
            textStyle: AppType.bodyStrong.copyWith(fontFamily: 'Inter'),
          ),
          child: const Text('Work'),
        ),
        OutlinedButton(
          onPressed: onMarkPersonal,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColor.inkMuted,
            side: const BorderSide(color: AppColor.line),
            minimumSize: const Size(S.huge, S.huge),
            padding: const EdgeInsets.symmetric(horizontal: S.md),
            textStyle: AppType.bodyStrong.copyWith(fontFamily: 'Inter'),
          ),
          child: const Text('Personal'),
        ),
      ],
    );
  }
}
