import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../core/layout/viewport_budget.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../widgets/app_bottom_sheet.dart';

class _ExampleRecord {
  const _ExampleRecord({
    required this.icon,
    required this.tag,
    required this.value,
    required this.label,
    required this.sheetTitle,
    required this.detail,
  });

  final IconData icon;
  final String tag;
  final String value;
  final String label;
  final String sheetTitle;
  final String detail;
}

const List<_ExampleRecord> _exampleRecords = [
  _ExampleRecord(
    icon: AppIcons.trips,
    tag: 'GPS',
    value: '24.6 km',
    label: 'Work trip',
    sheetTitle: 'Work trip · 24.6 km',
    detail:
        'Picked up materials from the supplier and drove to the Richmond job site.',
  ),
  _ExampleRecord(
    icon: AppIcons.expenses,
    tag: 'OCR',
    value: r'$86.40',
    label: 'Materials receipt',
    sheetTitle: r'Materials receipt · $86.40',
    detail: 'Cabinet fittings for the kitchen fit-out.',
  ),
];

/// Hero evidence dossier preview shown on the welcome screen.
class WelcomeEvidencePreview extends StatelessWidget {
  const WelcomeEvidencePreview({
    super.key,
    required this.progress,
    required this.budget,
  });

  final Animation<double> progress;
  final ViewportBudget budget;

  static const Color _dossierTop = Color(0xFF2B1925);
  static const Color _dossierBottom = Color(0xFF191217);
  static const Color _eyebrowTint = Color(0xFFF6BCAB);

  @override
  Widget build(BuildContext context) {
    final compact = budget.isCompact;
    final canvasHeight = budget.heroCanvasHeight;
    final headerPadding = compact
        ? const EdgeInsets.fromLTRB(S.lg, S.md, S.lg, 0)
        : const EdgeInsets.fromLTRB(S.xl, S.xl, S.xl, 0);
    final titleStyle = (compact || budget.isNarrow
            ? AppType.cardTitle
            : AppType.section)
        .copyWith(
      color: AppColor.onNavy,
      fontWeight: FontWeight.w700,
    );
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'EXAMPLE JOB',
          style: AppType.eyebrow.copyWith(
            color: _eyebrowTint,
            letterSpacing: 1.0,
          ),
        ),
        SizedBox(height: compact ? S.xxs : S.xs),
        Text(
          'Richmond kitchen fit-out',
          style: titleStyle,
        ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: R.sheetR,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_dossierTop, _dossierBottom],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
          width: 1,
        ),
        boxShadow: AppElevation.floating,
      ),
      child: ClipRRect(
        borderRadius: R.sheetR,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: headerPadding,
              child: budget.isAccessibilityText
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleBlock,
                        const SizedBox(height: S.sm),
                        const _AuditReadyPill(),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: titleBlock),
                        const SizedBox(width: S.sm),
                        const _AuditReadyPill(),
                      ],
                    ),
            ),
            if (canvasHeight > 0)
              SizedBox(
                height: canvasHeight,
                child: _RouteTelemetryCanvas(
                  progress: progress,
                  showLabels: !compact && !budget.isAccessibilityText,
                ),
              )
            else
              const SizedBox(height: S.md),
            AnimatedBuilder(
              animation: progress,
              child: _PackSummary(budget: budget),
              builder: (context, child) {
                final reveal =
                    const Interval(.20, .88, curve: Curves.easeOutCubic)
                        .transform(progress.value);
                return Opacity(
                  opacity: 0.25 + (0.75 * reveal),
                  child: Transform.translate(
                    offset: Offset(0, 10 * (1 - reveal)),
                    child: child,
                  ),
                );
              },
            ),
            Padding(
              padding: compact
                  ? const EdgeInsets.fromLTRB(S.sm, 0, S.sm, S.xs)
                  : const EdgeInsets.fromLTRB(S.sm, 0, S.sm, S.sm),
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.onNavy,
                  minimumSize: compact
                      ? const Size(48, 40)
                      : const Size(48, 48),
                  tapTargetSize: compact
                      ? MaterialTapTargetSize.shrinkWrap
                      : MaterialTapTargetSize.padded,
                  padding: compact
                      ? const EdgeInsets.symmetric(
                          horizontal: S.md,
                          vertical: S.xs,
                        )
                      : const EdgeInsets.symmetric(
                          horizontal: S.md,
                          vertical: S.sm,
                        ),
                  shape: RoundedRectangleBorder(borderRadius: R.cardR),
                  textStyle: AppType.bodyStrong.copyWith(letterSpacing: -0.1),
                ),
                onPressed: () {
                  AppHaptic.light();
                  showWelcomeEvidenceDetails(context);
                },
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'View example records',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    SizedBox(width: S.xs),
                    Icon(AppIcons.next, size: 16, color: _eyebrowTint),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuditReadyPill extends StatelessWidget {
  const _AuditReadyPill();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColor.positiveBright.withValues(alpha: 0.14),
          borderRadius: R.chipR,
          border: Border.all(
            color: AppColor.positiveBright.withValues(alpha: 0.30),
            width: 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.sm, vertical: S.xs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColor.positiveBright,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'ATO-ready',
                style: AppType.eyebrow.copyWith(
                  color: const Color(0xFF6EE7B7),
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      );
}

class _RouteTelemetryCanvas extends StatelessWidget {
  const _RouteTelemetryCanvas({
    required this.progress,
    required this.showLabels,
  });

  final Animation<double> progress;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _TripIllustration(progress)),
        if (showLabels)
          ExcludeSemantics(
            child: AnimatedBuilder(
              animation: progress,
              builder: (context, _) {
                final opacity =
                    const Interval(.35, .95, curve: Curves.easeOut)
                        .transform(progress.value);
                return Opacity(
                  opacity: opacity,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: S.xl,
                      vertical: S.sm,
                    ),
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: _RouteAnchorLabel(
                            text: 'Supplier',
                            highlighted: false,
                          ),
                        ),
                        Align(
                          alignment: Alignment.topRight,
                          child: _RouteAnchorLabel(
                            text: 'Richmond site',
                            highlighted: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _RouteAnchorLabel extends StatelessWidget {
  const _RouteAnchorLabel({
    required this.text,
    required this.highlighted,
  });

  final String text;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: highlighted
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withValues(alpha: highlighted ? 0.16 : 0.08),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: Text(
            text,
            style: AppType.navLabel.copyWith(
              height: 1.2,
              fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
              color: highlighted ? AppColor.onNavy : AppColor.onNavyMuted,
            ),
          ),
        ),
      );
}

class _PackSummary extends StatelessWidget {
  const _PackSummary({required this.budget});

  final ViewportBudget budget;

  @override
  Widget build(BuildContext context) {
    final innerRadius = R.innerR(R.sheet, S.sm);
    final stackVertically =
        budget.maxWidth < 340 || budget.isAccessibilityText;
    final compact = budget.isCompact;
    final dividerMargin = budget.isNarrow
        ? S.sm
        : (compact ? S.md : S.lg);

    return Padding(
      padding: const EdgeInsets.fromLTRB(S.sm, 0, S.sm, S.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColor.surface,
          borderRadius: innerRadius,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.65),
            width: 1,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(compact ? S.md : S.lg),
          child: stackVertically
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PackMetric(record: _exampleRecords[0], compact: compact),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: S.md),
                      child: Divider(height: 1, color: AppColor.hairline),
                    ),
                    _PackMetric(record: _exampleRecords[1], compact: compact),
                  ],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _PackMetric(
                          record: _exampleRecords[0],
                          compact: compact,
                        ),
                      ),
                      Container(
                        width: 1,
                        margin: EdgeInsets.symmetric(horizontal: dividerMargin),
                        color: AppColor.hairline,
                      ),
                      Expanded(
                        child: _PackMetric(
                          record: _exampleRecords[1],
                          compact: compact,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _PackMetric extends StatelessWidget {
  const _PackMetric({
    required this.record,
    required this.compact,
  });

  final _ExampleRecord record;
  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColor.brandTint,
                  borderRadius: R.chipR,
                ),
                child: Padding(
                  padding: EdgeInsets.all(compact ? 5 : 6),
                  child: Icon(
                    record.icon,
                    size: compact ? 14 : 15,
                    color: AppColor.brand,
                  ),
                ),
              ),
              const SizedBox(width: S.sm),
              Flexible(
                child: Text(
                  record.tag,
                  style: AppType.eyebrow.copyWith(
                    color: AppColor.inkSubtle,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? S.xs : S.sm),
          Text(
            record.value,
            style: AppType.metricSmall.copyWith(color: AppColor.ink),
          ),
          const SizedBox(height: S.xxs),
          Text(
            record.label,
            style: AppType.secondary.copyWith(color: AppColor.inkMuted),
          ),
        ],
      );
}

class _TripIllustration extends CustomPainter {
  _TripIllustration(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    if (width <= 0 || height <= 0) return;

    final scaleFactor = (height / 108.0).clamp(0.75, 1.0);
    final gridStep = height < 80 ? 16.0 : 18.0;

    // Architectural dot matrix with radial edge fade.
    final center = Offset(width * 0.5, height * 0.5);
    final maxDist = math.sqrt(center.dx * center.dx + center.dy * center.dy);
    for (double x = 20; x < width - 12; x += gridStep) {
      for (double y = 12; y < height - 8; y += gridStep) {
        final dist =
            maxDist > 0 ? (Offset(x, y) - center).distance / maxDist : 0.0;
        final alpha = (0.34 * (1 - dist * 0.72)).clamp(0.06, 0.34);
        canvas.drawCircle(
          Offset(x, y),
          1.05,
          Paint()..color = const Color(0xFF9E7B8B).withValues(alpha: alpha),
        );
      }
    }

    final startY = height * (68.0 / 108.0);
    final endY = height * (42.0 / 108.0);
    final midY = (startY + endY) * 0.5;
    final start = Offset(width * .12, startY);
    final end = Offset(width * .86, endY);
    final route = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(width * .31, startY)
      ..quadraticBezierTo(width * .39, startY, width * .43, midY)
      ..quadraticBezierTo(width * .47, endY, width * .56, endY)
      ..lineTo(end.dx, end.dy);

    final metric = route.computeMetrics().single;
    final draw = const Interval(.04, .84, curve: Curves.easeInOutCubic)
        .transform(progress.value);
    final length = metric.length * draw;

    // Ambient terracotta glow behind the destination anchor.
    if (draw > 0.2) {
      final glowAlpha = 0.24 * ((draw - 0.2) / 0.8).clamp(0.0, 1.0);
      final glowRadius = math.min(34.0, height * 0.44);
      canvas.drawCircle(
        end,
        glowRadius,
        Paint()
          ..shader = ui.Gradient.radial(
            end,
            glowRadius,
            [
              const Color(0xFFEA580C).withValues(alpha: glowAlpha),
              const Color(0xFFEA580C).withValues(alpha: 0),
            ],
          ),
      );
    }

    // Subtle full-route ghost guide.
    canvas.drawPath(
      route,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    // Active route bloom + gradient stroke.
    final activePath = metric.extractPath(0, length);
    canvas.drawPath(
      activePath,
      Paint()
        ..color = const Color(0xFFEA580C).withValues(alpha: 0.22)
        ..strokeWidth = 9.0 * scaleFactor
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    canvas.drawPath(
      activePath,
      Paint()
        ..shader = ui.Gradient.linear(
          start,
          end,
          const [Color(0xFFEA580C), Color(0xFFFF8D6C), Color(0xFFFDBA74)],
          const [0.0, 0.55, 1.0],
        )
        ..strokeWidth = 3.2 * scaleFactor
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    // Start anchor node.
    final startRadius = 5.5 * scaleFactor;
    canvas.drawCircle(
      start,
      startRadius,
      Paint()..color = const Color(0xFF241620),
    );
    canvas.drawCircle(
      start,
      startRadius,
      Paint()
        ..color = const Color(0xFFFF8D6C)
        ..strokeWidth = 2.2 * scaleFactor
        ..style = PaintingStyle.stroke,
    );

    // Leading destination pin.
    final tip = metric.getTangentForOffset(length);
    if (tip != null) {
      canvas.drawCircle(
        tip.position,
        10.5 * scaleFactor,
        Paint()..color = const Color(0xFFFF8D6C).withValues(alpha: 0.24),
      );
      canvas.drawCircle(
        tip.position,
        6.0 * scaleFactor,
        Paint()..color = const Color(0xFFFF8D6C),
      );
      canvas.drawCircle(
        tip.position,
        2.5 * scaleFactor,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_TripIllustration oldDelegate) =>
      oldDelegate.progress != progress;
}

Future<void> showWelcomeEvidenceDetails(BuildContext context) {
  return AppBottomSheet.show<void>(
    context,
    builder: (context) => AppBottomSheet(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Example records', style: AppType.titleSmall),
            const SizedBox(height: S.xs),
            Text(
              'Richmond kitchen fit-out · Linked evidence',
              style: AppType.secondary.copyWith(color: AppColor.inkMuted),
            ),
            const SizedBox(height: S.xl),
            for (var i = 0; i < _exampleRecords.length; i++) ...[
              _EvidenceRow(
                record: _exampleRecords[i],
                showConnector: i < _exampleRecords.length - 1,
              ),
              if (i < _exampleRecords.length - 1) const SizedBox(height: S.md),
            ],
            const SizedBox(height: S.xl),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: AppColor.surfaceMuted,
                foregroundColor: AppColor.ink,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(borderRadius: R.controlR),
                textStyle: AppType.bodyStrong.copyWith(fontFamily: 'Inter'),
              ),
              onPressed: () {
                AppHaptic.select();
                Navigator.of(context).pop();
              },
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
    required this.record,
    required this.showConnector,
  });

  final _ExampleRecord record;
  final bool showConnector;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColor.brandTint,
                  borderRadius: R.chipR,
                  border: Border.all(color: AppColor.brandTintStrong),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(S.sm),
                  child: Icon(record.icon, size: 18, color: AppColor.brand),
                ),
              ),
              if (showConnector)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.only(top: S.xs),
                    decoration: BoxDecoration(
                      color: AppColor.brandTintStrong,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: S.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: S.xxs, bottom: S.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(record.sheetTitle, style: AppType.cardNumeric),
                  const SizedBox(height: S.xs),
                  Text(
                    record.detail,
                    style: AppType.secondary.copyWith(color: AppColor.inkMuted),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
