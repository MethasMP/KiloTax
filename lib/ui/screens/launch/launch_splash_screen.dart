import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_brand.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_motion.dart';
import '../../widgets/folio_assembly_mark.dart';

class LaunchSplashScreen extends StatefulWidget {
  final Future<void> Function()? bootstrap;
  final VoidCallback onComplete;

  const LaunchSplashScreen({
    super.key,
    this.bootstrap,
    required this.onComplete,
  });

  @override
  State<LaunchSplashScreen> createState() => _LaunchSplashScreenState();
}

class _LaunchSplashScreenState extends State<LaunchSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<Offset> _wordmarkSlide;

  bool _bootstrapDone = false;
  bool _animationDone = false;
  bool _completed = false;
  bool _reducedApplied = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.welcome,
    );

    _wordmarkOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.32, 0.82, curve: AppMotion.enterCurve),
    );
    _wordmarkSlide = Tween<Offset>(
      begin: const Offset(0, 0.22),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.32, 0.82, curve: AppMotion.enterCurve),
      ),
    );
    _controller.addStatusListener(_handleAnimationStatus);
    unawaited(_runBootstrap());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reducedApplied) return;
    _reducedApplied = true;
    if (AppMotion.reduced(context)) {
      _controller.value = 1.0;
      _animationDone = true;
      _maybeComplete();
    } else {
      _controller.forward();
    }
  }

  Future<void> _runBootstrap() async {
    final bootstrap = widget.bootstrap;
    if (bootstrap != null) {
      try {
        await bootstrap();
      } catch (e) {
        debugPrint('[KiloClaim] Launch bootstrap error: $e');
      }
    }
    if (!mounted) return;
    setState(() => _bootstrapDone = true);
    _maybeComplete();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    setState(() => _animationDone = true);
    _maybeComplete();
  }

  void _maybeComplete() {
    if (_completed || !_bootstrapDone) return;
    _completed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onComplete();
    });
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColor.surfaceNavy,
        body: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: SizedBox.square(
                dimension: 176,
                child: CustomPaint(
                  painter: _RouteTracePainter(_controller),
                  child: Center(
                    child: ExcludeSemantics(
                      child: FolioAssemblyMark(progress: _controller, size: 80),
                    ),
                  ),
                ),
              ),
            ),
            Align(
              child: Transform.translate(
                offset: const Offset(0, 70),
                child: SlideTransition(
                  position: _wordmarkSlide,
                  child: FadeTransition(
                    opacity: _wordmarkOpacity,
                    child: Text(
                      'KiloClaim',
                      style: AppBrand.wordmark.copyWith(color: AppColor.onNavy),
                    ),
                  ),
                ),
              ),
            ),
            if (_animationDone && !_bootstrapDone)
              const Positioned(
                bottom: 0,
                child: SafeArea(
                  minimum: EdgeInsets.only(bottom: 32),
                  child: SizedBox(
                    width: 64,
                    child: LinearProgressIndicator(
                      semanticsLabel: 'Opening KiloClaim',
                      minHeight: 2,
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                      backgroundColor: AppColor.navyRaised,
                      color: AppBrand.vermilion,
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

class _RouteTracePainter extends CustomPainter {
  _RouteTracePainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  static final _route = (Path()
        ..moveTo(25, 105)
        ..cubicTo(15, 77, 34, 45, 63, 32)
        ..cubicTo(97, 16, 137, 37, 148, 67)
        ..cubicTo(160, 97, 146, 129, 119, 144))
      .computeMetrics()
      .single;

  @override
  void paint(Canvas canvas, Size size) {
    final time = progress.value;
    if (time <= 0 || time >= 0.72) return;

    final head = Curves.easeOutCubic.transform((time / 0.60).clamp(0.0, 1.0));
    final tail =
        Curves.easeIn.transform(((time - 0.16) / 0.56).clamp(0.0, 1.0));
    final opacity = 1.0 - ((time - 0.45) / 0.27).clamp(0.0, 1.0);
    final distance = head * _route.length;
    final color = AppBrand.vermilion.withValues(alpha: opacity);
    canvas.drawPath(
      _route.extractPath(tail * _route.length, distance),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    final tip = _route.getTangentForOffset(distance);
    if (tip != null) {
      canvas.drawCircle(tip.position, 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RouteTracePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
