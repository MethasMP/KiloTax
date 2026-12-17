import 'package:flutter/material.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import 'dart:math' as math;

class ExpenseLandscape extends StatelessWidget {
  const ExpenseLandscape(
      {super.key,
      this.inbox = false,
      required this.caption,
      required this.values,
      required this.stats});
  final bool inbox;
  final String caption;
  final List<String> values;
  final List<(IconData, String)> stats;

  @override
  Widget build(BuildContext context) => ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
          color: AppColor.brandTint,
          child: CustomPaint(
              painter: _ReceiptArt(inbox),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 94),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(caption, style: AppType.bodyStrong),
                        const SizedBox(height: 4),
                        for (final value in values)
                          Text(value,
                              style: AppType.metric
                                  .copyWith(fontFeatures: AppType.tabular)),
                        const SizedBox(height: 10),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final (icon, label) in stats)
                            DecoratedBox(
                                decoration: BoxDecoration(
                                    color: AppColor.surface,
                                    borderRadius: BorderRadius.circular(16)),
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(icon,
                                              size: 16, color: AppColor.brand),
                                          const SizedBox(width: 6),
                                          Flexible(
                                              child: Text(label,
                                                  style: AppType.secondary)),
                                        ]))),
                        ])
                      ])))));
}

/// Small still life anchored below the live totals.
class _ReceiptArt extends CustomPainter {
  const _ReceiptArt(this.inbox);
  final bool inbox;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height);
    final scale = math.min(1.0, size.width / 270);
    canvas.scale(scale);
    Paint ink(int color) => Paint()..color = Color(color);
    void block(double x, double y, double w, double h, double r, int color) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
          ink(color));
    }

    void slip(double x, double y, double angle) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      final paper = Path()..moveTo(0, 80);
      for (int i = 0; i < 6; i++) {
        paper
          ..lineTo(i * 10, 0)
          ..lineTo(i * 10 + 5, 4);
      }
      paper
        ..lineTo(60, 0)
        ..lineTo(60, 80)
        ..close();
      canvas.drawShadow(paper, const Color(0x665e301e), 3, false);
      canvas.drawPath(paper, ink(0xffffffff));
      block(9, 12, 22, 4, 2, 0xff292524);
      for (int i = 0; i < 3; i++) {
        block(9, 23 + i * 7, 24 - i * 3, 3, 2, 0xffd6d3d1);
        block(40, 23 + i * 7, 11, 3, 2, 0xffa8a29e);
      }
      block(9, 46, 42, 3, 1, 0xffea580c);
      canvas.restore();
    }

    canvas.drawOval(const Rect.fromLTWH(-155, -14, 310, 24), ink(0x22c2410c));
    block(-87, -62, 155, 79, 13, 0xff9a3412);
    if (inbox) {
      slip(-79, -76, -.21);
      slip(-22, -90, .03);
      slip(36, -81, .22);
    } else {
      canvas.save();
      canvas.translate(-101, -65);
      canvas.rotate(-.19);
      block(0, 0, 101, 62, 9, 0xff292524);
      block(10, 12, 16, 12, 3, 0xffffc875);
      for (int i = 0; i < 4; i++) {
        block(11 + i * 21, 34, 14, 3, 1, 0xfff5f5f4);
      }
      canvas.restore();
      slip(7, -89, .16);
    }
    block(-90, -41, 169, 63, 13, 0xffea580c);
    block(-80, -34, 146, 2, 1, 0xffff9659);
    if (inbox) {
      block(-34, -32, 57, 21, 5, 0xffffe3cb);
      block(-23, -23, 35, 3, 2, 0xffc2410c);
    } else {
      block(37, -29, 47, 24, 12, 0xff292524);
      canvas.drawCircle(const Offset(50, -17), 5, ink(0xffffbf55));
      for (int i = 0; i < 4; i++) {
        block(-125, -9 - i * 6, 48, 8, 4, 0xffd97706);
        block(-125, -10 - i * 6, 46, 5, 3, 0xffffc461);
      }
      const centre = Offset(101, -21);
      canvas.drawCircle(centre, 24, ink(0xffe98b12));
      canvas.drawCircle(centre.translate(2, -2), 23, ink(0xffffc451));
      canvas.drawCircle(centre.translate(2, -2), 18, ink(0xffffa320));
      final dollar = TextPainter(
          text: TextSpan(
              text: r'$',
              style: AppType.section.copyWith(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w800,
                  color: const Color(0xff864006))),
          textDirection: TextDirection.ltr)
        ..layout();
      dollar.paint(
          canvas, Offset(103 - dollar.width / 2, -23 - dollar.height / 2));
      dollar.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReceiptArt oldDelegate) => oldDelegate.inbox != inbox;
}
