import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_typography.dart';
import '../../services/tracking/location_permission_service.dart';
import 'app_bottom_sheet.dart';
import 'tactile_primary_button.dart';

/// Modal dialog educating the user on the benefits of "Always Allow" (Background Tracking)
/// Compliant with Apple App Store Guideline 5.1.1 and Google Play Location Policy
class LocationEscalationDialog extends StatelessWidget {
  final VoidCallback onDismissManualMode;
  final VoidCallback onGranted;

  const LocationEscalationDialog({
    super.key,
    required this.onDismissManualMode,
    required this.onGranted,
  });

  static Future<bool> show(
    BuildContext context, {
    required VoidCallback onDismissManualMode,
    required VoidCallback onGranted,
  }) async {
    final result = await AppBottomSheet.show<bool>(
      context,
      builder: (ctx) => LocationEscalationDialog(
        onDismissManualMode: onDismissManualMode,
        onGranted: onGranted,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      decoration: const BoxDecoration(
        color: AppColor.surfaceNavy,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColor.navyLine)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 24),

          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColor.positive.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border:
                    Border.all(color: AppColor.positive.withValues(alpha: 0.3)),
              ),
              child: const Icon(LucideIcons.radio,
                  color: AppColor.positive, size: 30),
            ),
          ),
          const SizedBox(height: 18),

          Text(
            'Enable Background Auto-Tracking',
            textAlign: TextAlign.center,
            style: AppType.titleSmall.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 10),

          Text(
            'To automatically record your 12-week ATO logbook whenever you connect to your vehicle—even if your phone stays in your pocket—select "Always Allow" in the next prompt.',
            textAlign: TextAlign.center,
            style: AppType.body.copyWith(
              color: AppColor.navy300,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 22),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColor.navyRaised,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColor.navyLine),
            ),
            child: Column(
              children: [
                _buildPillarRow(
                  icon: LucideIcons.shieldCheck,
                  title: 'Zero ATO Audit Gaps',
                  subtitle:
                      'Never lose claimable mileage by forgetting to open the app.',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Divider(color: AppColor.navyLine, height: 1),
                ),
                _buildPillarRow(
                  icon: LucideIcons.batteryCharging,
                  title: 'Battery-Optimised Geofencing',
                  subtitle:
                      'GPS only triggers when motion and Bluetooth align.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          TactilePrimaryButton(
            label: 'Set Location to "Always Allow"',
            baseColor: AppColor.positive,
            onPressed: () async {
              HapticFeedback.mediumImpact();
              final status = await LocationPermissionService()
                  .requestBackgroundEscalation();
              if (context.mounted) {
                Navigator.of(context).pop(true);
                if (status == AppLocationPermissionStatus.grantedBackground) {
                  onGranted();
                } else if (status ==
                    AppLocationPermissionStatus.deniedForever) {
                  await LocationPermissionService().openAppSettings();
                }
              }
            },
          ),
          const SizedBox(height: 12),

          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: AppColor.navy300,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: () {
              Navigator.of(context).pop(false);
              onDismissManualMode();
            },
            child: Text(
              'Keep Manual 1-Tap Tracking',
              style: AppType.bodyStrong.copyWith(color: AppColor.navy300),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPillarRow({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColor.positive),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppType.secondary.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppType.navLabel.copyWith(
                  color: AppColor.navy300,
                  fontWeight: FontWeight.w400,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
