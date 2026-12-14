import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/layout/viewport_budget.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/vehicle_expense.dart';
import '../../../../services/ocr/receipt_intelligence_service.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/layout/keyboard_inset_padding.dart';
import '../../../widgets/tactile_primary_button.dart';

/// Modal bottom sheet for splitting a receipt between work/vehicle and
/// personal line items while reconciling against the receipt total and GST.
class ReceiptSplitSheet extends StatefulWidget {
  final double totalReceiptAmount;
  final double? receiptGstAmount;
  final ExpenseCategory defaultCategory;
  final List<ReceiptAllocation> initialAllocations;
  final bool readOnly;
  final ValueChanged<List<ReceiptAllocation>>? onChanged;

  const ReceiptSplitSheet({
    super.key,
    required this.totalReceiptAmount,
    required this.defaultCategory,
    required this.initialAllocations,
    this.receiptGstAmount,
    this.readOnly = false,
    this.onChanged,
  });

  static Future<List<ReceiptAllocation>?> show(
    BuildContext context, {
    required double totalReceiptAmount,
    required ExpenseCategory defaultCategory,
    required List<ReceiptAllocation> initialAllocations,
    double? receiptGstAmount,
    bool readOnly = false,
    ValueChanged<List<ReceiptAllocation>>? onChanged,
  }) {
    return AppBottomSheet.show<List<ReceiptAllocation>>(
      context,
      builder: (_) => AppBottomSheet(
        showDragHandle: true,
        padding: EdgeInsets.zero,
        child: ReceiptSplitSheet(
          totalReceiptAmount: totalReceiptAmount,
          receiptGstAmount: receiptGstAmount,
          defaultCategory: defaultCategory,
          initialAllocations: initialAllocations,
          readOnly: readOnly,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  State<ReceiptSplitSheet> createState() => _ReceiptSplitSheetState();
}

class _ReceiptSplitSheetState extends State<ReceiptSplitSheet> {
  final ReceiptIntelligenceService _receiptIntelligence =
      const ReceiptIntelligenceService();

  late List<ReceiptAllocation> _allocations =
      List<ReceiptAllocation>.of(widget.initialAllocations);
  int _revision = 0;

  void _emitChange() {
    widget.onChanged?.call(List<ReceiptAllocation>.unmodifiable(_allocations));
  }

  String? get _allocationError => VehicleExpense(
        id: 'review',
        vehicleId: '',
        amount: widget.totalReceiptAmount,
        gstAmount: widget.receiptGstAmount,
        category: widget.defaultCategory,
        date: DateTime.now(),
        allocations: _allocations,
      ).allocationError;

  void _changeAllocation(
    int index, {
    String? description,
    double? amount,
    double? gst,
    bool clearGst = false,
    AllocationPurpose? purpose,
    ExpenseCategory? category,
  }) {
    final old = _allocations[index];
    setState(() {
      _allocations[index] = ReceiptAllocation(
        description: description ?? old.description,
        amount: amount ?? old.amount,
        gstAmount: clearGst ? null : gst ?? old.gstAmount,
        purpose: purpose ?? old.purpose,
        category: category ?? old.category,
      );
    });
    _emitChange();
  }

  double? _proportionalGstFor(ReceiptAllocation item) {
    final totalGst = widget.receiptGstAmount;
    if (totalGst == null || totalGst <= 0 || widget.totalReceiptAmount <= 0) {
      return null;
    }
    if (!item.amount.isFinite || item.amount <= 0) return null;
    return (totalGst * (item.amount / widget.totalReceiptAmount));
  }

  @override
  Widget build(BuildContext context) {
    final totalReceiptAmount = widget.totalReceiptAmount;
    final allocatedTotal = _allocations.fold<double>(
      0.0,
      (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0),
    );
    final work = _allocations
        .where((l) => l.purpose == AllocationPurpose.work)
        .fold<double>(
          0.0,
          (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0),
        );
    final private = _allocations
        .where((l) => l.purpose == AllocationPurpose.private)
        .fold<double>(
          0.0,
          (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0),
        );
    final unresolved = _allocations
        .where((l) => l.purpose == AllocationPurpose.unresolved)
        .fold<double>(
          0.0,
          (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0),
        );

    final totalCents = (totalReceiptAmount * 100).round();
    final allocatedCents = (allocatedTotal * 100).round();
    final differenceCents = totalCents - allocatedCents;
    final remainingDiff = differenceCents / 100.0;
    final isBalanced = _allocations.isNotEmpty && differenceCents == 0;
    final allocationError = _allocationError;

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final budget = ViewportBudget.fromConstraints(context, constraints);
          final maxSheetHeight = budget.maxHeight.isFinite
              ? math.max(280.0, budget.maxHeight * 0.85)
              : 640.0;

          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            child: KeyboardInsetPadding(
              basePadding: const EdgeInsets.fromLTRB(S.lg, 0, S.lg, S.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'What belongs to work / vehicle?',
                          style: AppType.cardTitle,
                        ),
                      ),
                      if (_allocations.isNotEmpty) ...[
                        const SizedBox(width: S.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: S.sm,
                            vertical: S.xs,
                          ),
                          decoration: BoxDecoration(
                            color: isBalanced
                                ? AppColor.positiveTint
                                : AppColor.attentionTint,
                            borderRadius: R.chipR,
                          ),
                          child: Text(
                            isBalanced
                                ? 'Balanced 100%'
                                : (remainingDiff > 0
                                    ? 'Rem: \$${remainingDiff.toStringAsFixed(2)}'
                                    : 'Exceeded: \$${(-remainingDiff).toStringAsFixed(2)}'),
                            style: AppType.navLabel.copyWith(
                              fontWeight: FontWeight.w700,
                              color: isBalanced
                                  ? AppColor.positiveInk
                                  : AppColor.attentionInk,
                            ),
                          ),
                        ),
                      ],
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(
                          LucideIcons.x,
                          size: 20,
                          color: AppColor.inkMuted,
                        ),
                        onPressed: () =>
                            Navigator.of(context).pop(_allocations),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.xs),
                  const Text(
                    'Keep the full receipt. Separate personal purchases before calculating business use.',
                    style: AppType.secondary,
                  ),
                  const SizedBox(height: S.md),
                  Flexible(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: S.sm,
                            runSpacing: S.sm,
                            children: [
                              ActionChip(
                                key: const ValueKey('preset-100-work'),
                                avatar: const Icon(
                                  Icons.business_center,
                                  size: 16,
                                ),
                                label: const Text('100% Work'),
                                backgroundColor: _allocations.length == 1 &&
                                        _allocations.first.purpose ==
                                            AllocationPurpose.work
                                    ? AppColor.positiveTint
                                    : AppColor.surfaceMuted,
                                onPressed: widget.readOnly
                                    ? null
                                    : () {
                                        setState(() {
                                          _allocations = [
                                            ReceiptAllocation(
                                              description: widget
                                                  .defaultCategory.displayName,
                                              amount: totalReceiptAmount,
                                              purpose: AllocationPurpose.work,
                                              category: widget.defaultCategory,
                                            ),
                                          ];
                                          _revision++;
                                        });
                                        _emitChange();
                                      },
                              ),
                              ActionChip(
                                key: const ValueKey('preset-split-snack'),
                                avatar: const Icon(
                                  Icons.remove_circle_outline,
                                  size: 16,
                                ),
                                label: const Text('Exclude private items'),
                                backgroundColor: AppColor.surfaceMuted,
                                onPressed: widget.readOnly
                                    ? null
                                    : () {
                                        setState(() {
                                          final defaultWork =
                                              (totalReceiptAmount > 10)
                                                  ? (totalReceiptAmount - 10)
                                                  : totalReceiptAmount;
                                          final defaultPrivate =
                                              totalReceiptAmount - defaultWork;
                                          _allocations = [
                                            ReceiptAllocation(
                                              description: 'Work items',
                                              amount: double.parse(
                                                defaultWork.toStringAsFixed(2),
                                              ),
                                              purpose: AllocationPurpose.work,
                                              category: widget.defaultCategory,
                                            ),
                                            ReceiptAllocation(
                                              description:
                                                  'Personal items (Drink/Food/Etc)',
                                              amount: double.parse(
                                                defaultPrivate
                                                    .toStringAsFixed(2),
                                              ),
                                              purpose:
                                                  AllocationPurpose.private,
                                            ),
                                          ];
                                          _revision++;
                                        });
                                        _emitChange();
                                      },
                              ),
                              if (_allocations.isNotEmpty)
                                ActionChip(
                                  key: const ValueKey('preset-clear-splits'),
                                  avatar: const Icon(Icons.refresh, size: 16),
                                  label: const Text('Reset'),
                                  backgroundColor: AppColor.surfaceMuted,
                                  onPressed: widget.readOnly
                                      ? null
                                      : () {
                                          setState(() {
                                            _allocations = [];
                                            _revision++;
                                          });
                                          _emitChange();
                                        },
                                ),
                            ],
                          ),
                          if (_allocations.isEmpty) ...[
                            const SizedBox(height: S.lg),
                            OutlinedButton.icon(
                              icon: const Icon(LucideIcons.split, size: 16),
                              label: const Text(
                                'Separate work and private items',
                              ),
                              onPressed: widget.readOnly
                                  ? null
                                  : () {
                                      setState(() {
                                        _allocations = [
                                          ReceiptAllocation(
                                            description: 'Receipt items',
                                            amount: totalReceiptAmount,
                                            purpose:
                                                AllocationPurpose.unresolved,
                                            category: widget.defaultCategory,
                                          ),
                                        ];
                                        _revision++;
                                      });
                                      _emitChange();
                                    },
                            ),
                          ],
                          if (_allocations.isNotEmpty) ...[
                            const SizedBox(height: S.lg),
                            ClipRRect(
                              borderRadius: R.chipR,
                              child: SizedBox(
                                height: 8,
                                child: Row(
                                  children: [
                                    if (work > 0 && totalReceiptAmount > 0)
                                      Expanded(
                                        flex: ((work / totalReceiptAmount) *
                                                100)
                                            .round()
                                            .clamp(1, 100),
                                        child: Container(
                                          color: AppColor.positive,
                                        ),
                                      ),
                                    if (private > 0 && totalReceiptAmount > 0)
                                      Expanded(
                                        flex: ((private / totalReceiptAmount) *
                                                100)
                                            .round()
                                            .clamp(1, 100),
                                        child: Container(
                                          color: AppColor.inkMuted,
                                        ),
                                      ),
                                    if ((unresolved > 0 || remainingDiff > 0) &&
                                        totalReceiptAmount > 0)
                                      Expanded(
                                        flex: (((unresolved +
                                                        math.max(
                                                            0.0, remainingDiff)) /
                                                    totalReceiptAmount) *
                                                100)
                                            .round()
                                            .clamp(1, 100),
                                        child: Container(
                                          color: AppColor.attention,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: S.sm),
                            Wrap(
                              spacing: S.md,
                              runSpacing: S.xs,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Work: \$${work.toStringAsFixed(2)}',
                                  style: AppType.navLabel
                                      .copyWith(color: AppColor.positiveInk),
                                ),
                                Text(
                                  'Personal: \$${private.toStringAsFixed(2)}',
                                  style: AppType.navLabel
                                      .copyWith(color: AppColor.inkMuted),
                                ),
                                if (unresolved > 0)
                                  Text(
                                    'Unresolved: \$${unresolved.toStringAsFixed(2)}',
                                    style: AppType.navLabel
                                        .copyWith(color: AppColor.attentionInk),
                                  ),
                                Text(
                                  'Total: \$${totalReceiptAmount.toStringAsFixed(2)}',
                                  style: AppType.navLabel.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColor.ink,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          for (var i = 0; i < _allocations.length; i++) ...[
                            const Divider(height: 28, color: AppColor.hairline),
                            TextFormField(
                              key: ValueKey(
                                'allocation-description-$i-$_revision',
                              ),
                              initialValue: _allocations[i].description,
                              enabled: !widget.readOnly,
                              decoration: InputDecoration(
                                labelText: 'Item ${i + 1} Name',
                              ),
                              onChanged: (v) =>
                                  _changeAllocation(i, description: v),
                            ),
                            const SizedBox(height: S.md),
                            TextFormField(
                              key: ValueKey('allocation-amount-$i-$_revision'),
                              initialValue: _allocations[i].amount > 0
                                  ? _allocations[i].amount.toStringAsFixed(2)
                                  : '',
                              enabled: !widget.readOnly,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              style: AppType.cardNumeric,
                              decoration: InputDecoration(
                                labelText: 'Item amount (AUD)',
                                prefixText: '\$ ',
                                hintText: '0.00',
                                hintStyle:
                                    AppType.numericHint(AppType.cardNumeric),
                              ),
                              onChanged: (v) => _changeAllocation(
                                i,
                                amount:
                                    double.tryParse(v.replaceAll(',', '').trim()) ??
                                        double.nan,
                              ),
                            ),
                            const SizedBox(height: S.md),
                            DropdownButtonFormField<AllocationPurpose>(
                              key: ValueKey('allocation-purpose-$i'),
                              initialValue: _allocations[i].purpose,
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Use'),
                              items: const [
                                DropdownMenuItem(
                                  value: AllocationPurpose.work,
                                  child: Text('Vehicle / work'),
                                ),
                                DropdownMenuItem(
                                  value: AllocationPurpose.private,
                                  child: Text('Personal — excluded'),
                                ),
                                DropdownMenuItem(
                                  value: AllocationPurpose.unresolved,
                                  child: Text('Not sure — excluded'),
                                ),
                              ],
                              onChanged: widget.readOnly
                                  ? null
                                  : (v) {
                                      if (v != null) {
                                        _changeAllocation(i, purpose: v);
                                      }
                                    },
                            ),
                            if (_allocations[i].purpose !=
                                    AllocationPurpose.private &&
                                _receiptIntelligence.isLikelyPersonalItem(
                                  _allocations[i].description,
                                )) ...[
                              const SizedBox(height: S.sm),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: ActionChip(
                                  key: ValueKey('mark-private-chip-$i'),
                                  avatar: const Icon(
                                    Icons.person_outline,
                                    size: 16,
                                    color: AppColor.inkMuted,
                                  ),
                                  label: const Text('Mark as private'),
                                  backgroundColor: AppColor.surfaceMuted,
                                  onPressed: widget.readOnly
                                      ? null
                                      : () {
                                          HapticFeedback.mediumImpact();
                                          _changeAllocation(
                                            i,
                                            purpose: AllocationPurpose.private,
                                          );
                                        },
                                ),
                              ),
                            ],
                            if (_allocations[i].purpose ==
                                AllocationPurpose.work) ...[
                              const SizedBox(height: S.md),
                              DropdownButtonFormField<ExpenseCategory>(
                                key: ValueKey('allocation-category-$i'),
                                initialValue: _allocations[i].category ??
                                    widget.defaultCategory,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Item category',
                                ),
                                items: ExpenseCategory.values
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c,
                                        child: Text(c.displayName),
                                      ),
                                    )
                                    .toList(),
                                onChanged: widget.readOnly
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          _changeAllocation(i, category: v);
                                        }
                                      },
                              ),
                            ],
                            const SizedBox(height: S.md),
                            TextFormField(
                              key: ValueKey('allocation-gst-$i-$_revision'),
                              initialValue:
                                  _allocations[i].gstAmount?.toStringAsFixed(2) ??
                                      '',
                              enabled: !widget.readOnly,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Item GST (if shown)',
                                hintText: _proportionalGstFor(_allocations[i]) !=
                                        null
                                    ? 'Proportional: \$${_proportionalGstFor(_allocations[i])!.toStringAsFixed(2)}'
                                    : 'Leave blank if unknown',
                              ),
                              onChanged: (v) => _changeAllocation(
                                i,
                                clearGst: v.trim().isEmpty,
                                gst:
                                    double.tryParse(v.replaceAll(',', '').trim()) ??
                                        double.nan,
                              ),
                            ),
                            if (_allocations.length > 1)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 16),
                                  label: const Text('Remove item'),
                                  onPressed: widget.readOnly
                                      ? null
                                      : () {
                                          setState(() {
                                            _allocations.removeAt(i);
                                            _revision++;
                                          });
                                          _emitChange();
                                        },
                                ),
                              ),
                          ],
                          if (_allocations.isNotEmpty) ...[
                            const SizedBox(height: S.md),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    key: const ValueKey('add-receipt-item'),
                                    icon: const Icon(Icons.add, size: 16),
                                    label: const Text('Add item'),
                                    onPressed: widget.readOnly
                                        ? null
                                        : () {
                                            setState(() {
                                              _allocations.add(
                                                const ReceiptAllocation(
                                                  description: '',
                                                  amount: 0,
                                                  purpose: AllocationPurpose
                                                      .unresolved,
                                                ),
                                              );
                                            });
                                            _emitChange();
                                          },
                                  ),
                                ),
                                if (remainingDiff > 0) ...[
                                  const SizedBox(width: S.sm),
                                  Expanded(
                                    child: FilledButton.tonalIcon(
                                      key: const ValueKey(
                                        'auto-balance-remaining',
                                      ),
                                      icon: const Icon(
                                        Icons.auto_fix_high,
                                        size: 16,
                                      ),
                                      label: Text(
                                        '+\$${remainingDiff.toStringAsFixed(2)} Personal',
                                      ),
                                      onPressed: widget.readOnly
                                          ? null
                                          : () {
                                              setState(() {
                                                _allocations.add(
                                                  ReceiptAllocation(
                                                    description:
                                                        'Personal remaining balance',
                                                    amount: remainingDiff,
                                                    purpose: AllocationPurpose
                                                        .private,
                                                  ),
                                                );
                                              });
                                              _emitChange();
                                            },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: S.sm),
                            Text(
                              allocationError ??
                                  'Items balance perfectly with receipt total.',
                              style: AppType.secondary.copyWith(
                                fontWeight: FontWeight.w600,
                                color: allocationError == null
                                    ? AppColor.positiveInk
                                    : AppColor.criticalInk,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: S.md),
                  TactilePrimaryButton(
                    label: 'Done',
                    leadingIcon: LucideIcons.check,
                    baseColor: AppColor.brand,
                    onPressed: () => Navigator.of(context).pop(_allocations),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
