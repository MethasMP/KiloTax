import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../widgets/layout/keyboard_inset_padding.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/tracking/hardware_bluetooth_service.dart';
import '../../../../services/tracking/location_permission_service.dart';
import '../../../../state/app_state.dart';
import '../../../widgets/app_bottom_sheet.dart';

/// Dynamic Hardware Bluetooth Modal Sheet
/// Interacts with real Bluetooth antenna, BLE devices, and connected Audio Routes
class HardwareBluetoothModalSheet extends StatefulWidget {
  final AppState appState;

  const HardwareBluetoothModalSheet({super.key, required this.appState});

  static Future<void> show(BuildContext context, AppState appState) {
    HapticFeedback.selectionClick();
    return AppBottomSheet.show(
      context,
      backgroundColor: AppColor.surface,
      builder: (sheetCtx) => HardwareBluetoothModalSheet(appState: appState),
    );
  }

  @override
  State<HardwareBluetoothModalSheet> createState() =>
      _HardwareBluetoothModalSheetState();
}

class _HardwareBluetoothModalSheetState
    extends State<HardwareBluetoothModalSheet> {
  final HardwareBluetoothService _bluetoothService = HardwareBluetoothService();

  List<HardwareBluetoothDevice> _devices = [];
  bool _isScanning = false;
  StreamSubscription? _scanSub;

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanSub = null;
    _bluetoothService.stopScan();
    super.dispose();
  }

  void _startScan() {
    setState(() {
      _isScanning = true;
    });

    _scanSub?.cancel();
    _scanSub = _bluetoothService
        .continuousRadarStream(
          preferredVehicleMake: widget.appState.primaryVehicle?.make,
          filterAutomotiveOnly: true,
        )
        .listen(
      (devices) {
        if (mounted) {
          setState(() {
            _devices = devices;
          });
        }
      },
      onDone: () {
        if (mounted) {
          setState(() {
            _isScanning = false;
          });
        }
      },
      onError: (err) {
        if (mounted) {
          setState(() {
            _isScanning = false;
          });
        }
      },
    );
  }

  void _selectDevice(String deviceName, {String? bluetoothUuid}) {
    HapticFeedback.mediumImpact();
    widget.appState.updatePrimaryVehicleBluetoothDevice(
      deviceName,
      bluetoothUuid: bluetoothUuid,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = widget.appState.primaryVehicle;
    final currentBt = vehicle?.bluetoothDeviceName ?? '';

    return SafeArea(
      child: KeyboardInsetPadding(
        basePadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColor.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColor.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(LucideIcons.bluetooth,
                        color: AppColor.surfaceNavy, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hardware Bluetooth Link',
                          style: AppType.cardTitle.copyWith(
                              fontWeight: FontWeight.w800,
                              color: AppColor.surfaceNavy),
                        ),
                        Text(
                          'Detects in-car Bluetooth, CarPlay & BLE devices',
                          style: AppType.navLabel.copyWith(
                              fontWeight: FontWeight.w400,
                              color: AppColor.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: _isScanning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: AppColor.surfaceNavy),
                          )
                        : const Icon(LucideIcons.refreshCw,
                            size: 18, color: AppColor.surfaceNavy),
                    onPressed: _isScanning ? null : _startScan,
                    tooltip: 'Rescan Bluetooth',
                  ),
                ],
              ),
              const SizedBox(height: 18),

              StreamBuilder<BluetoothAdapterState>(
                stream: FlutterBluePlus.adapterState,
                builder: (context, snapshot) {
                  final adapterState = snapshot.data;
                  final isOff = adapterState == BluetoothAdapterState.off;
                  final isUnauthorized =
                      adapterState == BluetoothAdapterState.unauthorized;
                  if (!isOff && !isUnauthorized) {
                    return const SizedBox.shrink();
                  }
                  final isAndroid =
                      defaultTargetPlatform == TargetPlatform.android;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColor.attentionTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColor.attention),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.bluetoothOff,
                          size: 20,
                          color: AppColor.attentionStrong,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isUnauthorized
                                    ? 'Bluetooth permission needed'
                                    : 'Bluetooth is off',
                                style: AppType.bodyStrong.copyWith(
                                  color: AppColor.attentionStrong,
                                ),
                              ),
                              Text(
                                isAndroid
                                    ? 'Turn on Bluetooth to find your car'
                                    : 'Turn on Bluetooth in Settings to find your car',
                                style: AppType.secondary,
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            if (isAndroid && isOff) {
                              await FlutterBluePlus.turnOn();
                              if (mounted) _startScan();
                            } else {
                              await LocationPermissionService()
                                  .openAppSettings();
                            }
                          },
                          child: Text(
                            isAndroid && isOff ? 'Turn on' : 'Settings',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              if (_devices.isNotEmpty) ...[
                Text(
                  'DETECTED HARDWARE & AUDIO DEVICES',
                  style: AppType.eyebrow.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColor.inkMuted,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                ..._devices.map((d) {
                  final isSelected = currentBt == d.name;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColor.surfaceMuted
                          : AppColor.surfaceSunken,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color:
                            isSelected ? AppColor.surfaceNavy : AppColor.line,
                      ),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 2),
                      leading: Icon(
                        d.isAudioRoute
                            ? LucideIcons.speaker
                            : LucideIcons.bluetooth,
                        size: 18,
                        color: AppColor.surfaceNavy,
                      ),
                      title: Text(
                        d.name,
                        style: AppType.bodyStrong.copyWith(
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          color:
                              isSelected ? AppColor.surfaceNavy : AppColor.ink,
                        ),
                      ),
                      subtitle: Text(
                        d.isAudioRoute
                            ? 'Active Connected Audio Route'
                            : 'Bluetooth Low Energy Hardware',
                        style: AppType.navLabel.copyWith(
                          fontWeight: FontWeight.w400,
                          color: isSelected
                              ? AppColor.surfaceNavy
                              : AppColor.inkMuted,
                        ),
                      ),
                      trailing: isSelected
                          ? const Icon(LucideIcons.checkCircle2,
                              size: 18, color: AppColor.surfaceNavy)
                          : const Icon(Icons.arrow_forward_ios_rounded,
                              size: 12, color: AppColor.inkMuted),
                      onTap: () => _selectDevice(
                        d.name,
                        bluetoothUuid: d.id.startsWith('audio_') ? null : d.id,
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 14),
              ] else ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceSunken,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColor.line),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        _isScanning
                            ? LucideIcons.radar
                            : LucideIcons.bluetoothOff,
                        size: 28,
                        color:
                            _isScanning ? AppColor.surfaceNavy : AppColor.inkMuted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _isScanning
                            ? 'Scanning for Car Bluetooth & Audio...'
                            : 'No Bluetooth Devices Found Nearby',
                        style: AppType.secondary.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColor.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isScanning
                            ? 'Turn on your vehicle ignition or audio system'
                            : 'Ensure Bluetooth is enabled in your device Settings',
                        textAlign: TextAlign.center,
                        style: AppType.navLabel.copyWith(
                            fontWeight: FontWeight.w400,
                            color: AppColor.inkMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (defaultTargetPlatform == TargetPlatform.iOS) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceNavy.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: AppColor.surfaceNavy.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(LucideIcons.zap,
                          size: 16, color: AppColor.surfaceNavy),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pro Tip: 100% Reliable iOS Wakeup',
                              style: AppType.navLabel.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColor.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Open Apple Shortcuts → Automation → "+" → CarPlay / Bluetooth Connects → Run "Start KiloClaim Trip" immediately.',
                              style: AppType.navLabel.copyWith(
                                fontWeight: FontWeight.w400,
                                color: AppColor.inkMuted,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (currentBt.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    widget.appState.updatePrimaryVehicleBluetoothDevice(null);
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(LucideIcons.unlink,
                      size: 16, color: AppColor.critical),
                  label: const Text(
                    'Disconnect Bluetooth',
                    style: TextStyle(
                        color: AppColor.critical, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
