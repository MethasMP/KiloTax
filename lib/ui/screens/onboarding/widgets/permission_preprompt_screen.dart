import 'package:flutter/material.dart';

import '../../../../core/layout/app_text_scale.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../widgets/layout/adaptive_action_page.dart';
import '../../../widgets/tactile_primary_button.dart';

class PermissionPrepromptScreen extends StatefulWidget {
  final Future<void> Function() onEnableTracking;
  final VoidCallback onSkipOrManual;

  const PermissionPrepromptScreen({
    super.key,
    required this.onEnableTracking,
    required this.onSkipOrManual,
  });

  @override
  State<PermissionPrepromptScreen> createState() =>
      _PermissionPrepromptScreenState();
}

class _PermissionPrepromptScreenState extends State<PermissionPrepromptScreen> {
  bool _isRequesting = false;

  Future<void> _handleEnable() async {
    if (_isRequesting) return;
    setState(() => _isRequesting = true);
    try {
      await widget.onEnableTracking();
    } finally {
      if (mounted) setState(() => _isRequesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      footerPadding: const EdgeInsets.fromLTRB(S.xxl, S.sm, S.xxl, S.md),
      bottomAction: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TactilePrimaryButton(
            label: _isRequesting
                ? 'Enabling...'
                : 'Enable automatic tracking',
            onPressed: _isRequesting ? null : _handleEnable,
            trailingIcon: Icons.arrow_forward_rounded,
          ),
          const SizedBox(height: S.sm),
          Center(
            child: TextButton(
              onPressed: _isRequesting ? null : widget.onSkipOrManual,
              child: Text(
                'I’ll log trips manually instead',
                style: AppType.body.copyWith(
                  color: AppColor.inkMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
      bodyBuilder: (context, budget) {
        final compact = budget.isCompact;
        final badgeSize = compact ? 60.0 : 76.0;
        final bulletGap = compact ? S.md : S.lg;

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: S.xxl,
            vertical: compact ? S.md : S.xl,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: badgeSize,
                  height: badgeSize,
                  decoration: BoxDecoration(
                    color: AppColor.brand.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.location_on_rounded,
                    size: compact ? 30 : 38,
                    color: AppColor.brand,
                  ),
                ),
              ),
              SizedBox(height: compact ? S.md : S.xl),
              const DisplayTextClamp(
                child: Text(
                  'Automatic Trip Logging',
                  style: AppType.title,
                  textAlign: TextAlign.center,
                ),
              ),
              SizedBox(height: compact ? S.sm : S.md),
              Text(
                'Allow location and motion access so KiloClaim records your drives from site to site automatically.',
                style: AppType.secondary.copyWith(fontWeight: FontWeight.w500),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: compact ? S.lg : S.xxl),
              _buildBullet(
                icon: Icons.shield_outlined,
                title: 'Trip records for review',
                description:
                    'Each trip fills in your distance and route automatically. Tap once to confirm if it was for work.',
              ),
              SizedBox(height: bulletGap),
              _buildBullet(
                icon: Icons.directions_car_outlined,
                title: 'Select "Always Allow"',
                description:
                    'Lets the app log trips in the background while your phone stays in your pocket.',
              ),
              SizedBox(height: bulletGap),
              _buildBullet(
                icon: Icons.battery_charging_full_outlined,
                title: 'Battery-Optimised Motion Sensors',
                description:
                    'GPS turns on only when your vehicle moves and turns off when you park.',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBullet({
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(S.sm),
          decoration: BoxDecoration(
            color: AppColor.surface,
            borderRadius: R.controlR,
            border: Border.all(color: AppColor.line),
          ),
          child: Icon(icon, size: 20, color: AppColor.ink),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppType.cardTitle.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: S.xxs),
              Text(
                description,
                style: AppType.secondary,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
