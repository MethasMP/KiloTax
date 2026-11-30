import 'package:flutter/material.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../widgets/kiloclaim_brand_lockup.dart';
import '../../widgets/tactile_primary_button.dart';
import 'widgets/welcome_evidence_preview.dart';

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

  Widget _reveal(Widget child, double start) => AnimatedBuilder(
        animation: _entrance,
        child: child,
        builder: (context, child) {
          final value = Interval(start, 1, curve: AppMotion.enterCurve)
              .transform(_entrance.value);
          return Opacity(
            opacity: value,
            child: Transform.translate(
              offset:
                  Offset(0, AppMotion.reduced(context) ? 0 : 8 * (1 - value)),
              child: child,
            ),
          );
        },
      );

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColor.canvas,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                              S.xl, S.lg, S.xl, S.xxl),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                KiloClaimBrandLockup(
                                    compact: false, markProgress: _entrance),
                                const SizedBox(height: S.xxl),
                                _reveal(
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Knock off without\nthe paperwork chase.',
                                        style: AppType.title,
                                      ),
                                      const SizedBox(height: S.sm),
                                      Text(
                                        'Site trips and receipts, together for your accountant.',
                                        style: AppType.body
                                            .copyWith(color: AppColor.inkMuted),
                                      ),
                                    ],
                                  ),
                                  0.1,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: S.xl),
                          sliver: SliverFillRemaining(
                            hasScrollBody: false,
                            child: WelcomeEvidencePreview(progress: _entrance),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(S.xl, S.sm, S.xl, S.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: AppColor.ink,
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () => showWelcomeEvidenceDetails(context),
                          child: const Text('See what goes in the pack'),
                        ),
                        const SizedBox(height: S.sm),
                        TactilePrimaryButton(
                          label: 'Get started',
                          baseColor: AppColor.brand,
                          onPressed: widget.onComplete,
                          trailingIcon: AppIcons.forward,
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
