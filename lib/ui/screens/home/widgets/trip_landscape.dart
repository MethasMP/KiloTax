import 'package:flutter/material.dart';

/// Decorative landscape anchored to the lower edge of the mileage summary.
class TripLandscape extends CustomPainter {
  const TripLandscape();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.translate(0, size.height);
    Paint fill(int rgb) => Paint()..color = Color(rgb);
    canvas.drawCircle(Offset(w - 61, -91), 32, fill(0xffffb151));
    canvas.drawCircle(Offset(w - 61, -91), 40, fill(0x22ffb151));
    void hill(Path p, int color) => canvas.drawPath(
        p
          ..lineTo(w, 0)
          ..lineTo(0, 0)
          ..close(),
        fill(color));
    hill(
        Path()
          ..moveTo(0, -55)
          ..quadraticBezierTo(w * .31, -18, w * .54, -64)
          ..cubicTo(w * .7, -98, w * .76, -45, w, -102),
        0xffe7d5c5);
    hill(
        Path()
          ..moveTo(0, -42)
          ..cubicTo(w * .34, -94, w * .55, -10, w, -74),
        0xffc8a287);
    hill(
        Path()
          ..moveTo(0, -26)
          ..cubicTo(w * .48, -10, w * .73, -47, w, -52),
        0xff3f3f46);
    void tree(double x, double y, double h) {
      canvas.drawPath(
          Path()
            ..moveTo(x, y - h)
            ..lineTo(x - h * .28, y)
            ..lineTo(x + h * .28, y)
            ..close(),
          fill(0xff27272a));
    }

    tree(w - 27, -45, 52);
    tree(w - 44, -42, 35);
    tree(32, -31, 39);
    tree(47, -34, 26);
    final road = Path()
      ..moveTo(-12, -8)
      ..cubicTo(w * .36, 8, w * .55, -59, w + 12, -23);
    for (final width in [31.0, 27.0]) {
      canvas.drawPath(
          road,
          fill(width > 30 ? 0xffffdfc9 : 0xff18181b)
            ..style = PaintingStyle.stroke
            ..strokeWidth = width);
    }
    final path = road.computeMetrics().first;
    for (double i = 0; i < path.length; i += 22) {
      canvas.drawPath(
          path.extractPath(i, i + 11),
          fill(0xfffaf9f6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
    final point = path.getTangentForOffset(path.length * .68)!;
    canvas.save();
    canvas.translate(point.position.dx, point.position.dy - 9);
    canvas.rotate(point.angle);
    void box(double x, double y, double width, double height, double radius,
            int color) =>
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(x, y, width, height), Radius.circular(radius)),
            fill(color));
    box(-28, -19, 42, 18, 7, 0xffea580c);
    box(-25, -16, 36, 10, 4, 0xff18181b);
    box(-10, -16, 3, 11, 0, 0xffea580c);
    box(-31, -7, 62, 14, 5, 0xffea580c);
    box(23, -5, 7, 4, 2, 0xfffef3c7);
    box(-31, -4, 5, 5, 1, 0xffdc2626);
    for (final x in [-19.0, 18.0]) {
      canvas.drawCircle(Offset(x, 6), 7, fill(0xff18181b));
      canvas.drawCircle(Offset(x, 6), 3, fill(0xffe7e5e4));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(TripLandscape oldDelegate) => false;
}
