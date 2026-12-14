import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

/// Zone 1: Compact receipt evidence header with tappable thumbnail,
/// ATO Ready / Needs Review status pill, and a subtle retake/replace action.
class ExpenseEvidenceHeader extends StatelessWidget {
  final String? receiptImagePath;
  final bool isAtoReady;
  final String? statusLabel;
  final VoidCallback? onTapThumbnail;
  final VoidCallback? onRetakeReceipt;

  const ExpenseEvidenceHeader({
    super.key,
    this.receiptImagePath,
    required this.isAtoReady,
    this.statusLabel,
    this.onTapThumbnail,
    this.onRetakeReceipt,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasImage =
        receiptImagePath != null && receiptImagePath!.trim().isNotEmpty;
    final label =
        statusLabel ?? (isAtoReady ? 'Checks complete' : 'Needs review');
    final neutral = label == 'Draft' || label == 'Vault Only';
    final statusColor = neutral
        ? AppColor.onNavyMuted
        : isAtoReady
            ? AppColor.positiveTintStrong
            : AppColor.brandTintStrong;

    return Material(
        color: AppColor.surfaceNavy,
        borderRadius: R.cardR,
        child: Padding(
          padding: const EdgeInsets.all(S.lg),
          child: Row(children: [
            if (hasImage) ...[
              _ReceiptThumbnail(
                  key: const ValueKey('inspect-receipt-photo'),
                  imagePath: receiptImagePath!,
                  onTap: onTapThumbnail),
              const SizedBox(width: S.md),
            ],
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  Row(children: [
                    Icon(
                        neutral
                            ? LucideIcons.receipt
                            : isAtoReady
                                ? LucideIcons.circleCheck
                                : LucideIcons.circleAlert,
                        color: statusColor,
                        size: 16),
                    const SizedBox(width: S.xs),
                    Flexible(
                        child: Text(label,
                            style: AppType.secondary
                                .copyWith(color: statusColor))),
                  ]),
                  if (hasImage)
                    TextButton(
                        onPressed: onTapThumbnail,
                        style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: AppColor.onNavy),
                        child: const Text('Tap receipt to zoom'))
                  else ...[
                    const SizedBox(height: S.xs),
                    Text('No receipt attached',
                        style:
                            AppType.bodyStrong.copyWith(color: AppColor.onNavy))
                  ],
                ])),
            const SizedBox(width: S.sm),
            if (hasImage)
              IconButton(
                  tooltip: 'Replace receipt',
                  onPressed: onRetakeReceipt,
                  style: IconButton.styleFrom(
                      foregroundColor: AppColor.onNavy,
                      backgroundColor: AppColor.navyRaised),
                  icon: const Icon(LucideIcons.refreshCw, size: 18))
            else
              Flexible(
                  child: Tooltip(
                      message: 'Add receipt',
                      child: FilledButton.icon(
                          onPressed: onRetakeReceipt,
                          style: FilledButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: S.md, vertical: S.sm),
                              backgroundColor: AppColor.brandTint,
                              foregroundColor: AppColor.brand),
                          icon: const Icon(LucideIcons.camera, size: 16),
                          label: const Text('Attach receipt')))),
          ]),
        ));
  }
}

class _ReceiptThumbnail extends StatelessWidget {
  final String imagePath;
  final VoidCallback? onTap;

  const _ReceiptThumbnail({
    super.key,
    required this.imagePath,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Widget content = Container(
      width: 56,
      height: 68,
      decoration: BoxDecoration(
        color: AppColor.surfaceMuted,
        borderRadius: R.controlR,
        border: Border.all(color: AppColor.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            File(imagePath),
            cacheWidth: 240,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const Center(
              child: Icon(
                LucideIcons.imageOff,
                size: 20,
                color: AppColor.inkSubtle,
              ),
            ),
          ),
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: AppColor.surfaceNavy.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Icon(
                LucideIcons.maximize2,
                size: 10,
                color: AppColor.onNavy,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;

    return Semantics(
      button: true,
      label: 'View receipt photo',
      child: InkWell(
        onTap: onTap,
        borderRadius: R.controlR,
        child: content,
      ),
    );
  }
}
