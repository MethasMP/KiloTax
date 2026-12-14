import 'dart:async';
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

  LiveDriveController get _controller => widget.appState.liveDriveController;
  int get _secondsElapsed => _controller.secondsElapsed;
  double get _distanceKm => _controller.distanceKm;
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
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      widget.appState.updateLiveDriveDistance(
        _distanceKm,
        currentPosition: _controller.lastPosition,
      );
    }
  }

  Future<void> _initRealGpsTracking() async {
    final permissionService = LocationPermissionService();
    final status = await permissionService.requestForegroundPermission();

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
          ),
        );
      } catch (e, stack) {
        debugPrint(
            '[TripLiveTracking] Warning acquiring initial GPS position: $e\n$stack');
      }
    }

    if (!widget.appState.isDriving) {
      widget.appState.startLiveDrive(
        startPosition: initialPos,
        originAddress: widget.originAddress,
        purpose: widget.initialPurpose,
      );
    }

    await widget.appState.startOrResumeLiveTracking(initialPosition: initialPos);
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
    HapticFeedback.heavyImpact();
    final trip = await widget.appState
        .finishLiveDriveForReviewWithEnrichment(distanceKm: _distanceKm);
    if (!mounted) return;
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
    final vehicle = widget.appState.primaryVehicle;
    final isLogbook = vehicle?.taxMethod == TaxMethod.logbook;
    final rate = widget.appState.activeTaxRule.centsPerKmRate;
    final rateCents = (rate * 100).round();

    final statusColor = _isPaused
        ? AppColor.attentionStrong
        : (_isGpsLocked ? AppColor.positiveBright : AppColor.attentionStrong);
    final statusLabel = _isPaused ? 'Trip paused' : _gpsStatusMessage;

    final taxBadgeLabel = isLogbook
        ? 'ATO Logbook · 12-week log'
        : (_distanceKm >= 0.05
            ? 'ATO ${rateCents}c/km · Est. \$${(_distanceKm * rate).toStringAsFixed(2)}'
            : 'ATO ${rateCents}c/km · Ready to log');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleExitRequest();
      },
      child: Scaffold(
        backgroundColor: AppColor.surfaceNavy,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stackActions =
                  AppTextScale.bodyScale(context) >= 1.3 ||
                      constraints.maxWidth < 320;
              final pauseButton = OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 54),
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.md,
                    vertical: S.md,
                  ),
                  backgroundColor: _isPaused
                      ? AppColor.attention.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.06),
                  side: BorderSide(
                    color: _isPaused
                        ? AppColor.attentionStrong.withValues(alpha: 0.7)
                        : Colors.white.withValues(alpha: 0.14),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  _controller.togglePause();
                },
                icon: Icon(
                  _isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  color: _isPaused
                      ? AppColor.attentionTintStrong
                      : AppColor.onNavy,
                ),
                label: Text(
                  _isPaused ? 'Resume' : 'Pause',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.cardTitle.copyWith(
                    color: _isPaused
                        ? AppColor.attentionTintStrong
                        : AppColor.onNavy,
                  ),
                ),
              );
              final finishButton = TactilePrimaryButton(
                label: 'Finish trip',
                leadingIcon: LucideIcons.flag,
                baseColor: AppColor.positive,
                onPressed: _finishDrive,
              );

              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.xxl, vertical: S.md),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - S.md * 2)
                        .clamp(0.0, double.infinity),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Minimise drive',
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: AppColor.onNavy,
                              size: 28,
                            ),
                            onPressed: _handleExitRequest,
                          ),
                          Expanded(
                            child: Center(
                              child: GestureDetector(
                                onTap:
                                    _isPaused ? null : _handleGpsDiagnosticTap,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: S.md, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppColor.navyRaised,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: statusColor.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      RepaintBoundary(
                                        child: _isPaused
                                            ? Container(
                                                width: 8,
                                                height: 8,
                                                decoration: BoxDecoration(
                                                  color: statusColor,
                                                  shape: BoxShape.circle,
                                                ),
                                              )
                                            : FadeTransition(
                                                opacity: _pulseController,
                                                child: Container(
                                                  width: 8,
                                                  height: 8,
                                                  decoration: BoxDecoration(
                                                    color: statusColor,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              ),
                                      ),
                                      const SizedBox(width: S.sm),
                                      Flexible(
                                        child: Text(
                                          statusLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: AppType.eyebrow.copyWith(
                                            color: AppColor.onNavy,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 48),
                        ],
                      ),
                      const SizedBox(height: S.xl),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _distanceKm.toStringAsFixed(2),
                              style: AppType.metricXL.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColor.onNavy.withValues(
                                  alpha: _isPaused ? 0.5 : 1.0,
                                ),
                                letterSpacing: -2,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(height: S.labelGap),
                          Text(
                            _isPaused ? 'KILOMETRES · PAUSED' : 'KILOMETRES',
                            textAlign: TextAlign.center,
                            style: AppType.secondary.copyWith(
                              color: AppColor.onNavyMuted,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: S.xl),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: S.lg, vertical: S.sm),
                            decoration: BoxDecoration(
                              color: isLogbook
                                  ? AppColor.navyRaised
                                  : AppColor.positive.withValues(alpha: 0.16),
                              borderRadius: R.cardR,
                              border: Border.all(
                                color: isLogbook
                                    ? AppColor.navyLine
                                    : AppColor.positiveBright
                                        .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isLogbook
                                      ? LucideIcons.bookOpen
                                      : LucideIcons.trendingUp,
                                  color: isLogbook
                                      ? AppColor.onNavyMuted
                                      : AppColor.positiveBright,
                                  size: 16,
                                ),
                                const SizedBox(width: S.sm),
                                Flexible(
                                  child: Text(
                                    taxBadgeLabel,
                                    style: AppType.bodyStrong.copyWith(
                                      color: AppColor.onNavy,
                                      fontFeatures: AppType.tabular,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: S.xl),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: S.lg, vertical: S.lg),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: R.cardR,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        _formatDuration(_secondsElapsed),
                                        textAlign: TextAlign.center,
                                        style: AppType.titleSmall.copyWith(
                                          color: AppColor.onNavy,
                                          fontFeatures: AppType.tabular,
                                        ),
                                      ),
                                      const SizedBox(height: S.xxs),
                                      Text(
                                        'Duration',
                                        textAlign: TextAlign.center,
                                        style: AppType.navLabel.copyWith(
                                          color: AppColor.onNavyMuted,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  height: 28,
                                  width: 1,
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: S.sm),
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        '${_currentSpeedKmh.toStringAsFixed(0)} km/h',
                                        textAlign: TextAlign.center,
                                        style: AppType.titleSmall.copyWith(
                                          color: AppColor.onNavy,
                                          fontFeatures: AppType.tabular,
                                        ),
                                      ),
                                      const SizedBox(height: S.xxs),
                                      Text(
                                        'Speed',
                                        textAlign: TextAlign.center,
                                        style: AppType.navLabel.copyWith(
                                          color: AppColor.onNavyMuted,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: S.xxl),
                          if (stackActions)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                finishButton,
                                const SizedBox(height: S.sm),
                                pauseButton,
                              ],
                            )
                          else
                            Row(
                              children: [
                                Expanded(child: pauseButton),
                                const SizedBox(width: 14),
                                Expanded(flex: 2, child: finishButton),
                              ],
                            ),
                          const SizedBox(height: S.sm),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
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
