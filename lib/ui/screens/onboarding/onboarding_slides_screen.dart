import 'package:flutter/material.dart';

import '../../../core/layout/app_text_scale.dart';
import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../widgets/kiloclaim_brand_lockup.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../../widgets/tactile_primary_button.dart';
import 'widgets/welcome_evidence_preview.dart';

class _TrustSignal {
  const _TrustSignal({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;
}

const List<_TrustSignal> _trustSignals = [
  _TrustSignal(
    icon: AppIcons.confirmed,
    label: 'ATO-compliant',
    accent: AppColor.positive,
  ),
  _TrustSignal(
    icon: AppIcons.trips,
    label: 'Auto-linked',
    accent: AppColor.brand,
  ),
  _TrustSignal(
    icon: AppIcons.tax,
    label: '1-tap export',
    accent: AppColor.inkMuted,
  ),
];

/// A brief introduction before account and vehicle setup.
class OnboardingSlidesScreen extends StatefulWidget {
  final VoidCallback onComplete;
  const OnboardingSlidesScreen({super.key, required this.onComplete});

  @override
  State<OnboardingSlidesScreen> createState() => _OnboardingSlidesScreenState();
}

class _OnboardingSlidesScreenState extends State<OnboardingSlidesScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: AppMotion.welcome,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _entrance.value = 1;
      _started = true;
    } else if (!_started) {
      _started = true;
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdaptiveActionPage(
        backgroundColor: AppColor.canvas,
        backgroundDecoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.92),
            radius: 1.05,
            colors: [
              AppColor.brandTint.withValues(alpha: 0.55),
              AppColor.canvas,
            ],
          ),
        ),
        footerPadding: const EdgeInsets.fromLTRB(S.xl, S.sm, S.xl, S.lg),
        bottomAction: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: AppElevation.accentGlow(AppColor.brand),
          ),
          child: TactilePrimaryButton(
            label: 'Get started',
            baseColor: AppColor.brand,
            onPressed: widget.onComplete,
            trailingIcon: AppIcons.forward,
          ),
        ),
        bodyBuilder: (context, budget) {
          final lockupPadding = switch (budget.density) {
            DensityTier.micro => const EdgeInsets.fromLTRB(S.xl, S.xs, S.xl, S.sm),
            DensityTier.compact =>
              const EdgeInsets.fromLTRB(S.xl, S.xs, S.xl, S.md),
            DensityTier.regular =>
              const EdgeInsets.fromLTRB(S.xl, S.sm, S.xl, S.lg),
            DensityTier.spacious =>
              const EdgeInsets.fromLTRB(S.xl, S.sm, S.xl, S.xl),
          };
          final contentBottomPadding = budget.isCompact ? S.sm : S.lg;
          final trustGap = budget.isCompact ? S.md : S.lg;

          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: lockupPadding,
                child: Center(
                  child: KiloClaimBrandLockup(
                    compact: true,
                    markSize: budget.isCompact ? 28 : 32,
                    markProgress: _entrance,
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  S.xl,
                  0,
                  S.xl,
                  contentBottomPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WelcomeEvidencePreview(
                      progress: _entrance,
                      budget: budget,
                    ),
                    SizedBox(height: budget.sectionGap),
                    _WelcomeCopyBlock(
                      progress: _entrance,
                      budget: budget,
                    ),
                    SizedBox(height: trustGap),
                    _TrustSignalStrip(
                      progress: _entrance,
                      budget: budget,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}

class _WelcomeCopyBlock extends StatelessWidget {
  const _WelcomeCopyBlock({
    required this.progress,
    required this.budget,
  });

  final Animation<double> progress;
  final ViewportBudget budget;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Semantics(
          header: true,
          child: DisplayTextClamp(
            child: Text(
              'Every km and receipt. Ready for tax time.',
              textAlign: TextAlign.center,
              style: AppType.title.copyWith(letterSpacing: -0.6),
            ),
          ),
        ),
        SizedBox(height: budget.isCompact ? S.xs : S.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Text(
            'Link work trips and dockets automatically into clean packs for your tax agent.',
            textAlign: TextAlign.center,
            style: AppType.body.copyWith(color: AppColor.inkMuted),
          ),
        ),
      ],
    );

    return AnimatedBuilder(
      animation: progress,
      child: content,
      builder: (context, child) {
        final reveal = const Interval(.28, .92, curve: Curves.easeOutCubic)
            .transform(progress.value);
        return Opacity(
          opacity: 0.35 + (0.65 * reveal),
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - reveal)),
            child: child,
          ),
        );
      },
    );
  }
}

class _TrustSignalStrip extends StatelessWidget {
  const _TrustSignalStrip({
    required this.progress,
    required this.budget,
  });

  final Animation<double> progress;
  final ViewportBudget budget;

  @override
  Widget build(BuildContext context) {
    final Widget strip;
    if (budget.isAccessibilityText) {
      strip = Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: S.sm,
        children: [
          for (final signal in _trustSignals)
            _TrustSignalChip(
              signal: signal,
              compact: budget.isCompact,
              narrow: budget.isNarrow,
              allowWrap: true,
            ),
        ],
      );
    } else {
      final gap = budget.isNarrow ? 5.0 : 6.0;
      strip = Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _trustSignals.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                _TrustSignalChip(
                  signal: _trustSignals[i],
                  compact: budget.isCompact,
                  narrow: budget.isNarrow,
                  allowWrap: false,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: progress,
      child: strip,
      builder: (context, child) {
        final reveal = const Interval(.42, 1.0, curve: Curves.easeOutCubic)
            .transform(progress.value);
        return Opacity(
          opacity: 0.25 + (0.75 * reveal),
          child: Transform.translate(
            offset: Offset(0, 6 * (1 - reveal)),
            child: child,
          ),
        );
      },
    );
  }
}

class _TrustSignalChip extends StatelessWidget {
  const _TrustSignalChip({
    required this.signal,
    required this.compact,
    required this.narrow,
    required this.allowWrap,
  });

  final _TrustSignal signal;
  final bool compact;
  final bool narrow;
  final bool allowWrap;

  @override
  Widget build(BuildContext context) {
    final labelStyle = AppType.navLabel.copyWith(
      fontWeight: FontWeight.w500,
      color: AppColor.inkMuted,
    );
    final label = Text(
      signal.label,
      maxLines: allowWrap ? null : 1,
      softWrap: allowWrap,
      style: labelStyle,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.chipR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 8 : 10,
          vertical: compact ? 5 : 6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(signal.icon, size: 13, color: signal.accent),
            const SizedBox(width: 5),
            if (allowWrap) Flexible(child: label) else label,
          ],
        ),
      ),
    );
  }
}
