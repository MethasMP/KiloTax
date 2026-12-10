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
    final Color pillBg =
        isAtoReady ? AppColor.positiveTint : AppColor.attentionTint;
    final Color pillBorder =
        isAtoReady ? AppColor.positiveTintStrong : AppColor.attentionTintStrong;
    final Color pillInk =
        isAtoReady ? AppColor.positiveInk : AppColor.attentionInk;
    final IconData pillIcon =
        isAtoReady ? LucideIcons.circleCheck : LucideIcons.circleAlert;
    final String label =
        statusLabel ?? (isAtoReady ? 'ATO Ready' : 'Needs Review');

    return Container(
      padding: const EdgeInsets.all(S.md),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Row(
        children: [
          _ReceiptThumbnail(
            imagePath: hasImage ? receiptImagePath! : null,
            onTap: onTapThumbnail,
          ),
          const SizedBox(width: S.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.sm,
                    vertical: S.xs,
                  ),
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: R.chipR,
                    border: Border.all(color: pillBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(pillIcon, size: 14, color: pillInk),
                      const SizedBox(width: S.xs),
                      Flexible(
                        child: Text(
                          label,
                          style: AppType.eyebrow.copyWith(
                            color: pillInk,
                            letterSpacing: 0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: S.xs),
                Text(
                  hasImage ? 'Tap receipt to zoom' : 'No receipt attached',
                  style: AppType.secondary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (onRetakeReceipt != null)
            IconButton(
              onPressed: onRetakeReceipt,
              tooltip: hasImage ? 'Replace receipt' : 'Add receipt',
              style: IconButton.styleFrom(
                backgroundColor: AppColor.surfaceMuted,
                foregroundColor: AppColor.inkMuted,
                shape: RoundedRectangleBorder(borderRadius: R.controlR),
              ),
              icon: Icon(
                hasImage ? LucideIcons.refreshCw : LucideIcons.camera,
                size: 18,
              ),
            ),
        ],
      ),
    );
  }
}

class _ReceiptThumbnail extends StatelessWidget {
  final String? imagePath;
  final VoidCallback? onTap;

  const _ReceiptThumbnail({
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
      child: imagePath == null
          ? const Center(
              child: Icon(
                LucideIcons.receipt,
                size: 22,
                color: AppColor.inkSubtle,
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  File(imagePath!),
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
      label: imagePath == null ? 'Add receipt photo' : 'View receipt photo',
      child: InkWell(
        onTap: onTap,
        borderRadius: R.controlR,
        child: content,
      ),
    );
  }
}
