import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/tracking/location_permission_service.dart';
import '../../../state/app_state.dart';
import '../dashboard/widgets/hardware_bluetooth_modal_sheet.dart';

/// Checks actual permission again after returning from system settings.
class TrackingSetupScreen extends StatefulWidget {
  const TrackingSetupScreen({super.key});
  @override
  State<TrackingSetupScreen> createState() => _TrackingSetupScreenState();
}

class _TrackingSetupScreenState extends State<TrackingSetupScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    try {
      await context.read<AppState>().refreshLocationPermission();
    } catch (_) {}
  }

  Future<void> _request(bool background) async {
    setState(() => _busy = true);
    final service = LocationPermissionService();
    try {
      final status = await service.checkStatus();
      if (status == AppLocationPermissionStatus.serviceDisabled) {
        await service.openLocationSettings();
      } else if (status == AppLocationPermissionStatus.deniedForever ||
          background) {
        // Background access is a separate, explicit settings action. The OS
        // may not offer a second runtime prompt on all supported versions.
        await service.openAppSettings();
      } else {
        await service.requestForegroundPermission();
      }
      await _refresh();
    } catch (_) {
      if (mounted) {
        AppToast.show(context, 'Couldn’t check location access. Try again.',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestAllInOne() async {
    setState(() => _busy = true);
    final service = LocationPermissionService();
    try {
      final current = await service.checkStatus();
      if (current == AppLocationPermissionStatus.serviceDisabled) {
        await service.openLocationSettings();
      } else if (current == AppLocationPermissionStatus.deniedForever) {
        await service.openAppSettings();
      } else {
        await service.requestAutoTrackingBundle();
      }
      await _refresh();
    } catch (_) {
      if (mounted) {
        AppToast.show(context, 'Couldn’t check location access. Try again.',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final status = state.locationPermissionStatus;
    final background = status == AppLocationPermissionStatus.grantedBackground;
    final foreground =
        background || status == AppLocationPermissionStatus.grantedForeground;
    final paired =
        state.primaryVehicle?.bluetoothDeviceName?.isNotEmpty ?? false;
    return Scaffold(
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        backgroundColor: AppColor.canvas,
        elevation: 0,
        centerTitle: false,
        title: const Text('Auto-tracking', style: AppType.title),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.brand,
              foregroundColor: AppColor.onNavy,
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: _busy
                ? null
                : () {
                    if (!background) {
                      _requestAllInOne();
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
            child: Text(background ? 'Done' : 'Enable auto-tracking'),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: [
            Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                    color: AppColor.surfaceNavy,
                    borderRadius: BorderRadius.circular(22)),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                          backgroundColor: background
                              ? AppColor.positiveTint
                              : AppColor.brandTint,
                          child: Icon(
                              background
                                  ? Icons.check_rounded
                                  : Icons.navigation_rounded,
                              color: background
                                  ? AppColor.positiveStrong
                                  : AppColor.brand)),
                      const SizedBox(height: 16),
                      Text(
                          background
                              ? 'Ready to log drives'
                              : 'Log drives hands-free',
                          style:
                              AppType.titleSmall.copyWith(color: Colors.white)),
                      const SizedBox(height: 6),
                      Text(
                          'Detect trips in the background, then review and tag them when you’re ready.',
                          style:
                              AppType.secondary.copyWith(color: Colors.white)),
                    ])),
            const SizedBox(height: 16),
            // Card 1: Primary Toggle
            Card(
              margin: EdgeInsets.zero,
              color: AppColor.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: AppColor.hairline),
              ),
              child: SwitchListTile(
                key: const ValueKey('tracking-enable-all-btn'),
                title: const Text('Auto-tracking', style: AppType.section),
                subtitle: Text(
                  background ? 'Recording automatically' : 'Tap to turn on',
                  style: AppType.secondary,
                ),
                value: background,
                onChanged: _busy
                    ? null
                    : (enable) {
                        if (enable) {
                          _requestAllInOne();
                        } else {
                          LocationPermissionService().openAppSettings();
                        }
                      },
              ),
            ),
            const SizedBox(height: 12),

            // Card 2: Progressive Disclosure Permissions Checklist
            Card(
              margin: EdgeInsets.zero,
              color: AppColor.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: AppColor.hairline),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: background
                    ? const Row(
                        children: [
                          Icon(Icons.check_circle,
                              color: AppColor.positiveStrong, size: 20),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Location & background permissions ready',
                              style: AppType.bodyStrong,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _permissionRow(
                            title: '1. Location access',
                            subtitle: foreground
                                ? 'Granted'
                                : status ==
                                        AppLocationPermissionStatus
                                            .serviceDisabled
                                    ? 'Location services off'
                                    : 'Required',
                            done: foreground,
                            actionLabel: foreground
                                ? null
                                : (status ==
                                        AppLocationPermissionStatus
                                            .serviceDisabled
                                    ? 'Settings'
                                    : 'Allow'),
                            onTap: _busy || foreground
                                ? null
                                : () => _request(false),
                          ),
                          const Divider(height: 16, color: AppColor.hairline),
                          _permissionRow(
                            title: '2. Background access',
                            subtitle: background
                                ? 'Granted'
                                : defaultTargetPlatform ==
                                        TargetPlatform.android
                                    ? 'Allow all the time'
                                    : 'Set Location to Always',
                            done: background,
                            actionLabel:
                                (!foreground || background) ? null : 'Settings',
                            onTap: _busy || !foreground || background
                                ? null
                                : () => _request(true),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 12),

            // Card 3: Car Bluetooth (Optional)
            Card(
              margin: EdgeInsets.zero,
              color: AppColor.surface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: AppColor.hairline),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Car Bluetooth (optional)',
                              style: AppType.cardTitle),
                        ),
                        if (paired)
                          const Icon(Icons.check_circle,
                              color: AppColor.positiveStrong, size: 18),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      paired
                          ? state.primaryVehicle!.bluetoothDeviceName!
                          : 'Boosts accuracy for your ute',
                      style: AppType.secondary,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () async {
                                    await HardwareBluetoothModalSheet.show(
                                        context, state);
                                    await _refresh();
                                  },
                            child: Text(paired ? 'Change' : 'Pair Bluetooth'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          key: const ValueKey('tracking-no-bluetooth-btn'),
                          onPressed: _busy
                              ? null
                              : () {
                                  if (paired) {
                                    state.updatePrimaryVehicleBluetoothDevice(
                                        null);
                                  }
                                  AppToast.show(
                                    context,
                                    background
                                        ? 'Location and motion recording is on'
                                        : 'Location and motion selected',
                                    isError: false,
                                  );
                                  if (Navigator.of(context).canPop()) {
                                    Navigator.of(context).pop();
                                  }
                                },
                          child: const Text('No Bluetooth'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _permissionRow({
    required String title,
    required String subtitle,
    required bool done,
    String? actionLabel,
    VoidCallback? onTap,
  }) =>
      Row(
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            color: done ? AppColor.positiveStrong : AppColor.inkMuted,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.bodyStrong),
                Text(subtitle, style: AppType.secondary),
              ],
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onTap,
              child: Text(actionLabel),
            ),
        ],
      );
}
