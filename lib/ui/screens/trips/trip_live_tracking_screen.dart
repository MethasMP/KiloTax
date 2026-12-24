import '../../../services/vehicle/vehicle_classification_engine.dart';
import 'dart:async';
import 'dart:math' as math;
import '../../widgets/layout/adaptive_action_page.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../widgets/tactile_primary_button.dart';
import '../../../data/models/vehicle.dart';
import '../../../state/app_state.dart';
import '../../../services/tracking/location_permission_service.dart';
import '../../../services/tracking/live_drive_controller.dart';
import 'trip_detection_screen.dart';
import '../../../core/layout/app_text_scale.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';

/// Screen: Genuine Hardware GPS Live Tracking HUD with Sensor Fusion & Dead Reckoning
/// Connects directly to device CoreLocation/Android Location sensor.
/// Zero fake simulation math: speed is 0 km/h and distance is 0.00 km when stationary.
class TripLiveTrackingScreen extends StatefulWidget {
  final AppState appState;
  final String originAddress;
  final String initialPurpose;

  const TripLiveTrackingScreen({
    super.key,
    required this.appState,
    this.originAddress = 'Current GPS Location',
    this.initialPurpose = 'Client / Job',
  });

  @override
  State<TripLiveTrackingScreen> createState() => _TripLiveTrackingScreenState();
}

class _TripLiveTrackingScreenState extends State<TripLiveTrackingScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _pulseController;
  bool _finishing = false;
  bool _permissionBlocked = false;
  bool _requestInProgress = false;

  LiveDriveController get _controller => widget.appState.liveDriveController;
  int get _secondsElapsed => _controller.secondsElapsed;
  double get _distanceKm =>
      math.max(_controller.distanceKm, widget.appState.activeDriveDistanceKm);
  double get _currentSpeedKmh => _controller.currentSpeedKmh;
  bool get _isPaused => _controller.isPaused;
  bool get _isGpsLocked => _controller.isGpsLocked;
  String get _gpsStatusMessage => _controller.gpsStatusMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_onControllerChanged);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
      value: 1.0,
    );

    _initRealGpsTracking();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
      _pulseController.value = 1.0;
    } else if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _permissionBlocked) {
      _initRealGpsTracking();
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      widget.appState.updateLiveDriveDistance(
        _distanceKm,
        currentPosition: _controller.lastPosition,
        checkpoint: true,
      );
    }
  }

  Future<void> _initRealGpsTracking() async {
    if (_requestInProgress) return;
    _requestInProgress = true;
    try {
      await _startTracking();
    } finally {
      _requestInProgress = false;
    }
  }

  Future<void> _startTracking() async {
    final permissionService = LocationPermissionService();
    final status = await permissionService.requestForegroundPermission();
    if (!mounted) return;
    final blocked = status != AppLocationPermissionStatus.grantedForeground &&
        status != AppLocationPermissionStatus.grantedBackground;
    if (_permissionBlocked != blocked) {
      setState(() => _permissionBlocked = blocked);
    }

    if (status == AppLocationPermissionStatus.serviceDisabled) {
      if (mounted) {
        AppToast.show(
          context,
          'Turn on Location Services in Settings to track this drive.',
          isError: true,
          duration: const Duration(seconds: 5),
        );
      }
      return;
    }

    if (status == AppLocationPermissionStatus.denied) {
      if (mounted) {
        AppToast.show(
          context,
          'Allow location access to track your kilometres.',
          isError: true,
          duration: const Duration(seconds: 4),
        );
      }
      return;
    }

    if (status == AppLocationPermissionStatus.deniedForever) {
      if (mounted) {
        AppToast.show(
          context,
          'Location access is off. Enable it in Settings to track.',
          isError: true,
          duration: const Duration(seconds: 5),
        );
      }
      return;
    }

    Position? initialPos = _controller.startPosition;
    if (initialPos == null) {
      try {
        initialPos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (e, stack) {
        debugPrint(
            '[TripLiveTracking] Warning acquiring initial GPS position: $e\n$stack');
      }
    }

    if (!mounted) return;
    if (!widget.appState.isDriving) {
      widget.appState.startLiveDrive(
        startPosition: initialPos,
        originAddress: widget.originAddress,
        purpose: widget.initialPurpose,
      );
    }

    await widget.appState
        .startOrResumeLiveTracking(initialPosition: initialPos);
  }

  Future<void> _handleGpsDiagnosticTap() async {
    if (_isGpsLocked) return;
    HapticFeedback.lightImpact();

    final permissionService = LocationPermissionService();
    final status = await permissionService.checkStatus();

    switch (status) {
      case AppLocationPermissionStatus.serviceDisabled:
        await permissionService.openLocationSettings();
        break;
      case AppLocationPermissionStatus.deniedForever:
        await permissionService.openAppSettings();
        break;
      default:
        _initRealGpsTracking();
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onControllerChanged);
    _pulseController.dispose();
    // P2 Lifecycle Decoupling: UI widget disposal must never end or discard an in-flight drive.
    // The GPS stream and fusion engine live in AppState.liveDriveController.
    super.dispose();
  }

  Future<void> _finishDrive() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    try {
      HapticFeedback.heavyImpact();
      final trip = await widget.appState
          .finishLiveDriveForReviewWithEnrichment(distanceKm: _distanceKm)
          .onError<StateError>((error, stack) {
        if (mounted) AppToast.show(context, error.message, isError: true);
        return null;
      });
      if (!mounted) return;
      if (trip == null && _distanceKm > 0) return;
      if (trip == null) {
        AppToast.show(
          context,
          'Drive a bit further to log this trip',
          isError: true,
        );
        return;
      }
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) =>
            TripDetectionScreen(appState: widget.appState, detectedTrip: trip),
      ));
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  /// Leaving mid-recording: present a 2-action sheet (keep in background or discard).
  Future<void> _handleExitRequest() async {
    final hasData = _secondsElapsed > 0 || _distanceKm > 0.05;
    if (!hasData) {
      widget.appState.endLiveDrive();
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColor.navyRaised,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: R.sheetTopR,
      ),
      builder: (ctx) => _DriveExitSheet(
        distanceKm: _distanceKm,
        durationText: _formatDuration(_secondsElapsed),
      ),
    );
    if (!mounted) return;

    if (choice == 'discard') {
      widget.appState.endLiveDrive();
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (choice == 'keep') {
      if (mounted) Navigator.of(context).pop();
      return;
    }
  }

  String _formatDuration(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final vehicle =
        widget.appState.activeDriveVehicle ?? widget.appState.primaryVehicle;
    final isLogbook = vehicle?.taxMethod == TaxMethod.logbook;
    final rate = widget.appState.activeTaxRule.centsPerKmRate;
    final rateCents = (rate * 100).round();

    const muted = AppColor.inkSubtle;
    final ready = !_permissionBlocked && _isGpsLocked && !_isPaused;
    final accent = ready ? AppColor.positiveStrong : AppColor.attentionInk;
    final status = _isPaused
        ? 'Trip paused'
        : _permissionBlocked
            ? 'Location off · tap to fix'
            : _gpsStatusMessage;
    final start = widget.appState.activeDriveStartedAt?.toLocal();
    final origin = widget.appState.activeDriveOriginAddress;
    final points = _controller.breadcrumbs;
    final tax = !VehicleClassificationEngine.canIllustrateCarMethods(vehicle)
        ? 'Trip records'
        : isLogbook
            ? 'ATO Logbook · 12-week log'
            : 'ATO ${rateCents}c/km';
    Widget metric(String label, String value) => Expanded(
            child: Column(children: [
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  style: AppType.title.copyWith(
                      color: AppColor.ink, fontFeatures: AppType.tabular))),
          const SizedBox(height: 4),
          Text(label, style: AppType.secondary.copyWith(color: muted)),
        ]));
    final pause = FilledButton.icon(
      style: FilledButton.styleFrom(
          backgroundColor: AppColor.surfaceNavy,
          foregroundColor: AppColor.onNavy,
          minimumSize: const Size(0, 60),
          padding: const EdgeInsets.symmetric(horizontal: 12)),
      onPressed: _finishing
          ? null
          : () {
              HapticFeedback.lightImpact();
              _controller.togglePause();
            },
      icon: Icon(_isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
      label: Text(_isPaused ? 'Resume' : 'Pause'),
    );
    final finish = FilledButton.icon(
      style: FilledButton.styleFrom(
          backgroundColor: AppColor.brand,
          foregroundColor: AppColor.scheme.onPrimary,
          minimumSize: const Size(0, 60),
          padding: const EdgeInsets.symmetric(horizontal: 12)),
      onPressed: _finishing ? null : _finishDrive,
      icon: const Icon(Icons.flag_rounded),
      label: Text(_finishing ? 'Saving…' : 'Finish trip',
          style: const TextStyle(fontWeight: FontWeight.w700)),
    );
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_finishing) _handleExitRequest();
        },
        child: AdaptiveActionPage(
          backgroundColor: AppColor.canvas,
          systemOverlayStyle: SystemUiOverlayStyle.dark,
          backgroundDecoration: const BoxDecoration(
              gradient: RadialGradient(
                  center: Alignment(0, -.52),
                  radius: .85,
                  colors: [AppColor.brandTint, AppColor.canvas])),
          bottomAction: _permissionBlocked && !widget.appState.isDriving
              ? FilledButton.icon(
                  onPressed: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                          builder: (_) =>
                              TripDetectionScreen(appState: widget.appState))),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Enter trip without GPS'))
              : LayoutBuilder(
                  builder: (context, c) => AppTextScale.bodyScale(context) >=
                              1.3 ||
                          c.maxWidth < 290
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [pause, const SizedBox(height: 8), finish])
                      : Row(children: [
                          Expanded(flex: 2, child: pause),
                          const SizedBox(width: 12),
                          Expanded(flex: 3, child: finish)
                        ])),
          bodyBuilder: (context, budget) => Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  IconButton.filledTonal(
                      style: IconButton.styleFrom(
                          backgroundColor: AppColor.surfaceSunken,
                          foregroundColor: AppColor.ink),
                      tooltip: 'Minimise drive',
                      onPressed: _finishing ? null : _handleExitRequest,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded)),
                  Expanded(
                      child: TextButton.icon(
                          onPressed: _isPaused ? null : _handleGpsDiagnosticTap,
                          icon: FadeTransition(
                              opacity: _isPaused
                                  ? const AlwaysStoppedAnimation(1)
                                  : _pulseController,
                              child:
                                  Icon(Icons.circle, size: 9, color: accent)),
                          label: Text(status,
                              textAlign: TextAlign.center,
                              style:
                                  AppType.bodyStrong.copyWith(color: accent)))),
                  const SizedBox(width: 48),
                ]),
                const SizedBox(height: 16),
                Text(_isPaused ? 'KILOMETRES · PAUSED' : 'KILOMETRES',
                    style: AppType.eyebrow
                        .copyWith(color: muted, letterSpacing: 2.4)),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_distanceKm.toStringAsFixed(2),
                        style: AppType.metricXL
                            .apply(fontSizeFactor: 4 / 3)
                            .copyWith(
                                height: 1.12,
                                letterSpacing: -4,
                                color: _isPaused ? muted : AppColor.ink,
                                fontFeatures: AppType.tabular))),
                RepaintBoundary(
                    child: CustomPaint(
                        size: Size(double.infinity,
                            (budget.effectiveHeight * .25).clamp(88, 220)),
                        painter: _TracePainter(
                            points,
                            _isPaused
                                ? AppColor.inkSubtle
                                : AppColor.brandBright))),
                const SizedBox(height: 12),
                Row(children: [
                  metric('Duration', _formatDuration(_secondsElapsed)),
                  Container(width: 1, height: 40, color: AppColor.line),
                  metric(
                      'Speed',
                      ready
                          ? '${_currentSpeedKmh.toStringAsFixed(0)} km/h'
                          : '—')
                ]),
                const SizedBox(height: 24),
                Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        color: AppColor.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColor.hairline)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Icon(Icons.directions_car_outlined,
                                color: AppColor.brand),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text(
                                    vehicle?.displayName ?? 'Select a vehicle',
                                    style: AppType.bodyStrong
                                        .copyWith(color: AppColor.ink)))
                          ]),
                          if (start != null)
                            Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                    [
                                      MaterialLocalizations.of(context)
                                          .formatMediumDate(start),
                                      TimeOfDay.fromDateTime(start)
                                          .format(context),
                                      if (origin != null &&
                                          origin.isNotEmpty &&
                                          origin != 'Current GPS Location')
                                        origin
                                    ].join(' · '),
                                    style: AppType.secondary
                                        .copyWith(color: muted))),
                          const Divider(height: 24, color: AppColor.line),
                          Text(tax,
                              style: AppType.bodyStrong
                                  .copyWith(color: AppColor.brand)),
                          const SizedBox(height: 4),
                          Text(
                              isLogbook
                                  ? 'After parking, check both odometer readings, destination and trip purpose. GPS distance is an estimate.'
                                  : 'After parking, check the destination and record why you travelled for work.',
                              style: AppType.secondary.copyWith(color: muted)),
                        ])),
              ])),
        ));
  }
}

class _TracePainter extends CustomPainter {
  final List<Position> points;
  final Color color;
  _TracePainter(this.points, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final paint = Paint()..color = AppColor.line;
    for (double x = centre.dx % 16; x < size.width; x += 16) {
      for (double y = centre.dy % 16; y < size.height; y += 16) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
    var end = centre;
    if (points.length > 1) {
      final first = points.first;
      final factor = math.cos(first.latitude * math.pi / 180);
      Offset project(Position p) => Offset(
          (p.longitude - first.longitude) * factor,
          first.latitude - p.latitude);
      var bounds = Rect.fromPoints(Offset.zero, Offset.zero);
      for (final p in points) {
        final v = project(p);
        bounds = bounds.expandToInclude(Rect.fromPoints(v, v));
      }
      final scale = math.min(
          math.max(0, size.width - 48) / math.max(bounds.width, .00025),
          (size.height - 40) / math.max(bounds.height, .00025));
      Offset fit(Position p) => centre + (project(p) - bounds.center) * scale;
      final path = Path()..addPolygon(points.map(fit).toList(), false);
      paint
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: .13)
        ..strokeWidth = 12;
      canvas.drawPath(path, paint);
      canvas.drawPath(
          path,
          paint
            ..color = color
            ..strokeWidth = 4);
      canvas.drawCircle(
          fit(first),
          5,
          paint
            ..style = PaintingStyle.fill
            ..color = AppColor.ink);
      end = fit(points.last);
    } else {
      for (final radius in [24.0, 40.0]) {
        canvas.drawCircle(
            centre,
            radius,
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = color.withValues(alpha: .24));
      }
    }
    if (points.isEmpty) return;
    canvas.drawCircle(
        end,
        17,
        paint
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: .2));
    canvas.drawCircle(end, 9, paint..color = AppColor.surface);
    canvas.drawCircle(end, 6, paint..color = color);
  }

  @override
  bool shouldRepaint(_TracePainter old) =>
      old.color != color ||
      old.points.length != points.length ||
      old.points.lastOrNull != points.lastOrNull;
}

class _DriveExitSheet extends StatelessWidget {
  final double distanceKm;
  final String durationText;

  const _DriveExitSheet({
    required this.distanceKm,
    required this.durationText,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.xxl, S.md, S.xxl, S.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.24),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: S.xl),
            Text(
              'Drive in progress',
              textAlign: TextAlign.center,
              style: AppType.titleSmall.copyWith(color: AppColor.onNavy),
            ),
            const SizedBox(height: S.xs),
            Text(
              '${distanceKm.toStringAsFixed(1)} km · $durationText recorded',
              textAlign: TextAlign.center,
              style: AppType.body.copyWith(
                color: AppColor.onNavyMuted,
                fontFeatures: AppType.tabular,
              ),
            ),
            const SizedBox(height: S.xxl),
            TactilePrimaryButton(
              label: 'Keep tracking in background',
              leadingIcon: Icons.keyboard_arrow_down_rounded,
              baseColor: AppColor.brand,
              onPressed: () => Navigator.of(context).pop('keep'),
            ),
            const SizedBox(height: S.sm),
            Text(
              'GPS stays on while you use other apps',
              textAlign: TextAlign.center,
              style: AppType.secondary.copyWith(
                color: AppColor.onNavyMuted,
              ),
            ),
            const SizedBox(height: S.lg),
            Center(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.red400,
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.lg,
                    vertical: S.sm,
                  ),
                ),
                onPressed: () => Navigator.of(context).pop('discard'),
                icon: const Icon(LucideIcons.trash2, size: 16),
                label: Text(
                  'Discard drive',
                  style: AppType.bodyStrong.copyWith(color: AppColor.red400),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
