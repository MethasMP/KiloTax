import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../state/app_state.dart';
import '../../trips/trip_detection_screen.dart';
import '../../trips/trip_live_tracking_screen.dart';

class DrivingLiveTicker extends StatelessWidget {
  final AppState appState;

  const DrivingLiveTicker({super.key, required this.appState});

  void _onCapsuleTap(BuildContext context) {
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TripLiveTrackingScreen(appState: appState),
      ),
    );
  }

  Future<void> _onStopDrive(BuildContext context) async {
    HapticFeedback.heavyImpact();
    final trip = await appState
        .finishLiveDriveForReviewWithEnrichment()
        .onError<StateError>((error, stack) {
      if (context.mounted) AppToast.show(context, error.message, isError: true);
      return null;
    });
    if (!context.mounted) return;
    if (trip == null && appState.activeDriveDistanceKm > 0) return;
    if (trip == null) {
      AppToast.show(context, 'No distance recorded yet', isError: true);
      return;
    }
    TripDetectionScreen.show(context, appState, trip: trip);
  }

  @override
  Widget build(BuildContext context) {
    final started = appState.activeDriveStartedAt;
    final startedLabel = started == null
        ? ''
        : 'Started ${started.hour.toString().padLeft(2, '0')}:${started.minute.toString().padLeft(2, '0')} · ';
    return Container(
      key: const ValueKey('home-active-drive'),
      margin: const EdgeInsets.only(bottom: S.lg),
      padding: S.cardPad,
      decoration: BoxDecoration(
        color: AppColor.surfaceNavy,
        borderRadius: R.sheetR,
        border: Border.all(color: AppColor.navyLine.withValues(alpha: 0.7)),
        boxShadow: AppElevation.floating,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _EqualizerBars(),
              const SizedBox(width: S.sm),
              Expanded(
                child: Text(
                  'RECORDING YOUR DRIVE',
                  style: AppType.eyebrow.copyWith(color: AppColor.onNavyMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.lg),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${appState.activeDriveDistanceKm.toStringAsFixed(1)} km',
              style: AppType.metricHero.copyWith(color: AppColor.onNavy),
            ),
          ),
          const SizedBox(height: S.xs),
          Text(
            '${startedLabel}GPS distance estimate',
            style: AppType.secondary.copyWith(
              color: AppColor.onNavyMuted,
              fontFeatures: AppType.tabular,
            ),
          ),
          const SizedBox(height: S.sm),
          Text(
            'Review the trip purpose when you finish. Your deduction is calculated after review.',
            style: AppType.secondary.copyWith(color: AppColor.onNavyMuted),
          ),
          const SizedBox(height: S.lg),
          Wrap(
            spacing: S.sm,
            runSpacing: S.sm,
            children: [
              _StopDriveButton(onStop: () => _onStopDrive(context)),
              OutlinedButton.icon(
                onPressed: () => _onCapsuleTap(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColor.onNavy,
                  side: BorderSide(
                    color: AppColor.navyLine.withValues(alpha: 0.9),
                  ),
                  shape: const StadiumBorder(),
                  minimumSize: const Size(S.huge, S.huge),
                  padding: const EdgeInsets.symmetric(horizontal: S.lg),
                ),
                icon: const Icon(LucideIcons.maximize2, size: 16),
                label: const Text('Open tracking'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Minimal Live Telemetry Status Jewel (Subtle breathing pulse instead of audio equalizer bars)
class _EqualizerBars extends StatefulWidget {
  const _EqualizerBars();

  @override
  State<_EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<_EqualizerBars>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: AppColor.positive.withValues(alpha: 0.10 + (t * 0.08)),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: AppColor.positive,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StopDriveButton extends StatelessWidget {
  final VoidCallback onStop;
  const _StopDriveButton({required this.onStop});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        onPressed: onStop,
        style: FilledButton.styleFrom(
          backgroundColor: AppColor.onNavy,
          foregroundColor: AppColor.ink,
          shape: const StadiumBorder(),
          minimumSize: const Size(S.huge, S.huge),
          padding: const EdgeInsets.symmetric(horizontal: S.lg),
        ),
        icon: const Icon(LucideIcons.square, size: 14),
        label: const Text('Finish & review'),
      );
}
