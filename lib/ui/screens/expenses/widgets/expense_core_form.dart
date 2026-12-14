import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

import '../../../../data/models/vehicle_expense.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/adaptive_row.dart';

extension _CategoryPresentation on ExpenseCategory {
  (String, IconData) get chip => switch (this) {
        ExpenseCategory.fuel => ('Fuel', LucideIcons.fuel),
        ExpenseCategory.toolsMaterials => (
            'Tools & materials',
            LucideIcons.hammer
          ),
        ExpenseCategory.maintenanceTyres => (
            'Service & tyres',
            LucideIcons.wrench
          ),
        ExpenseCategory.tollsParking => (
            'Tolls & parking',
            LucideIcons.milestone
          ),
        ExpenseCategory.rego => ('Registration', Icons.badge_outlined),
        ExpenseCategory.insurance => ('Insurance', Icons.shield_outlined),
        ExpenseCategory.interest => ('Interest / lease', Icons.percent_rounded),
        ExpenseCategory.otherBusiness => ('Other business', LucideIcons.tag),
      };
}

/// Zone 2: Core expense form with large Amount + GST inline inputs,
/// Merchant, Date, 1-tap Category Quick Chips, and Linked Trip pill.
/// Only fields flagged for review are visually highlighted.
class ExpenseCoreForm extends StatelessWidget {
  final TextEditingController amountController;
  final TextEditingController gstController;
  final TextEditingController merchantController;
  final String dateText;
  final VoidCallback? onTapDate;
  final ExpenseCategory selectedCategory;
  final String? currency;
  final ValueChanged<ExpenseCategory> onCategorySelected;

  final String? linkedTripLabel;
  final VoidCallback? onTapLinkedTrip;
  final VoidCallback? onClearLinkedTrip;
  final bool highlightAmount;
  final bool highlightGst;
  final bool highlightMerchant;
  final bool highlightDate;
  final bool highlightCategory;

  const ExpenseCoreForm({
    super.key,
    required this.amountController,
    required this.gstController,
    required this.merchantController,
    required this.dateText,
    this.onTapDate,
    required this.selectedCategory,
    required this.onCategorySelected,
    this.currency,
    this.linkedTripLabel,
    this.onTapLinkedTrip,
    this.onClearLinkedTrip,
    this.highlightAmount = false,
    this.highlightGst = false,
    this.highlightMerchant = false,
    this.highlightDate = false,
    this.highlightCategory = false,
  });

  Future<void> _chooseCategory(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final choice = await AppBottomSheet.show<ExpenseCategory>(context,
        builder: (ctx) => AppBottomSheet(
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  const Text('Expense category', style: AppType.section),
                  for (final group in [true, false]) ...[
                    const SizedBox(height: S.lg),
                    Text(group ? 'Vehicle costs' : 'Business costs',
                        style: AppType.bodyStrong),
                    for (final item in ExpenseCategory.values
                        .where((item) => item.isCarExpense == group))
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(item.chip.$2, size: 20),
                          title: Text(item.chip.$1),
                          selected: item == selectedCategory,
                          selectedColor: AppColor.brand,
                          trailing: item == selectedCategory
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(ctx, item)),
                  ],
                ]))));
    if (context.mounted && choice != null) onCategorySelected(choice);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: S.cardPad,
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdaptiveRow(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: _InlineMoneyField(
                  key: const ValueKey('expense-amount'),
                  label: currency == null ? 'AMOUNT' : 'AMOUNT · $currency',
                  prefix: currency == 'AUD' ? r'$ ' : null,
                  controller: amountController,
                  style: AppType.title.copyWith(fontFeatures: AppType.tabular),
                  highlighted: highlightAmount,
                ),
              ),
              const SizedBox(width: S.md),
              Expanded(
                flex: 2,
                child: _InlineMoneyField(
                  label: 'GST',
                  controller: gstController,
                  style: AppType.titleSmall
                      .copyWith(fontFeatures: AppType.tabular),
                  highlighted: highlightGst,
                ),
              ),
            ],
          ),
          const SizedBox(height: S.lg),
          _ReviewableTextField(
            key: const ValueKey('expense-merchant'),
            label: 'MERCHANT',
            hintText: 'e.g. Bunnings, BP, Repco',
            controller: merchantController,
            highlighted: highlightMerchant,
          ),
          const SizedBox(height: S.md),
          _DatePickerRow(
            key: highlightDate
                ? const ValueKey('receipt-date-needs-review')
                : null,
            dateText: dateText,
            highlighted: highlightDate,
            onTap: onTapDate,
          ),
          const SizedBox(height: S.xs),
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: S.sm,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('CATEGORY', style: AppType.eyebrow),
                  if (highlightCategory) ...[
                    const SizedBox(width: 6),
                    const _ReviewDot()
                  ]
                ]),
                TextButton.icon(
                    onPressed: () => _chooseCategory(context),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    label: Text(highlightCategory
                        ? 'Check category'
                        : 'All categories'),
                    icon: const Icon(Icons.expand_more, size: 18)),
              ]),
          Wrap(spacing: S.sm, runSpacing: S.xs, children: [
            for (final category in {
              selectedCategory,
              ExpenseCategory.fuel,
              ExpenseCategory.toolsMaterials
            })
              ChoiceChip(
                  label: Text(category.chip.$1,
                      style: AppType.secondary.copyWith(
                          color: selectedCategory == category
                              ? AppColor.onNavy
                              : AppColor.ink)),
                  avatar: Icon(category.chip.$2,
                      size: 16,
                      color: selectedCategory == category
                          ? AppColor.onNavy
                          : AppColor.ink),
                  selectedColor: AppColor.surfaceNavy,
                  backgroundColor: AppColor.surfaceMuted,
                  side: BorderSide.none,
                  showCheckmark: false,
                  selected: selectedCategory == category,
                  onSelected: (_) => onCategorySelected(category)),
          ]),
          const SizedBox(height: S.lg),
          const Text('LINKED TRIP', style: AppType.eyebrow),
          const SizedBox(height: S.sm),
          if (selectedCategory.isCarExpense && linkedTripLabel == null)
            const Text('Vehicle costs are recorded against the vehicle.',
                style: AppType.secondary)
          else
            _LinkedTripPill(
              label: linkedTripLabel,
              onTap: onTapLinkedTrip,
              onClear: onClearLinkedTrip,
            ),
        ],
      ),
    );
  }
}

class _InlineMoneyField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final TextStyle style;
  final String? prefix;
  final bool highlighted;

  const _InlineMoneyField({
    super.key,
    required this.label,
    required this.controller,
    required this.style,
    this.prefix,
    required this.highlighted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.sm),
      decoration: BoxDecoration(
        color: highlighted ? AppColor.attentionTintSoft : AppColor.surfaceMuted,
        borderRadius: R.controlR,
        border: Border.all(
          color: highlighted ? AppColor.attention : AppColor.hairline,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Flexible(child: Text(label, style: AppType.eyebrow)),
              if (highlighted) ...[
                const SizedBox(width: S.xs),
                const _ReviewDot(),
              ],
            ],
          ),
          const SizedBox(height: S.xs),
          TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            style: style,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              filled: false,
              enabledBorder: InputBorder.none,
              focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColor.brand)),
              prefixText: prefix,
              prefixStyle: style.copyWith(color: AppColor.inkSubtle),
              hintText: '0.00',
              hintStyle: AppType.numericHint(style),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewableTextField extends StatelessWidget {
  final String label;
  final String hintText;
  final TextEditingController controller;
  final bool highlighted;

  const _ReviewableTextField({
    super.key,
    required this.label,
    required this.hintText,
    required this.controller,
    required this.highlighted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.sm),
      decoration: BoxDecoration(
        color: highlighted ? AppColor.attentionTintSoft : AppColor.surfaceMuted,
        borderRadius: R.controlR,
        border: Border.all(
          color: highlighted ? AppColor.attention : AppColor.hairline,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Flexible(child: Text(label, style: AppType.eyebrow)),
              if (highlighted) ...[
                const SizedBox(width: S.xs),
                const _ReviewDot(),
              ],
            ],
          ),
          const SizedBox(height: S.xs),
          TextField(
            controller: controller,
            textCapitalization: TextCapitalization.words,
            style: AppType.bodyStrong,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              filled: false,
              enabledBorder: InputBorder.none,
              focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColor.brand)),
              hintText: hintText,
              hintStyle: AppType.body.copyWith(color: AppColor.inkSubtle),
            ),
          ),
        ],
      ),
    );
  }
}

class _DatePickerRow extends StatelessWidget {
  final String dateText;
  final bool highlighted;
  final VoidCallback? onTap;

  const _DatePickerRow({
    super.key,
    required this.dateText,
    required this.highlighted,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: R.controlR,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.md),
        decoration: BoxDecoration(
          color:
              highlighted ? AppColor.attentionTintSoft : AppColor.surfaceMuted,
          borderRadius: R.controlR,
          border: Border.all(
            color: highlighted ? AppColor.attention : AppColor.hairline,
            width: highlighted ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            const Icon(
              LucideIcons.calendar,
              size: 16,
              color: AppColor.inkMuted,
            ),
            const SizedBox(width: S.sm),
            Expanded(
              child: Text(dateText, style: AppType.bodyStrong),
            ),
            if (highlighted) ...[
              const _ReviewDot(),
              const SizedBox(width: S.sm),
            ],
            const Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: AppColor.inkSubtle,
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkedTripPill extends StatelessWidget {
  final String? label;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  const _LinkedTripPill({
    this.label,
    this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasTrip = label != null && label!.trim().isNotEmpty;

    return InkWell(
      onTap: onTap,
      borderRadius: R.controlR,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsets.symmetric(
            horizontal: S.md, vertical: hasTrip ? 0 : S.sm),
        decoration: BoxDecoration(
          color: hasTrip ? AppColor.brandTint : AppColor.surfaceMuted,
          borderRadius: R.controlR,
          border: Border.all(
            color: hasTrip ? AppColor.brandTintStrong : AppColor.hairline,
          ),
        ),
        child: Row(
          children: [
            Icon(
              LucideIcons.route,
              size: 16,
              color: hasTrip ? AppColor.brand : AppColor.inkSubtle,
            ),
            const SizedBox(width: S.sm),
            Expanded(
              child: Text(
                hasTrip ? label! : 'Link to a trip (optional)',
                style: AppType.secondary.copyWith(
                  color: hasTrip ? AppColor.brand : AppColor.inkSubtle,
                  fontWeight: hasTrip ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (hasTrip && onClear != null)
              IconButton(
                  tooltip: 'Unlink trip',
                  onPressed: onClear,
                  icon: const Icon(LucideIcons.x,
                      size: 18, color: AppColor.brand))
            else
              Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: hasTrip ? AppColor.brand : AppColor.inkSubtle,
              ),
          ],
        ),
      ),
    );
  }
}

class _ReviewDot extends StatelessWidget {
  const _ReviewDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: const BoxDecoration(
        color: AppColor.attention,
        shape: BoxShape.circle,
      ),
    );
  }
}
