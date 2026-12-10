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
    } catch (_) {
    }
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
        AppToast.show(context, 'Location check failed', isError: true);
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
        AppToast.show(context, 'Location check failed', isError: true);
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
      appBar: AppBar(title: const Text('Automatic trip setup')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
        const Text('Record trips when you drive',
            style: AppType.title),
        const SizedBox(height: 12),
        Text(
            'Automatic detection uses your location and motion, including when the app is not open. Pairing your car’s Bluetooth is optional and boosts accuracy for your ute. Review detected trips and add their purpose before relying on your records.',
            style: AppType.secondary.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: SwitchListTile(
            key: const ValueKey('tracking-enable-all-btn'),
            title: const Text('Auto-tracking',
                style: AppType.section),
            subtitle: Text(
              background
                  ? 'Active · Drives log automatically'
                  : 'Off · Enable location to log drives automatically',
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
        const SizedBox(height: 24),
        _step(
            '1. Location access',
            foreground
                ? 'Location access granted'
                : status == AppLocationPermissionStatus.serviceDisabled
                    ? 'Location services are switched off'
                    : 'Not granted',
            FilledButton(
                onPressed: _busy || foreground ? null : () => _request(false),
                child: Text(foreground
                    ? 'Granted'
                    : status == AppLocationPermissionStatus.serviceDisabled
                        ? 'Open location settings'
                        : 'Continue to location access'))),
        const SizedBox(height: 16),
        _step(
            '2. Background location',
            background
                ? 'Background access granted'
                : defaultTargetPlatform == TargetPlatform.android
                    ? 'Tap Permissions → Location → Allow all the time'
                    : 'Tap Location → Always',
            OutlinedButton(
                onPressed: _busy || !foreground || background
                    ? null
                    : () => _request(true),
                child: Text(background ? 'Granted' : 'Open app settings'))),
        const SizedBox(height: 16),
        _step(
            '3. Car Bluetooth (optional)',
            paired
                ? '${state.primaryVehicle!.bluetoothDeviceName!} · Boosts accuracy for your ute'
                : 'Boosts accuracy for your ute. Choose your car’s Bluetooth while parked, or skip if your vehicle doesn’t have Bluetooth.',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            await HardwareBluetoothModalSheet.show(
                                context, state);
                            await _refresh();
                          },
                    child: Text(paired
                        ? 'Change car connection'
                        : 'Choose car Bluetooth')),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('tracking-no-bluetooth-btn'),
                  onPressed: _busy
                      ? null
                      : () {
                          if (paired) {
                            state.updatePrimaryVehicleBluetoothDevice(null);
                          }
                          AppToast.show(
                            context,
                            background
                                ? 'GPS & Motion active'
                                : 'GPS & Motion selected',
                            isError: false,
                          );
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          }
                        },
                  child: const Text("My vehicle doesn't have Bluetooth"),
                ),
              ],
            )),
        const SizedBox(height: 24),
        Text(
            background
                ? (paired
                    ? 'Auto-tracking active with ${state.primaryVehicle!.bluetoothDeviceName!} and GPS & Motion. Detection also depends on your car connection and phone settings.'
                    : 'Auto-tracking active via GPS & Motion. Your drives log automatically — no Bluetooth required.')
                : 'Automatic setup is incomplete. You can still add trips manually.',
            style: AppType.secondary.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Back to Home')),
      ])),
    );
  }

  Widget _step(String title, String description, Widget action) => Card(
        margin: EdgeInsets.zero,
        color: AppColor.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColor.hairline)),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: AppType.section),
                const SizedBox(height: 8),
                Text(description),
                const SizedBox(height: 12),
                action
              ],
            )),
      );
}
