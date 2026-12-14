import '../../../../core/layout/app_text_scale.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../services/tracking/location_permission_service.dart';
import '../../../../state/app_state.dart';
import '../../onboarding/widgets/permission_preprompt_screen.dart';
import '../../tracking/tracking_setup_screen.dart';

/// Home shows the next drive mode. The ledger uses the compact control.
class AutoTrackingStatusPill extends StatelessWidget {
  final AppState appState;
  final Vehicle? vehicle;
  final Key pillKey;
  final bool showStatusIcon;
  final bool compactLabel;
  final bool dashboard;

  const AutoTrackingStatusPill({
    super.key,
    required this.appState,
    this.vehicle,
    this.pillKey = const ValueKey('home-auto-tracking-pill'),
    this.showStatusIcon = false,
    this.compactLabel = false,
    this.dashboard = false,
  });

  Future<void> _handleTap(BuildContext context, bool needsPermission) async {
    AppHaptic.light();
    if (!needsPermission) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const TrackingSetupScreen(),
        ),
      );
      return;
    }

    final navigator = Navigator.of(context);
    await navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (routeContext) => PermissionPrepromptScreen(
          onEnableTracking: () async {
            final service = LocationPermissionService();
            final status = await service.requestAutoTrackingBundle();
            await appState.refreshLocationPermission();
            if (!routeContext.mounted) return;
            final routeNav = Navigator.of(routeContext);
            routeNav.pop();
            if (status != AppLocationPermissionStatus.grantedBackground) {
              routeNav.push(
                MaterialPageRoute<void>(
                  builder: (_) => const TrackingSetupScreen(),
                ),
              );
            }
          },
          onSkipOrManual: () {
            if (routeContext.mounted) {
              Navigator.of(routeContext).pop();
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = appState.locationPermissionStatus ==
        AppLocationPermissionStatus.grantedBackground;
    final warningActive = background &&
        (!appState.isPreciseLocationEnabled || appState.isLowPowerModeActive);
    final isHealthy = background && !warningActive;
    final carBt = (vehicle ?? appState.primaryVehicle)?.bluetoothDeviceName;
    final hasBt = carBt != null && carBt.isNotEmpty;
    final btConnected = hasBt && appState.isBluetoothLinked;

    if (dashboard) {
      final status = appState.locationPermissionStatus;
      final prompt = status == AppLocationPermissionStatus.denied ||
          status == AppLocationPermissionStatus.grantedForeground;
      final (title, detail, action) = switch (status) {
        AppLocationPermissionStatus.denied => (
            'Manual mode',
            'Auto-tracking is off',
            'Set up'
          ),
        AppLocationPermissionStatus.grantedForeground => (
            'App open only',
            'Allow background location',
            'Set up'
          ),
        AppLocationPermissionStatus.deniedForever => (
            'Manual mode',
            'Location access blocked',
            'Settings'
          ),
        AppLocationPermissionStatus.serviceDisabled => (
            'Location is off',
            'Turn on location services',
            'Settings'
          ),
        _ when !appState.isPreciseLocationEnabled => (
            'Limited accuracy',
            'Precise location is off',
            'Check'
          ),
        _ when appState.isLowPowerModeActive => (
            'Low Power Mode',
            'Tracking may pause',
            'Check'
          ),
        _ when btConnected => ('Auto-tracking on', 'Connected to $carBt', ''),
        _ => ('Auto-tracking on', 'Background location allowed', ''),
      };
      return _DriveModeBar(
          key: pillKey,
          title: title,
          detail: detail,
          action: action,
          healthy: isHealthy,
          warning: !prompt && !isHealthy,
          onTap: () => _handleTap(context, prompt));
    }

    final String label;
    if (!background) {
      label =
          compactLabel ? 'Auto-tracking: Off' : 'Auto-tracking off · Turn on';
    } else if (!appState.isPreciseLocationEnabled) {
      label = 'Precise location off · Fix';
    } else if (appState.isLowPowerModeActive) {
      label = 'Low Power Mode · Check';
    } else if (compactLabel && hasBt) {
      label = 'Auto-tracking: Ready';
    } else if (btConnected) {
      label = 'Auto-tracking · $carBt';
    } else {
      label = 'Auto-tracking on';
    }

    final Color bg =
        isHealthy ? AppColor.positiveTint : AppColor.attentionTintSoft;
    final Color border = isHealthy
        ? AppColor.positive.withValues(alpha: 0.20)
        : AppColor.attention.withValues(alpha: 0.28);
    final Color dotColor =
        isHealthy ? AppColor.positiveBright : AppColor.attention;
    final Color textColor =
        isHealthy ? AppColor.positiveInk : AppColor.attentionInk;

    return Align(
      widthFactor: 1,
      alignment: Alignment.centerLeft,
      child: Material(
        key: pillKey,
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: R.sheetR,
          onTap: () => _handleTap(context, !background),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: S.huge),
            child: Center(
              widthFactor: 1.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: R.sheetR,
                  border: Border.all(color: border),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.md,
                    vertical: S.xs + S.xxs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showStatusIcon)
                        Icon(
                          !background
                              ? LucideIcons.bluetoothOff
                              : LucideIcons.radio,
                          size: 14,
                          color: textColor,
                        )
                      else
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: dotColor.withValues(alpha: 0.25),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: dotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(width: S.xs + S.xxs),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: compactLabel ? null : 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.secondary.copyWith(
                            color: textColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: S.xs),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 13,
                        color: textColor.withValues(alpha: 0.75),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DriveModeBar extends StatelessWidget {
  const _DriveModeBar(
      {super.key,
      required this.title,
      required this.detail,
      required this.action,
      required this.healthy,
      required this.warning,
      required this.onTap});
  final String title, detail, action;
  final bool healthy, warning;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final color = healthy
        ? AppColor.positiveBright
        : warning
            ? AppColor.attention
            : AppColor.brandBright;
    final text =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: AppType.bodyStrong.copyWith(color: AppColor.onNavy)),
      Text(detail,
          style: AppType.secondary.copyWith(color: AppColor.onNavyMuted)),
    ]);
    final control = action.isEmpty
        ? const Icon(LucideIcons.chevronRight,
            color: AppColor.onNavyMuted, size: 18)
        : DecoratedBox(
            decoration:
                BoxDecoration(color: AppColor.onNavy, borderRadius: R.sheetR),
            child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.lg, vertical: S.sm),
                child: Text(action,
                    style: AppType.secondary.copyWith(
                        color: AppColor.ink, fontWeight: FontWeight.w700))));
    final large = AppTextScale.isAccessibility(context);
    return Semantics(
        button: true,
        child: Material(
            color: AppColor.navyRaised,
            child: InkWell(
                onTap: onTap,
                child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: S.lg, vertical: S.md),
                    child: Row(children: [
                      if (!large) ...[
                        AnimatedContainer(
                            duration:
                                AppMotion.respecting(context, AppMotion.state),
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: color.withValues(alpha: .14),
                                border: Border.all(
                                    color: color.withValues(alpha: .48))),
                            child:
                                Stack(alignment: Alignment.center, children: [
                              Icon(
                                  healthy
                                      ? LucideIcons.radio
                                      : warning
                                          ? LucideIcons.locateOff
                                          : LucideIcons.carFront,
                                  color: AppColor.onNavy,
                                  size: 21),
                              Positioned(
                                  right: 0,
                                  bottom: 1,
                                  child: Container(
                                      width: 13,
                                      height: 13,
                                      decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: color,
                                          border: Border.all(
                                              width: 2,
                                              color: AppColor.navyRaised)))),
                            ])),
                        const SizedBox(width: S.md),
                      ],
                      Expanded(
                          child: large
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                      text,
                                      const SizedBox(height: S.sm),
                                      control
                                    ])
                              : text),
                      if (!large) ...[const SizedBox(width: S.sm), control],
                    ])))));
  }
}
