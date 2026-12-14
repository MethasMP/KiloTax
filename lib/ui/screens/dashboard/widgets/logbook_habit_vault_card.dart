import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../models/logbook_habit_state.dart';

class LogbookHabitVaultCard extends StatelessWidget {
  final LogbookHabitState habitState;
  final VoidCallback onOpenProgress;
  final VoidCallback onActionTap;

  const LogbookHabitVaultCard({
    super.key,
    required this.habitState,
    required this.onOpenProgress,
    required this.onActionTap,
  });

  @override
  Widget build(BuildContext context) {
    final step = habitState.nextStep;
    final showTrack = habitState.isLogbook;

    if (showTrack && !habitState.hasStarted) {
      return _NotStartedLogbookHeroCard(
        onStart: onOpenProgress,
      );
    }

    final needsAction = step.kind != HabitActionKind.allClear &&
        step.kind != HabitActionKind.fixTracking;
    if (!showTrack) {
      return needsAction
          ? _SingleNextStepSlot(step: step, onTap: onActionTap)
          : const SizedBox.shrink();
    }
    final identitySubtitle = habitState.isComplete
        ? '12 weeks complete'
        : '${habitState.daysRemaining} ${habitState.daysRemaining == 1 ? "day" : "days"} left';

    return DecoratedBox(
      key: const ValueKey('home-habit-vault-card'),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
        boxShadow: AppElevation.card,
      ),
      child: Padding(
        padding: S.cardPad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('home-logbook-progress-tap'),
                borderRadius: R.controlR,
                onTap: () {
                  AppHaptic.light();
                  onOpenProgress();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: S.xxs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: S.sm,
                        runSpacing: S.xs,
                        children: [
                          const Text(
                            '12-week logbook',
                            style: AppType.cardTitle,
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  'Week ${habitState.currentWeek} of 12',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.secondary.copyWith(
                                    color: AppColor.ink,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: AppType.tabular,
                                  ),
                                ),
                              ),
                              const SizedBox(width: S.xs),
                              const Icon(
                                LucideIcons.chevronRight,
                                size: AppIconSize.inline,
                                color: AppColor.inkSubtle,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: S.xs),
                      Text(
                        identitySubtitle,
                        style: AppType.secondary
                            .copyWith(color: AppColor.inkMuted),
                      ),
                      const SizedBox(height: S.md),
                      _MilestoneCapsuleTrack(weeks: habitState.weeks),
                    ],
                  ),
                ),
              ),
            ),
            if (needsAction) ...[
              const SizedBox(height: S.md),
              _SingleNextStepSlot(
                step: step,
                onTap: onActionTap,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MilestoneCapsuleTrack extends StatelessWidget {
  final List<LogbookHabitWeek> weeks;

  const _MilestoneCapsuleTrack({required this.weeks});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < weeks.length; i++) ...[
          if (i == 4 || i == 8) const SizedBox(width: S.sm),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                  right: (i == 3 || i == 7 || i == 11) ? 0 : S.xs),
              child: _WeekCapsule(week: weeks[i], isFinal: i == 11),
            ),
          ),
        ],
      ],
    );
  }
}

class _WeekCapsule extends StatelessWidget {
  final LogbookHabitWeek week;
  final bool isFinal;

  const _WeekCapsule({required this.week, required this.isFinal});

  @override
  Widget build(BuildContext context) {
    final Color fill;
    switch (week.status) {
      case HabitWeekStatus.verified:
        fill = AppColor.ink;
      case HabitWeekStatus.active:
        fill = AppColor.brand;
      case HabitWeekStatus.needsReview:
        fill = AppColor.attention;
      case HabitWeekStatus.future:
        fill = AppColor.surfaceSunken;
    }

    if (week.status == HabitWeekStatus.active) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(S.xs),
        child: SizedBox(
          height: 8,
          child: LinearProgressIndicator(
            value: week.dayProgress,
            backgroundColor: AppColor.brandTintStrong,
            color: AppColor.brand,
          ),
        ),
      );
    }

    return Container(
      height: 8,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(S.xs),
      ),
    );
  }
}

class _SingleNextStepSlot extends StatelessWidget {
  final HabitNextStep step;
  final VoidCallback onTap;

  const _SingleNextStepSlot({
    required this.step,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final icon = switch (step.kind) {
      HabitActionKind.closeLogbook => LucideIcons.gauge,
      HabitActionKind.ghostTrip ||
      HabitActionKind.reviewPassive =>
        LucideIcons.route,
      HabitActionKind.missedReceipt => LucideIcons.receipt,
      _ => LucideIcons.listChecks,
    };
    return Material(
      key: ValueKey('home-habit-next-${step.kind.name}'),
      color: AppColor.brandTint,
      borderRadius: R.cardR,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          AppHaptic.light();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.all(S.lg),
          child: Row(children: [
            Icon(icon, size: AppIconSize.control, color: AppColor.brand),
            const SizedBox(width: S.md),
            Expanded(
                child: Text(step.title,
                    style: AppType.bodyStrong.copyWith(color: AppColor.brand))),
            const SizedBox(width: S.sm),
            const Icon(LucideIcons.chevronRight,
                size: AppIconSize.control, color: AppColor.brand),
          ]),
        ),
      ),
    );
  }
}

class _NotStartedLogbookHeroCard extends StatelessWidget {
  final VoidCallback onStart;

  const _NotStartedLogbookHeroCard({
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('home-logbook-start-hero-card'),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Padding(
        padding: S.cardPad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Start your 12-week logbook', style: AppType.section),
            const SizedBox(height: S.sm),
            Text('Enter today’s odometer reading to set your starting point.',
                style: AppType.body.copyWith(color: AppColor.inkSubtle)),
            const SizedBox(height: S.lg),
            FilledButton.icon(
              key: const ValueKey('home-start-logbook-cta'),
              onPressed: () {
                AppHaptic.commit();
                onStart();
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColor.brand,
                foregroundColor: AppColor.onNavy,
                minimumSize: const Size(S.huge, 52),
                shape: RoundedRectangleBorder(borderRadius: R.controlR),
                textStyle: AppType.bodyStrong.copyWith(fontFamily: 'Inter'),
              ),
              icon: const Icon(LucideIcons.gauge, size: AppIconSize.control),
              label: const Text('Start logbook'),
            ),
          ],
        ),
      ),
    );
  }
}
