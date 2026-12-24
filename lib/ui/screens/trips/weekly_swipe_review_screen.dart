import 'dart:async';
import 'package:flutter/material.dart';

import '../../../core/layout/app_text_scale.dart';
import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/trip.dart';
import '../../../services/evidence/passive_trip_ingestion_service.dart';
import '../../widgets/layout/adaptive_action_page.dart';

/// 60-Second Friday Swipe Review screen for passively ingested toll & job
/// invoice trip candidates.
///
/// Designed for ute-ergonomic, light-mode-first, high-contrast review:
/// - Supports swipe gestures (right = Business, left = Personal)
/// - Provides explicit 52dp+ bottom action buttons ("Business", "Personal", "Skip")
/// - Clearly labels every card as inferred passive evidence ("Inferred from Linkt", etc.)
class WeeklySwipeReviewScreen extends StatefulWidget {
  final List<PassiveTripCandidate> candidates;
  final FutureOr<void> Function(
    PassiveTripCandidate candidate,
    TripClassification classification,
  ) onApprove;
  final void Function(PassiveTripCandidate candidate) onDismiss;
  final String title;
  final bool showCarEstimate;

  const WeeklySwipeReviewScreen({
    super.key,
    required this.candidates,
    required this.onApprove,
    required this.onDismiss,
    this.title = 'Weekly Swipe Review',
    this.showCarEstimate = false,
  });

  @override
  State<WeeklySwipeReviewScreen> createState() =>
      _WeeklySwipeReviewScreenState();
}

class _WeeklySwipeReviewScreenState extends State<WeeklySwipeReviewScreen> {
  late List<PassiveTripCandidate> _queue;
  int _initialCount = 0;
  int _approvedCount = 0;
  int _skippedCount = 0;
  double _approvedTaxBackAud = 0.0;

  @override
  void initState() {
    super.initState();
    _syncQueue(resetCounters: true);
  }

  @override
  void didUpdateWidget(covariant WeeklySwipeReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.candidates != widget.candidates) {
      _syncQueue(resetCounters: false);
    }
  }

  void _syncQueue({required bool resetCounters}) {
    final pending = widget.candidates
        .where((c) => c.status == PassiveCandidateStatus.pendingReview)
        .toList();
    _queue = pending;
    if (resetCounters) {
      _initialCount = pending.length;
      _approvedCount = 0;
      _skippedCount = 0;
      _approvedTaxBackAud = 0.0;
    }
  }

  bool _saving = false;
  Future<void> _handleApprove(
    PassiveTripCandidate candidate,
    TripClassification classification,
  ) async {
    if (_saving) return;
    _saving = true;
    try {
      await widget.onApprove(candidate, classification);
    } catch (_) {
      return;
    } finally {
      _saving = false;
    }
    if (!mounted) return;
    setState(() {
      _queue.removeWhere((item) => item.id == candidate.id);
      _approvedCount++;
      if (widget.showCarEstimate &&
          classification == TripClassification.business) {
        _approvedTaxBackAud += candidate.estimatedTaxBackAud;
      }
    });
  }

  void _handleDismiss(PassiveTripCandidate candidate) {
    setState(() {
      _queue.removeWhere((item) => item.id == candidate.id);
      _skippedCount++;
    });
    widget.onDismiss(candidate);
  }

  @override
  Widget build(BuildContext context) {
    final autoApprovedCount = widget.candidates
        .where((c) => c.status == PassiveCandidateStatus.autoApproved)
        .length;
    final current = _queue.isEmpty ? null : _queue.first;

    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: current == null,
      appBar: AppBar(
        backgroundColor: AppColor.canvas,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.title, style: AppType.section),
        actions: [
          if (_queue.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: S.lg),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.md,
                    vertical: S.xs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceMuted,
                    borderRadius: R.chipR,
                    border: Border.all(color: AppColor.line),
                  ),
                  child: Text(
                    '${_queue.length} left',
                    style: AppType.eyebrow.copyWith(color: AppColor.ink),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomAction: current == null ? null : _buildActionBar(context, current),
      bodyBuilder: (context, budget) => current == null
          ? _buildCompletedState(
              autoApprovedCount: autoApprovedCount,
              budget: budget,
            )
          : _buildReviewBody(
              current: current,
              autoApprovedCount: autoApprovedCount,
              budget: budget,
            ),
    );
  }

  Widget _buildReviewBody({
    required PassiveTripCandidate current,
    required int autoApprovedCount,
    required ViewportBudget budget,
  }) {
    final total = _initialCount > 0 ? _initialCount : _queue.length;
    final reviewed = (total - _queue.length).clamp(0, total);
    final progress = total > 0 ? reviewed / total : 0.0;
    final horizontalPad = budget.isNarrow ? S.lg : S.xl;
    final sectionGap = budget.isCompact ? S.md : S.lg;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPad,
        S.sm,
        horizontalPad,
        sectionGap,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'SWIPE RIGHT FOR BUSINESS • LEFT FOR PERSONAL',
            style: AppType.eyebrow.copyWith(color: AppColor.inkSubtle),
          ),
          const SizedBox(height: S.sm),
          ClipRRect(
            borderRadius: R.chipR,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColor.surfaceSunken,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(AppColor.positive),
            ),
          ),
          if (autoApprovedCount > 0) ...[
            const SizedBox(height: S.sm),
            Text(
              '$autoApprovedCount high-confidence trip${autoApprovedCount == 1 ? '' : 's'} already auto-approved',
              style: AppType.secondary.copyWith(color: AppColor.positiveInk),
            ),
          ],
          SizedBox(height: sectionGap),
          Dismissible(
            key: ValueKey('passive_swipe_card_${current.id}'),
            direction: DismissDirection.horizontal,
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                await _handleApprove(current, TripClassification.business);
              } else {
                await _handleApprove(current, TripClassification.personal);
              }
              return false;
            },
            background: _buildSwipeBackdrop(
              alignment: Alignment.centerLeft,
              color: AppColor.positiveTint,
              borderColor: AppColor.positive,
              icon: Icons.work_outline_rounded,
              iconColor: AppColor.positiveStrong,
              label: 'Business',
            ),
            secondaryBackground: _buildSwipeBackdrop(
              alignment: Alignment.centerRight,
              color: AppColor.attentionTint,
              borderColor: AppColor.attention,
              icon: Icons.person_outline_rounded,
              iconColor: AppColor.attentionInk,
              label: 'Personal',
            ),
            child: _CandidateReviewCard(
              candidate: current,
              budget: budget,
              showCarEstimate: widget.showCarEstimate,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSwipeBackdrop({
    required Alignment alignment,
    required Color color,
    required Color borderColor,
    required IconData icon,
    required Color iconColor,
    required String label,
  }) {
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: R.cardR,
        border: Border.all(color: borderColor, width: 1.5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: S.xxl),
      alignment: alignment,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLeft) ...[
            Icon(icon, color: iconColor, size: 28),
            const SizedBox(width: S.sm),
          ],
          Text(
            label,
            style: AppType.cardTitle.copyWith(color: iconColor),
          ),
          if (!isLeft) ...[
            const SizedBox(width: S.sm),
            Icon(icon, color: iconColor, size: 28),
          ],
        ],
      ),
    );
  }

  Widget _buildActionBar(
    BuildContext context,
    PassiveTripCandidate current,
  ) {
    final stackButtons = AppTextScale.isAccessibility(context);

    final personalButton = OutlinedButton.icon(
      key: const ValueKey('passive_action_personal'),
      onPressed: () => _handleApprove(current, TripClassification.personal),
      icon: const Icon(Icons.person_outline_rounded),
      label: const Text('Personal'),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColor.ink,
        backgroundColor: AppColor.surfaceMuted,
        minimumSize: const Size(48, 54),
        side: const BorderSide(color: AppColor.line, width: 1.2),
        textStyle: AppType.bodyStrong,
        shape: RoundedRectangleBorder(borderRadius: R.controlR),
      ),
    );

    final businessButton = FilledButton.icon(
      key: const ValueKey('passive_action_business'),
      onPressed: () => _handleApprove(current, TripClassification.business),
      icon: const Icon(Icons.work_outline_rounded),
      label: const Text('Business'),
      style: FilledButton.styleFrom(
        backgroundColor: AppColor.positive,
        foregroundColor: AppColor.onNavy,
        minimumSize: const Size(48, 54),
        textStyle: AppType.bodyStrong,
        shape: RoundedRectangleBorder(borderRadius: R.controlR),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stackButtons) ...[
          businessButton,
          const SizedBox(height: S.sm),
          personalButton,
        ] else
          Row(
            children: [
              Expanded(child: personalButton),
              const SizedBox(width: S.md),
              Expanded(child: businessButton),
            ],
          ),
        const SizedBox(height: S.sm),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            key: const ValueKey('passive_action_skip'),
            onPressed: () => _handleDismiss(current),
            icon: const Icon(Icons.close_rounded, size: 20),
            label: const Text('Skip'),
            style: TextButton.styleFrom(
              foregroundColor: AppColor.inkSubtle,
              minimumSize: const Size(48, 48),
              textStyle: AppType.bodyStrong,
              shape: RoundedRectangleBorder(borderRadius: R.controlR),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedState({
    required int autoApprovedCount,
    required ViewportBudget budget,
  }) {
    final horizontalPad = budget.isNarrow ? S.lg : S.xl;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: S.lg),
      child: Container(
        width: double.infinity,
        padding: budget.isCompact ? const EdgeInsets.all(S.lg) : S.cardPad,
        decoration: BoxDecoration(
          color: AppColor.surface,
          borderRadius: R.cardR,
          border: AppElevation.cardBorder,
          boxShadow: AppElevation.card,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColor.positiveTint,
                borderRadius: R.cardR,
                border: Border.all(color: AppColor.positiveTintStrong),
              ),
              child: const Icon(
                Icons.check_circle_outline_rounded,
                color: AppColor.positive,
                size: 36,
              ),
            ),
            const SizedBox(height: S.lg),
            const Text(
              'All caught up',
              style: AppType.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: S.sm),
            Text(
              'Your 12-week logbook has no pending passive trips to review.',
              style: AppType.body.copyWith(color: AppColor.inkMuted),
              textAlign: TextAlign.center,
            ),
            if (_approvedCount > 0 ||
                _skippedCount > 0 ||
                autoApprovedCount > 0) ...[
              const SizedBox(height: S.lg),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(S.md),
                decoration: BoxDecoration(
                  color: AppColor.surfaceMuted,
                  borderRadius: R.controlR,
                  border: Border.all(color: AppColor.hairline),
                ),
                child: Column(
                  children: [
                    if (_approvedCount > 0)
                      _SummaryRow(
                        label: 'Confirmed in review',
                        value: '$_approvedCount',
                        valueColor: AppColor.positiveStrong,
                      ),
                    if (_approvedTaxBackAud > 0) ...[
                      const SizedBox(height: S.xs),
                      _SummaryRow(
                        label: 'Est. tax back added',
                        value: '+\$${_approvedTaxBackAud.toStringAsFixed(2)}',
                        valueColor: AppColor.positiveStrong,
                      ),
                    ],
                    if (_skippedCount > 0) ...[
                      const SizedBox(height: S.xs),
                      _SummaryRow(
                        label: 'Skipped',
                        value: '$_skippedCount',
                        valueColor: AppColor.inkMuted,
                      ),
                    ],
                    if (autoApprovedCount > 0) ...[
                      const SizedBox(height: S.xs),
                      _SummaryRow(
                        label: 'Auto-approved',
                        value: '$autoApprovedCount',
                        valueColor: AppColor.ink,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CandidateReviewCard extends StatelessWidget {
  final PassiveTripCandidate candidate;
  final ViewportBudget budget;
  final bool showCarEstimate;

  const _CandidateReviewCard({
    required this.candidate,
    required this.budget,
    required this.showCarEstimate,
  });

  String _formatDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = dt.day.toString().padLeft(2, '0');
    final mon = months[dt.month - 1];
    final hasTime = dt.hour != 0 || dt.minute != 0;
    if (!hasTime) {
      return '$day $mon ${dt.year}';
    }
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$day $mon ${dt.year} • $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final confidencePct = (candidate.confidenceScore * 100).round();
    final cardPad = budget.isCompact ? const EdgeInsets.all(S.lg) : S.cardPad;
    final sectionGap = budget.isCompact ? S.md : S.lg;
    final matchLabel = candidate.amountAud > 0
        ? '\$${candidate.amountAud.toStringAsFixed(2)} • $confidencePct% match'
        : '$confidencePct% match';

    return Container(
      width: double.infinity,
      padding: cardPad,
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: AppElevation.cardBorder,
        boxShadow: AppElevation.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: S.sm,
            runSpacing: S.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Explicit inferred-evidence provenance badge
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: S.md,
                  vertical: S.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColor.attentionTint,
                  borderRadius: R.chipR,
                  border: Border.all(color: AppColor.attentionTintStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.auto_awesome_outlined,
                      size: 15,
                      color: AppColor.attentionInk,
                    ),
                    const SizedBox(width: S.xs),
                    Flexible(
                      child: Text(
                        candidate.source.inferredBadgeLabel,
                        style: AppType.eyebrow.copyWith(
                          color: AppColor.attentionInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (candidate.jobReference != null &&
                  candidate.jobReference!.trim().isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.md,
                    vertical: S.xs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColor.brandTint,
                    borderRadius: R.chipR,
                    border: Border.all(color: AppColor.brandTintStrong),
                  ),
                  child: Text(
                    candidate.jobReference!,
                    style: AppType.eyebrow.copyWith(color: AppColor.brand),
                  ),
                ),
            ],
          ),
          SizedBox(height: sectionGap),
          Text(
            candidate.destinationLabel,
            style: AppType.titleSmall,
          ),
          const SizedBox(height: S.xs),
          Row(
            children: [
              const Icon(
                Icons.route_rounded,
                size: 16,
                color: AppColor.inkSubtle,
              ),
              const SizedBox(width: S.xs),
              Expanded(
                child: Text(
                  'From ${candidate.originLabel}',
                  style: AppType.secondary.copyWith(color: AppColor.inkSubtle),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.xs),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: AppColor.inkSubtle,
              ),
              const SizedBox(width: S.xs),
              Expanded(
                child: Text(
                  _formatDate(candidate.date),
                  style: AppType.secondary.copyWith(color: AppColor.inkSubtle),
                ),
              ),
            ],
          ),
          SizedBox(height: sectionGap),
          const Divider(height: 1),
          SizedBox(height: sectionGap),
          if (budget.isAccessibilityText)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MetricTile(
                  eyebrow: 'EST. DISTANCE',
                  value:
                      '${candidate.estimatedDistanceKm.toStringAsFixed(1)} km',
                  valueColor: AppColor.ink,
                ),
                const SizedBox(height: S.sm),
                _MetricTile(
                  eyebrow: showCarEstimate ? 'EST. TAX BACK' : 'REVIEW',
                  value: showCarEstimate
                      ? '+\$${candidate.estimatedTaxBackAud.toStringAsFixed(2)}'
                      : 'Trip record',
                  valueColor: AppColor.positiveStrong,
                  backgroundColor: AppColor.positiveTint,
                  borderColor: AppColor.positiveTintStrong,
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    eyebrow: 'EST. DISTANCE',
                    value:
                        '${candidate.estimatedDistanceKm.toStringAsFixed(1)} km',
                    valueColor: AppColor.ink,
                  ),
                ),
                const SizedBox(width: S.md),
                Expanded(
                  child: _MetricTile(
                    eyebrow: showCarEstimate ? 'EST. TAX BACK' : 'REVIEW',
                    value: showCarEstimate
                        ? '+\$${candidate.estimatedTaxBackAud.toStringAsFixed(2)}'
                        : 'Trip record',
                    valueColor: AppColor.positiveStrong,
                    backgroundColor: AppColor.positiveTint,
                    borderColor: AppColor.positiveTintStrong,
                  ),
                ),
              ],
            ),
          const SizedBox(height: S.md),
          if (budget.isAccessibilityText)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  candidate.merchantOrClientName,
                  style: AppType.secondary,
                ),
                const SizedBox(height: S.xs),
                Text(
                  matchLabel,
                  style: AppType.secondary.copyWith(
                    color: AppColor.inkSubtle,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    candidate.merchantOrClientName,
                    style: AppType.secondary,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: S.sm),
                Text(
                  matchLabel,
                  style: AppType.secondary.copyWith(
                    color: AppColor.inkSubtle,
                    fontFeatures: AppType.tabular,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String eyebrow;
  final String value;
  final Color valueColor;
  final Color backgroundColor;
  final Color borderColor;

  const _MetricTile({
    required this.eyebrow,
    required this.value,
    required this.valueColor,
    this.backgroundColor = AppColor.surfaceMuted,
    this.borderColor = AppColor.hairline,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(S.md),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: R.controlR,
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow,
            style: AppType.eyebrow.copyWith(color: AppColor.inkSubtle),
          ),
          const SizedBox(height: S.xs),
          Text(
            value,
            style: AppType.metricSmall.copyWith(color: valueColor),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _SummaryRow({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(label, style: AppType.secondary)),
        const SizedBox(width: S.sm),
        Text(
          value,
          style: AppType.cardNumeric.copyWith(color: valueColor),
        ),
      ],
    );
  }
}
