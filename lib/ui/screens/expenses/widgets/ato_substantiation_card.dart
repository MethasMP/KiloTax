import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/ocr/australian_business_register_service.dart';

class SupplierStatus extends StatelessWidget {
  final AbrEntityRecord? abrRecord;
  final bool isAbrLookupPending;
  const SupplierStatus(
      {super.key, this.abrRecord, required this.isAbrLookupPending});
  @override
  Widget build(BuildContext context) =>
      _resolveAbrBadge() ?? const SizedBox.shrink();

  Widget? _resolveAbrBadge() {
    if (isAbrLookupPending) {
      return const _StatusPill(
        icon: LucideIcons.clock,
        label: 'ABR Check Pending',
        backgroundColor: AppColor.surfaceMuted,
        foregroundColor: AppColor.inkMuted,
      );
    }
    final record = abrRecord;
    if (record == null) return null;

    if (!record.isVerified) {
      return const _StatusPill(
        icon: LucideIcons.circleX,
        label: 'ABN not verified',
        backgroundColor: AppColor.criticalTint,
        foregroundColor: AppColor.criticalInk,
      );
    }
    if (record.isGstRegistered == true) {
      return const _StatusPill(
        icon: LucideIcons.badgeCheck,
        label: 'ABR Verified · GST Registered',
        backgroundColor: AppColor.positiveTint,
        foregroundColor: AppColor.positiveInk,
      );
    }
    if (record.isGstRegistered == false) {
      return const _StatusPill(
        icon: LucideIcons.circleAlert,
        label: 'ABR Active · NOT GST Registered',
        backgroundColor: AppColor.attentionTint,
        foregroundColor: AppColor.attentionInk,
      );
    }
    return const _StatusPill(
      icon: LucideIcons.clock,
      label: 'ABR Check Pending',
      backgroundColor: AppColor.surfaceMuted,
      foregroundColor: AppColor.inkMuted,
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  const _StatusPill({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.sm, vertical: S.xs),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: R.chipR,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: S.xs),
          Flexible(
            child: Text(
              label,
              style: AppType.secondary.copyWith(
                color: foregroundColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
