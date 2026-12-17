import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

import '../../../../data/models/vehicle_expense.dart';
import '../../../widgets/app_bottom_sheet.dart';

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

class ExpenseCoreForm extends StatelessWidget {
  final Widget attachment;
  final TextEditingController amountController;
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
  final bool highlightMerchant;
  final bool dateNeedsReview;
  final bool highlightDate;

  const ExpenseCoreForm({
    super.key,
    required this.attachment,
    required this.amountController,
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
    this.highlightMerchant = false,
    this.dateNeedsReview = false,
    this.highlightDate = false,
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
    final currencyLabel =
        currency == null ? 'TOTAL PAID' : 'TOTAL PAID · $currency';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DecoratedBox(
          decoration: BoxDecoration(
              color: AppColor.surface,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(
                    color: AppColor.scrimSoft,
                    blurRadius: 22,
                    offset: Offset(0, 8))
              ]),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                child: ColoredBox(
                    color: AppColor.surfaceNavy,
                    child: Stack(children: [
                      const Positioned.fill(
                          child: RepaintBoundary(
                              child: CustomPaint(painter: _RouteEtching()))),
                      Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                          child: Column(children: [
                            attachment,
                            const SizedBox(height: 18),
                            Text(currencyLabel,
                                style: AppType.eyebrow
                                    .copyWith(color: AppColor.brandTintStrong)),
                            _TicketField(
                                key: const ValueKey('expense-amount'),
                                controller: amountController,
                                warning: highlightAmount,
                                money: true),
                            const SizedBox(height: 6),
                            _TicketField(
                                key: const ValueKey('expense-merchant'),
                                controller: merchantController,
                                warning: highlightMerchant),
                          ]))
                    ]))),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(children: [
                  _TicketRow(
                      key: dateNeedsReview
                          ? const ValueKey('receipt-date-needs-review')
                          : null,
                      icon: LucideIcons.calendarDays,
                      title: 'Purchase date',
                      value: dateText,
                      warning: highlightDate,
                      onTap: onTapDate),
                  const CustomPaint(
                      size: Size(double.infinity, 1), painter: _Perforation()),
                  _TicketRow(
                      icon: selectedCategory.chip.$2,
                      title: 'Category',
                      value: selectedCategory.chip.$1,
                      onTap: () => _chooseCategory(context),
                      category: true),
                ])),
          ])),
      if (!selectedCategory.isCarExpense || linkedTripLabel != null) ...[
        const SizedBox(height: S.sm),
        _LinkedTripPill(
            label: linkedTripLabel,
            onTap: onTapLinkedTrip,
            onClear: onClearLinkedTrip)
      ]
    ]);
  }
}

class _TicketField extends StatelessWidget {
  final TextEditingController controller;
  final bool warning, money;
  const _TicketField(
      {super.key,
      required this.controller,
      required this.warning,
      this.money = false});
  @override
  Widget build(BuildContext context) {
    final style = (money ? AppType.metricHero : AppType.section)
        .copyWith(color: AppColor.onNavy);
    return Semantics(
        label: money ? 'Total paid' : 'Merchant',
        child: Stack(alignment: Alignment.centerRight, children: [
          TextField(
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: money
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
            textInputAction:
                money ? TextInputAction.next : TextInputAction.done,
            inputFormatters: money
                ? [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))]
                : null,
            style: style,
            cursorColor: AppColor.brandTintStrong,
            decoration: InputDecoration(
              constraints: const BoxConstraints(minHeight: 48),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 8, horizontal: 17),
              filled: warning,
              fillColor: AppColor.attention.withValues(alpha: 0.2),
              border: InputBorder.none,
              enabledBorder: warning
                  ? const UnderlineInputBorder(
                      borderSide: BorderSide(color: AppColor.attention))
                  : InputBorder.none,
              focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColor.brandTintStrong)),
              hintText: money ? '0.00' : 'Enter merchant',
              hintStyle: style.copyWith(color: AppColor.onNavyMuted),
            ),
          ),
          const IgnorePointer(
              child: Icon(LucideIcons.pencil,
                  size: 13, color: AppColor.onNavyMuted))
        ]));
  }
}

class _TicketRow extends StatelessWidget {
  final String title, value;
  final IconData icon;
  final VoidCallback? onTap;
  final bool warning, category;
  const _TicketRow(
      {super.key,
      required this.title,
      required this.value,
      required this.icon,
      required this.onTap,
      this.warning = false,
      this.category = false});
  @override
  Widget build(BuildContext context) => Material(
      color: warning ? AppColor.attentionTint : Colors.transparent,
      child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(children: [
                Icon(icon, color: AppColor.ink, size: 19),
                const SizedBox(width: 10),
                Expanded(
                    child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                      Text(title, style: AppType.secondary),
                      AnimatedSwitcher(
                          duration:
                              AppMotion.respecting(context, AppMotion.state),
                          child: Text(value,
                              key: ValueKey(value), style: AppType.bodyStrong))
                    ])),
                const SizedBox(width: 6),
                Icon(category ? Icons.expand_more : Icons.chevron_right,
                    size: 19, color: AppColor.inkMuted)
              ]))));
}

class _RouteEtching extends CustomPainter {
  const _RouteEtching();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final stroke = Paint()
      ..color = AppColor.navyLine
      ..style = PaintingStyle.stroke
      ..strokeWidth = .85;
    for (var i = 0; i < 19; i++) {
      final t = i * 5.0;
      canvas.drawPath(
          Path()
            ..moveTo(-20, h * .31 + t)
            ..cubicTo(w * .3, h * .82 + t, -w * .06, h * 1.04 + t, w * .42,
                h * 1.26 + t),
          stroke);
      canvas.drawPath(
          Path()
            ..moveTo(w * .58 + t, -22)
            ..cubicTo(w * 1.14 + t, h * .39, w * .54 + t, h * .56, w * 1.1 + t,
                h * .95),
          stroke);
    }
  }

  @override
  bool shouldRepaint(_RouteEtching oldDelegate) => false;
}

class _Perforation extends CustomPainter {
  const _Perforation();
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()..color = AppColor.line;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(x + 3, 0), stroke);
    }
  }

  @override
  bool shouldRepaint(_Perforation oldDelegate) => false;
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
