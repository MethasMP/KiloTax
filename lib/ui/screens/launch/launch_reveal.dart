import 'package:flutter/material.dart';

import '../../../core/theme/app_brand.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_motion.dart';
import '../../widgets/folio_assembly_mark.dart';

/// Paint over the live destination. Neither navigation nor input waits for us.
class LaunchReveal extends StatefulWidget {
  const LaunchReveal({super.key, required this.child});
  final Widget child;

  @override
  State<LaunchReveal> createState() => _LaunchRevealState();
}

class _LaunchRevealState extends State<LaunchReveal>
    with SingleTickerProviderStateMixin {
  late final _exit =
      AnimationController(vsync: this, duration: AppMotion.release)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) setState(() {});
        });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _exit.value = 1;
    } else if (_exit.isDismissed) {
      _exit.forward();
    }
  }

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          widget.child,
          if (!_exit.isCompleted)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _FoldExit(_exit)),
              ),
            ),
        ],
      );
}

class _FoldExit extends CustomPainter {
  _FoldExit(this.progress) : super(repaint: progress);
  final Animation<double> progress;

  // Match buildLaunch in tool/brand/build_folio.cjs at t=0.
  static const colors = [
    Color(0xFFA92D13),
    AppBrand.vermilion,
    Color(0xFFFF713A)
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final paint = Paint()
      ..color = AppColor.canvas.withValues(
        alpha: 1 - const Interval(.32, 1, curve: Curves.easeInOut).transform(t),
      );
    canvas.drawRect(Offset.zero & size, paint);
    canvas.translate(size.width / 2, size.height / 2);
    for (var i = 0; i < colors.length; i++) {
      final phase = ((t - i * .055) / .42).clamp(0.0, 1.0);
      final travel = Curves.easeInOut.transform(phase);
      paint.color = colors[i].withValues(alpha: 1 - travel);
      canvas.save();
      canvas.translate(0, -8 * travel);
      canvas.scale(.75);
      canvas.translate(-59, -64);
      FolioAssemblyPainter.drawPlane(canvas, i, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FoldExit oldDelegate) => oldDelegate.progress != progress;
}
