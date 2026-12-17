import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/layout/viewport_budget.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/receipts/receipt_inbox_service.dart';

/// Compact 3-line draft card for [ReceiptInboxScreen] two-lane triage
/// (Ready vs Needs Review vs Failed).
class ReceiptInboxDraftCard extends StatelessWidget {
  final ReceiptDraft draft;
  final bool isSelected;
  final bool showSelection;
  final VoidCallback? onTap;
  final ValueChanged<bool?>? onSelectionChanged;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;
  final String? linkedTripLabel;
  final String? atoAbrLabel;

  const ReceiptInboxDraftCard({
    super.key,
    required this.draft,
    this.isSelected = false,
    this.showSelection = false,
    this.onTap,
    this.onSelectionChanged,
    this.onRetry,
    this.onDiscard,
    this.linkedTripLabel,
    this.atoAbrLabel,
  });

  static final DateFormat _dateFormat = DateFormat('d MMM');

  String? get _thumbnailPath {
    if (draft.pagePaths.isNotEmpty) {
      final first = draft.pagePaths.first.trim();
      if (first.isNotEmpty) return first;
    }
    final single = draft.expense.receiptPath?.trim();
    if (single != null && single.isNotEmpty) return single;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final expense = draft.expense;
    final isFailed = draft.state == ReceiptDraftState.failed;
    final isNonReceipt =
        !isFailed && draft.suspectedNonReceipt && !draft.extractionReviewed;
    final isReady = !isFailed &&
        !isNonReceipt &&
        draft.state == ReceiptDraftState.ready &&
        draft.issues.isEmpty;
    final merchant = (expense.supplier ?? '').trim().isNotEmpty
        ? expense.supplier!.trim()
        : (isFailed
            ? 'Unreadable receipt'
            : isNonReceipt
                ? 'Not a receipt?'
                : 'Unknown merchant');
    final currency = expense.currency ?? 'AUD';
    final prefix = currency == 'AUD' ? r'$' : '$currency ';
    final amountText = expense.amount > 0
        ? '$prefix${expense.amount.toStringAsFixed(2)}'
        : '--';
    final displayDate = draft.purchaseDate ?? expense.date;
    final dateText = _dateFormat.format(displayDate);
    final categoryText = expense.category.displayName;
    final pill = _buildStatusPill(
      isFailed: isFailed,
      isNonReceipt: isNonReceipt,
      isReady: isReady,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final budget = ViewportBudget.fromConstraints(context, constraints);
        final stackHeader = budget.isNarrow ||
            budget.isAccessibilityText ||
            amountText.length > 9;

        return Material(
          color: isSelected ? AppColor.brandTint : AppColor.surface,
          borderRadius: R.cardR,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: R.cardR,
            child: Container(
              padding: const EdgeInsets.all(S.md),
              decoration: BoxDecoration(
                borderRadius: R.cardR,
                border: Border.all(
                  color: isSelected
                      ? AppColor.brand
                      : (isFailed || isNonReceipt)
                          ? AppColor.criticalTintStrong
                          : AppColor.line,
                  width: isSelected ? 1.5 : 1.0,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showSelection) ...[
                    Checkbox(
                      value: isSelected,
                      onChanged: onSelectionChanged,
                      activeColor: AppColor.brand,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    const SizedBox(width: S.sm),
                  ],
                  _DraftThumbnail(
                    imagePath: _thumbnailPath,
                    isFailed: isFailed,
                    isQueued: draft.state == ReceiptDraftState.queued,
                  ),
                  const SizedBox(width: S.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (stackHeader)
                          Wrap(
                            spacing: S.sm,
                            runSpacing: S.xxs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                merchant,
                                style: AppType.cardTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                amountText,
                                style: AppType.cardNumeric,
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  merchant,
                                  style: AppType.cardTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: S.sm),
                              Text(
                                amountText,
                                style: AppType.cardNumeric,
                              ),
                            ],
                          ),
                        const SizedBox(height: S.xs),
                        Wrap(
                          spacing: S.sm,
                          runSpacing: S.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '$dateText · $categoryText',
                              style: AppType.secondary,
                            ),
                            pill,
                          ],
                        ),
                        const Divider(height: 20, color: AppColor.hairline),
                        _buildFooterLine(
                          isFailed: isFailed,
                          isNonReceipt: isNonReceipt,
                          isReady: isReady,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatusPill({
    required bool isFailed,
    required bool isNonReceipt,
    required bool isReady,
  }) {
    final String label;
    final Color bg;
    final Color fg;

    if (atoAbrLabel != null) {
      label = atoAbrLabel!;
      bg = isFailed
          ? AppColor.criticalTint
          : isReady
              ? AppColor.positiveTint
              : AppColor.attentionTint;
      fg = isFailed
          ? AppColor.criticalInk
          : isReady
              ? AppColor.positiveInk
              : AppColor.attentionInk;
    } else if (isFailed) {
      label = 'Failed';
      bg = AppColor.criticalTint;
      fg = AppColor.criticalInk;
    } else if (isNonReceipt) {
      label = 'Not a receipt?';
      bg = AppColor.criticalTint;
      fg = AppColor.criticalInk;
    } else if (isReady) {
      final hasAbn = (draft.expense.supplierAbn ?? '').trim().isNotEmpty;
      label = hasAbn ? 'Ready to save · ABN' : 'Ready to save';
      bg = AppColor.positiveTint;
      fg = AppColor.positiveInk;
    } else if (!draft.processed) {
      label = 'Queued';
      bg = AppColor.surfaceMuted;
      fg = AppColor.inkMuted;
    } else {
      label = 'Needs Review';
      bg = AppColor.attentionTint;
      fg = AppColor.attentionInk;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.sm, vertical: S.xxs),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: R.chipR,
      ),
      child: Text(
        label,
        style: AppType.eyebrow.copyWith(color: fg),
      ),
    );
  }

  Widget _buildFooterLine({
    required bool isFailed,
    required bool isNonReceipt,
    required bool isReady,
  }) {
    if (isNonReceipt) {
      return Row(
        children: [
          const Icon(
            LucideIcons.circleAlert,
            size: 13,
            color: AppColor.critical,
          ),
          const SizedBox(width: S.xs),
          Expanded(
            child: Text(
              'May not be a receipt — check or discard',
              style: AppType.secondary.copyWith(color: AppColor.criticalInk),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onDiscard != null) ...[
            const SizedBox(width: S.sm),
            TextButton.icon(
              onPressed: onDiscard,
              style: TextButton.styleFrom(
                foregroundColor: AppColor.critical,
                padding: const EdgeInsets.symmetric(horizontal: S.sm),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: const Icon(LucideIcons.trash2, size: 13),
              label: const Text('Discard'),
            ),
          ],
        ],
      );
    }

    if (isFailed) {
      final message = (draft.error ?? '').trim().isNotEmpty
          ? draft.error!.trim()
          : 'Could not read receipt. Retry or enter manually.';
      return Row(
        children: [
          const Icon(
            LucideIcons.circleAlert,
            size: 13,
            color: AppColor.critical,
          ),
          const SizedBox(width: S.xs),
          Expanded(
            child: Text(
              message,
              style: AppType.secondary.copyWith(color: AppColor.criticalInk),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: S.sm),
            TextButton.icon(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: AppColor.brand,
                padding: const EdgeInsets.symmetric(horizontal: S.sm),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: const Icon(LucideIcons.refreshCw, size: 13),
              label: const Text('Retry'),
            ),
          ],
        ],
      );
    }

    if (draft.issues.isNotEmpty) {
      final firstIssue = draft.issues.first;
      final suffix =
          draft.issues.length > 1 ? ' (+${draft.issues.length - 1})' : '';
      return Row(
        children: [
          const Icon(
            LucideIcons.triangleAlert,
            size: 13,
            color: AppColor.attentionStrong,
          ),
          const SizedBox(width: S.xs),
          Expanded(
            child: Text(
              '$firstIssue$suffix',
              style: AppType.secondary.copyWith(color: AppColor.attentionInk),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    final tripLabel = (linkedTripLabel ?? '').trim().isNotEmpty
        ? linkedTripLabel!.trim()
        : (draft.expense.linkedTripId != null ? 'Linked to work trip' : null);

    if (tripLabel != null) {
      return Row(
        children: [
          const Icon(
            LucideIcons.route,
            size: 13,
            color: AppColor.positive,
          ),
          const SizedBox(width: S.xs),
          Expanded(
            child: Text(
              tripLabel,
              style: AppType.secondary.copyWith(color: AppColor.positiveInk),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    final subtitle = draft.pagePaths.length > 1
        ? '${draft.pagePaths.length} pages attached'
        : isReady
            ? 'Ready to confirm'
            : 'Waiting for OCR';
    return Text(
      subtitle,
      style: AppType.secondary,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _DraftThumbnail extends StatelessWidget {
  final String? imagePath;
  final bool isFailed;
  final bool isQueued;

  const _DraftThumbnail({
    this.imagePath,
    required this.isFailed,
    required this.isQueued,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = imagePath != null;
    return Container(
      width: 48,
      height: 58,
      decoration: BoxDecoration(
        color: isFailed ? AppColor.criticalTint : AppColor.surfaceMuted,
        borderRadius: R.controlR,
        border: Border.all(
          color: isFailed ? AppColor.criticalTintStrong : AppColor.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasImage
          ? Image.file(
              File(imagePath!),
              cacheWidth: 192,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _StatusFallbackIcon(
                isFailed: isFailed,
                isQueued: isQueued,
              ),
            )
          : _StatusFallbackIcon(
              isFailed: isFailed,
              isQueued: isQueued,
            ),
    );
  }
}

class _StatusFallbackIcon extends StatelessWidget {
  final bool isFailed;
  final bool isQueued;

  const _StatusFallbackIcon({
    required this.isFailed,
    required this.isQueued,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Icon(
        isFailed
            ? LucideIcons.fileWarning
            : isQueued
                ? LucideIcons.clock
                : LucideIcons.receipt,
        size: 20,
        color: isFailed ? AppColor.critical : AppColor.inkSubtle,
      ),
    );
  }
}
