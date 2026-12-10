import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/tracking/location_permission_service.dart';
import '../../../../state/app_state.dart';
import '../../onboarding/widgets/permission_preprompt_screen.dart';
import '../../tracking/tracking_setup_screen.dart';
import 'driving_live_ticker.dart';
import 'rescued_trip_banner.dart';

export 'driving_live_ticker.dart';
export 'hardware_bluetooth_modal_sheet.dart';

class HomeTelemetryCapsule extends StatelessWidget {
  final AppState appState;
  final bool compact;
  const HomeTelemetryCapsule(
      {super.key, required this.appState, this.compact = false});

  void _openTrackingSetup(BuildContext context) {
    AppHaptic.light();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const TrackingSetupScreen(),
      ),
    );
  }

  Future<void> _enableAllFromHome(BuildContext context) async {
    AppHaptic.light();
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
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final orphaned = appState.orphanedInFlightTrip;
          final car = appState.primaryVehicle?.bluetoothDeviceName;
          final configured = car != null && car.isNotEmpty;
          final background = appState.locationPermissionStatus ==
              AppLocationPermissionStatus.grantedBackground;
          final connected = configured && appState.isBluetoothLinked;
          final warningActive = background &&
              (!appState.isPreciseLocationEnabled ||
                  appState.isLowPowerModeActive);

          final Color dotColor;
          final String title;
          final String subtitle;

          if (!background && !configured) {
            dotColor = AppColor.brand;
            title = 'Auto-tracking is off';
            subtitle = defaultTargetPlatform == TargetPlatform.android
                ? 'Allow location all the time & physical activity so drives log automatically'
                : 'Enable Always Location & Motion so drives log automatically';
          } else if (!background) {
            dotColor = AppColor.attention;
            title = 'Location setup incomplete';
            subtitle = 'Background location access is needed';
          } else if (!appState.isPreciseLocationEnabled) {
            dotColor = AppColor.attention;
            title = 'Precise Location is off';
            subtitle =
                'Turn on Precise Location in Settings for accurate auto-tracking';
          } else if (appState.isLowPowerModeActive) {
            dotColor = AppColor.attention;
            title = 'Low Power Mode active';
            subtitle =
                'Background GPS wakeups may be delayed while battery saver is on';
          } else if (!configured) {
            dotColor = AppColor.positiveBright;
            title = 'Auto-tracking active';
            subtitle =
                'Listening for drives · Pair car Bluetooth for higher accuracy';
          } else if (!connected) {
            dotColor = AppColor.positiveBright;
            title = 'Auto-tracking active';
            subtitle = 'Waiting for $car · Drives log automatically';
          } else {
            dotColor = AppColor.positiveBright;
            title = 'Auto-tracking active';
            subtitle = 'Connected to $car · Drives log automatically';
          }

          final isActivePill = background && !warningActive;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (orphaned != null)
                RescuedTripBanner(appState: appState, orphanedTrip: orphaned),
              if (appState.isDriving)
                DrivingLiveTicker(appState: appState)
              else if (compact)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.circle, size: 10, color: dotColor),
                    title: Text(title, style: AppType.bodyStrong),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openTrackingSetup(context))
              else if (isActivePill)
                Padding(
                  padding: const EdgeInsets.only(bottom: S.lg),
                  child: Material(
                    key: const ValueKey('home-auto-detect-card'),
                    color: AppColor.positiveTint,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                      side: BorderSide(
                        color: AppColor.positiveStrong.withValues(alpha: 0.25),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _openTrackingSetup(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.lg,
                          vertical: S.md,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: S.sm),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title,
                                        style: AppType.bodyStrong.copyWith(
                                            color: AppColor.positiveStrong)),
                                    Text(subtitle, style: AppType.secondary),
                                  ]),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: AppColor.positiveStrong,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: S.lg),
                  child: Material(
                    key: const ValueKey('home-auto-detect-card'),
                    color: warningActive
                        ? AppColor.attentionTintSoft
                        : (background
                            ? AppColor.positiveTint
                            : AppColor.surfaceMuted),
                    shape: RoundedRectangleBorder(
                      borderRadius: R.cardR,
                      side: BorderSide(
                        color: warningActive
                            ? AppColor.attention.withValues(alpha: 0.35)
                            : (background
                                ? AppColor.positiveStrong
                                    .withValues(alpha: 0.25)
                                : AppColor.line),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _openTrackingSetup(context),
                      child: Padding(
                        padding: const EdgeInsets.all(S.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: S.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(title, style: AppType.bodyStrong),
                                      const SizedBox(height: S.xxs),
                                      Text(subtitle, style: AppType.secondary),
                                    ],
                                  ),
                                ),
                                if (background) ...[
                                  const SizedBox(width: S.sm),
                                  const Icon(
                                    Icons.chevron_right,
                                    size: 20,
                                    color: AppColor.inkMuted,
                                  ),
                                ],
                              ],
                            ),
                            if (!background) ...[
                              const SizedBox(height: S.md),
                              if (!configured)
                                FilledButton(
                                  key: const ValueKey(
                                      'turn-on-auto-tracking-cta'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColor.brand,
                                    foregroundColor: AppColor.onNavy,
                                    minimumSize: const Size.fromHeight(44),
                                  ),
                                  onPressed: () => _enableAllFromHome(context),
                                  child: const Text('Turn on auto-tracking'),
                                )
                              else
                                OutlinedButton(
                                  key: const ValueKey(
                                      'turn-on-auto-tracking-cta'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(44),
                                  ),
                                  onPressed: () => _enableAllFromHome(context),
                                  child: const Text('Fix location access'),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}
