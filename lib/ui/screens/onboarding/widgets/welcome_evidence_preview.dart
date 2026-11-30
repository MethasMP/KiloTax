import 'package:flutter/material.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

class WelcomeEvidencePreview extends StatelessWidget {
  const WelcomeEvidencePreview({super.key, required this.progress});

  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColor.surfaceNavy,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(S.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('EXAMPLE ACCOUNTANT PACK',
                style: AppType.eyebrow.copyWith(color: AppColor.onNavyMuted)),
            const SizedBox(height: S.xs),
            Text('Richmond kitchen fit-out',
                style: AppType.titleSmall.copyWith(color: AppColor.onNavy)),
            const SizedBox(height: S.lg),
            Expanded(
              child: Semantics(
                label:
                    r'Site trip, 24.6 kilometres. Materials receipt, $86.40.',
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: AnimatedBuilder(
                      animation: progress,
                      builder: (context, _) {
                        final trip = const Interval(.16, .74,
                                curve: AppMotion.enterCurve)
                            .transform(progress.value);
                        final receipt = const Interval(.32, .98,
                                curve: AppMotion.enterCurve)
                            .transform(progress.value);
                        return SizedBox(
                          width: 232,
                          height: 132,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              _RecordTile(
                                offset: Offset(
                                    -43 - 23 * (1 - trip), -12 * (1 - trip)),
                                angle: -.15 - .14 * (1 - trip),
                                opacity: trip,
                                icon: Icons.route_outlined,
                                value: '24.6 km',
                                color: AppColor.brandTint,
                                ink: AppColor.brand,
                              ),
                              _RecordTile(
                                offset: Offset(43 + 23 * (1 - receipt),
                                    -12 * (1 - receipt)),
                                angle: .15 + .14 * (1 - receipt),
                                opacity: receipt,
                                icon: Icons.receipt_long_outlined,
                                value: r'$86.40',
                                color: AppColor.surface,
                                ink: AppColor.ink,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.offset,
    required this.angle,
    required this.opacity,
    required this.icon,
    required this.value,
    required this.color,
    required this.ink,
  });

  final Offset offset;
  final double angle;
  final double opacity;
  final IconData icon;
  final String value;
  final Color color;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: offset,
        child: Transform.rotate(
          angle: angle,
          child: Container(
            width: 96,
            height: 108,
            padding: const EdgeInsets.all(S.md),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: ink, size: 30),
                const Spacer(),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: AppType.cardTitle.copyWith(color: ink)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showWelcomeEvidenceDetails(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColor.surface,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    sheetAnimationStyle:
        AppMotion.reduced(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.xl, 0, S.xl, S.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Inside the example pack', style: AppType.titleSmall),
            const SizedBox(height: S.lg),
            const _EvidenceRow(
              icon: Icons.route_outlined,
              title: 'Site trip · 24.6 km',
              detail: 'Work purpose: Richmond kitchen fit-out',
            ),
            const SizedBox(height: S.md),
            const _EvidenceRow(
              icon: Icons.receipt_long_outlined,
              title: 'Materials · \$86.40',
              detail: 'Receipt attached to the job',
            ),
            const SizedBox(height: S.lg),
            Text(
                'Review your records before sharing them with your accountant.',
                style: AppType.body.copyWith(color: AppColor.inkMuted)),
            const SizedBox(height: S.sm),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EvidenceRow extends StatelessWidget {
  const _EvidenceRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppColor.brandTint,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(S.sm),
            child: Icon(icon, size: 20, color: AppColor.brand),
          ),
        ),
        const SizedBox(width: S.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppType.cardTitle),
              Text(
                detail,
                style: AppType.secondary.copyWith(color: AppColor.inkMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
