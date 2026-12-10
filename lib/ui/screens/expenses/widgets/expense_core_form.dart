import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

/// Descriptor for a 1-tap expense category quick chip.
class ExpenseCategoryOption {
  final String id;
  final String label;
  final IconData icon;

  const ExpenseCategoryOption({
    required this.id,
    required this.label,
    required this.icon,
  });
}

/// Default quick-select categories for tradie vehicle & job expenses.
const List<ExpenseCategoryOption> kDefaultExpenseCategories = [
  ExpenseCategoryOption(id: 'Fuel', label: 'Fuel', icon: LucideIcons.fuel),
  ExpenseCategoryOption(
    id: 'Materials',
    label: 'Materials',
    icon: LucideIcons.hammer,
  ),
  ExpenseCategoryOption(id: 'Tools', label: 'Tools', icon: LucideIcons.wrench),
  ExpenseCategoryOption(
    id: 'Service',
    label: 'Service',
    icon: LucideIcons.settings,
  ),
  ExpenseCategoryOption(id: 'Tolls', label: 'Tolls', icon: LucideIcons.milestone),
  ExpenseCategoryOption(id: 'Other', label: 'Other', icon: LucideIcons.tag),
];

/// Zone 2: Core expense form with large Amount + GST inline inputs,
/// Merchant, Date, 1-tap Category Quick Chips, and Linked Trip pill.
/// Only fields flagged for review are visually highlighted.
class ExpenseCoreForm extends StatelessWidget {
  final TextEditingController amountController;
  final TextEditingController gstController;
  final TextEditingController merchantController;
  final String dateText;
  final VoidCallback? onTapDate;
  final String selectedCategory;
  final ValueChanged<String> onCategorySelected;
  final List<ExpenseCategoryOption> categories;
  final String? linkedTripLabel;
  final VoidCallback? onTapLinkedTrip;
  final VoidCallback? onClearLinkedTrip;
  final bool highlightAmount;
  final bool highlightGst;
  final bool highlightMerchant;
  final bool highlightDate;
  final bool highlightCategory;
  final ValueChanged<String>? onAmountChanged;
  final ValueChanged<String>? onGstChanged;
  final ValueChanged<String>? onMerchantChanged;

  const ExpenseCoreForm({
    super.key,
    required this.amountController,
    required this.gstController,
    required this.merchantController,
    required this.dateText,
    this.onTapDate,
    required this.selectedCategory,
    required this.onCategorySelected,
    this.categories = kDefaultExpenseCategories,
    this.linkedTripLabel,
    this.onTapLinkedTrip,
    this.onClearLinkedTrip,
    this.highlightAmount = false,
    this.highlightGst = false,
    this.highlightMerchant = false,
    this.highlightDate = false,
    this.highlightCategory = false,
    this.onAmountChanged,
    this.onGstChanged,
    this.onMerchantChanged,
  });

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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: _InlineMoneyField(
                  label: 'AMOUNT',
                  controller: amountController,
                  style: AppType.title.copyWith(fontFeatures: AppType.tabular),
                  highlighted: highlightAmount,
                  onChanged: onAmountChanged,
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
                  onChanged: onGstChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: S.lg),
          _ReviewableTextField(
            label: 'MERCHANT',
            hintText: 'e.g. Bunnings, BP, Repco',
            controller: merchantController,
            highlighted: highlightMerchant,
            onChanged: onMerchantChanged,
          ),
          const SizedBox(height: S.md),
          _DatePickerRow(
            dateText: dateText,
            highlighted: highlightDate,
            onTap: onTapDate,
          ),
          const SizedBox(height: S.lg),
          Row(
            children: [
              const Text('CATEGORY', style: AppType.eyebrow),
              if (highlightCategory) ...[
                const SizedBox(width: S.xs),
                const _ReviewDot(),
              ],
            ],
          ),
          const SizedBox(height: S.sm),
          Wrap(
            spacing: S.sm,
            runSpacing: S.sm,
            children: categories.map((cat) {
              final bool selected =
                  cat.id.toLowerCase() == selectedCategory.toLowerCase();
              return _CategoryQuickChip(
                option: cat,
                selected: selected,
                highlighted: highlightCategory && !selected,
                onTap: () => onCategorySelected(cat.id),
              );
            }).toList(),
          ),
          const SizedBox(height: S.lg),
          const Text('LINKED TRIP', style: AppType.eyebrow),
          const SizedBox(height: S.sm),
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
  final bool highlighted;
  final ValueChanged<String>? onChanged;

  const _InlineMoneyField({
    required this.label,
    required this.controller,
    required this.style,
    required this.highlighted,
    this.onChanged,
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
              Text(label, style: AppType.eyebrow),
              if (highlighted) ...[
                const SizedBox(width: S.xs),
                const _ReviewDot(),
              ],
            ],
          ),
          const SizedBox(height: S.xs),
          TextField(
            controller: controller,
            onChanged: onChanged,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            style: style,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              prefixText: '\$ ',
              prefixStyle: style.copyWith(color: AppColor.inkSubtle),
              hintText: '0.00',
              hintStyle: style.copyWith(color: AppColor.inkSubtle),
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
  final ValueChanged<String>? onChanged;

  const _ReviewableTextField({
    required this.label,
    required this.hintText,
    required this.controller,
    required this.highlighted,
    this.onChanged,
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
              Text(label, style: AppType.eyebrow),
              if (highlighted) ...[
                const SizedBox(width: S.xs),
                const _ReviewDot(),
              ],
            ],
          ),
          const SizedBox(height: S.xs),
          TextField(
            controller: controller,
            onChanged: onChanged,
            textCapitalization: TextCapitalization.words,
            style: AppType.bodyStrong,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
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

class _CategoryQuickChip extends StatelessWidget {
  final ExpenseCategoryOption option;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;

  const _CategoryQuickChip({
    required this.option,
    required this.selected,
    required this.highlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg = selected
        ? AppColor.surfaceNavy
        : (highlighted ? AppColor.attentionTintSoft : AppColor.surfaceMuted);
    final Color fg = selected ? AppColor.onNavy : AppColor.ink;
    final Color border = selected
        ? AppColor.surfaceNavy
        : (highlighted ? AppColor.attention : AppColor.hairline);

    return InkWell(
      onTap: onTap,
      borderRadius: R.chipR,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.sm),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: R.chipR,
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(option.icon, size: 15, color: fg),
            const SizedBox(width: S.xs),
            Text(
              option.label,
              style: AppType.secondary.copyWith(
                color: fg,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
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
        padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.sm),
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
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (hasTrip && onClear != null)
              InkWell(
                onTap: onClear,
                borderRadius: R.chipR,
                child: const Padding(
                  padding: EdgeInsets.all(S.xs),
                  child: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: AppColor.brand,
                  ),
                ),
              )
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
