import 'dart:async';
import 'package:flutter/cupertino.dart';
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
          'Location services are turned off. Please turn on GPS.',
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
          'Location permission is required for live trip tracking.',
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
          'Location access is blocked. Please enable it in Settings.',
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
      AppToast.show(context, 'No distance recorded yet', isError: true);
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) =>
          TripDetectionScreen(appState: widget.appState, detectedTrip: trip),
    ));
  }

  void _disposeRecording() {
    // Recording stream is owned by AppState.liveDriveController and stopped via endLiveDrive().
  }

  /// Leaving mid-recording: prompt the user whether to keep recording in background,
  /// discard, or end and save.
  Future<void> _handleExitRequest() async {
    final hasData = _secondsElapsed > 0 || _distanceKm > 0.05;
    if (!hasData) {
      _disposeRecording();
      widget.appState.endLiveDrive();
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final choice = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Drive in progress'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8.0),
          child: Text(
            '${_distanceKm.toStringAsFixed(1)} km recorded over ${_formatDuration(_secondsElapsed)}.\n\nYou can keep recording in the background, discard this drive, or end & save now.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop('keep'),
            child: const Text('Keep in background'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop('discard'),
            child: const Text('Discard'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('End & save'),
          ),
        ],
      ),
    );
    if (!mounted) return;

    if (choice == 'save') {
      await _finishDrive();
      return;
    }
    if (choice == 'discard') {
      _disposeRecording();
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleExitRequest();
      },
      child: Scaffold(
        backgroundColor: AppColor.surfaceNavy,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon:
                const Icon(Icons.close_rounded, color: Colors.white, size: 24),
            onPressed: _handleExitRequest,
          ),
          title: Text(
            'Live Hardware GPS Tracking',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.cardTitle.copyWith(
              color: Colors.white,
            ),
          ),
          centerTitle: true,
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stackActions =
                  AppTextScale.bodyScale(context) >= 1.3 ||
                      constraints.maxWidth < 320;
              final pauseButton = OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.md,
                    vertical: S.md,
                  ),
                  side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.3)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  _controller.togglePause();
                },
                icon: Icon(
                    _isPaused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    color: Colors.white),
                label: Text(
                  _isPaused ? 'Resume' : 'Pause',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.body.copyWith(
                      color: Colors.white, fontWeight: FontWeight.w600),
                ),
              );
              final finishButton = TactilePrimaryButton(
                label: 'Finish Drive',
                leadingIcon: LucideIcons.flag,
                baseColor: AppColor.positive,
                onPressed: _finishDrive,
              );

              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.xxl, vertical: S.lg),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - S.lg * 2)
                        .clamp(0.0, double.infinity),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: _handleGpsDiagnosticTap,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: S.md, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _isGpsLocked
                                  ? AppColor.positive.withValues(alpha: 0.5)
                                  : AppColor.attentionStrong
                                      .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              RepaintBoundary(
                                child: FadeTransition(
                                  opacity: _pulseController,
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: _isGpsLocked
                                          ? AppColor.positive
                                          : AppColor.attentionStrong,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: S.sm),
                              Flexible(
                                child: Text(
                                  _gpsStatusMessage,
                                  textAlign: TextAlign.center,
                                  style: AppType.eyebrow.copyWith(
                                    color: Colors.white,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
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
                                color: Colors.white,
                                letterSpacing: -2,
                                fontFeatures: AppType.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(height: S.labelGap),
                          Text(
                            'KILOMETRES · GPS ESTIMATE',
                            textAlign: TextAlign.center,
                            style: AppType.secondary.copyWith(
                              color: AppColor.line,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: S.xxl),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: S.lg, vertical: S.sm),
                            decoration: BoxDecoration(
                              color: isLogbook
                                  ? AppColor.surfaceNavy.withValues(alpha: 0.2)
                                  : AppColor.positive.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: isLogbook
                                      ? AppColor.surfaceNavy
                                          .withValues(alpha: 0.5)
                                      : AppColor.positive
                                          .withValues(alpha: 0.5)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isLogbook
                                      ? LucideIcons.bookOpen
                                      : LucideIcons.trendingUp,
                                  color: isLogbook
                                      ? AppColor.surfaceMuted
                                      : AppColor.positive,
                                  size: 16,
                                ),
                                const SizedBox(width: S.sm),
                                Flexible(
                                  child: Text(
                                    isLogbook
                                        ? 'Logbook Substantiation Drive'
                                        : 'Review work purpose after this drive',
                                    style: AppType.bodyStrong.copyWith(
                                      color: Colors.white,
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
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.1)),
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
                                          color: Colors.white,
                                          fontFeatures: AppType.tabular,
                                        ),
                                      ),
                                      const SizedBox(height: S.xxs),
                                      Text(
                                        'Duration',
                                        textAlign: TextAlign.center,
                                        style: AppType.navLabel.copyWith(
                                          color: AppColor.line,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  height: 30,
                                  width: 1,
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: S.sm),
                                  color: Colors.white.withValues(alpha: 0.15),
                                ),
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        '${_currentSpeedKmh.toStringAsFixed(0)} km/h',
                                        textAlign: TextAlign.center,
                                        style: AppType.titleSmall.copyWith(
                                          color: Colors.white,
                                          fontFeatures: AppType.tabular,
                                        ),
                                      ),
                                      const SizedBox(height: S.xxs),
                                      Text(
                                        'Hardware Speed',
                                        textAlign: TextAlign.center,
                                        style: AppType.navLabel.copyWith(
                                          color: AppColor.line,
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
                          const SizedBox(height: S.md),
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
