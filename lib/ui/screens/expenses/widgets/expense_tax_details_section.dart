import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

/// Zone 3: Collapsible "Tax & audit details" section containing ABN,
/// Invoice #, Notes, Vehicle, and Receipt Allocation/Split.
/// Collapsed by default when OCR/details are complete.
class ExpenseTaxDetailsSection extends StatefulWidget {
  final bool initiallyExpanded;
  final TextEditingController abnController;
  final TextEditingController invoiceNumberController;
  final TextEditingController notesController;
  final String? selectedVehicleLabel;
  final VoidCallback? onTapVehicle;
  final String? allocationLabel;
  final VoidCallback? onTapAllocation;
  final bool highlightAbn;
  final bool highlightInvoiceNumber;
  final String title;
  final String? currency;

  const ExpenseTaxDetailsSection({
    super.key,
    this.initiallyExpanded = false,
    this.currency,
    required this.abnController,
    required this.invoiceNumberController,
    required this.notesController,
    this.selectedVehicleLabel,
    this.onTapVehicle,
    this.allocationLabel,
    this.onTapAllocation,
    this.highlightAbn = false,
    this.highlightInvoiceNumber = false,
    this.title = 'Tax & audit details',
  });

  @override
  State<ExpenseTaxDetailsSection> createState() =>
      _ExpenseTaxDetailsSectionState();
}

class _ExpenseTaxDetailsSectionState extends State<ExpenseTaxDetailsSection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final bool hasAttention =
        widget.highlightAbn || widget.highlightInvoiceNumber;

    return Container(
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(
          color: hasAttention && !_expanded
              ? AppColor.attention
              : AppColor.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: R.cardR,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: S.xl,
                vertical: S.lg,
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.fileCheck2,
                    size: 18,
                    color: AppColor.inkMuted,
                  ),
                  const SizedBox(width: S.sm),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.title, style: AppType.cardTitle),
                          if (!_expanded) ...[
                            const SizedBox(height: 4),
                            Text(
                                [
                                  widget.selectedVehicleLabel,
                                  widget.allocationLabel
                                ].whereType<String>().join(' · '),
                                style: AppType.secondary)
                          ]
                        ]),
                  ),
                  if (hasAttention && !_expanded) ...[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColor.attention,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: S.sm),
                  ],
                  Icon(
                    _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 18,
                    color: AppColor.inkSubtle,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 1, color: AppColor.hairline),
            Padding(
              padding: S.cardPad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DetailInputField(
                    label: 'Supplier ABN (if printed)',
                    hintText: '11-digit ABN',
                    controller: widget.abnController,
                    highlighted: widget.highlightAbn,
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: S.md),
                  _DetailInputField(
                    label: 'INVOICE #',
                    hintText: 'Receipt or tax invoice number',
                    controller: widget.invoiceNumberController,
                    highlighted: widget.highlightInvoiceNumber,
                  ),
                  const SizedBox(height: S.md),
                  const Text('Receipt currency', style: AppType.eyebrow),
                  Text(widget.currency ?? 'Unknown', style: AppType.bodyStrong),
                  const SizedBox(height: S.md),
                  _DetailPickerRow(
                    label: 'VEHICLE',
                    value: widget.selectedVehicleLabel ?? 'Select vehicle',
                    icon: LucideIcons.truck,
                    onTap: widget.onTapVehicle,
                  ),
                  const SizedBox(height: S.md),
                  _DetailPickerRow(
                    label: 'RECEIPT ALLOCATION / SPLIT',
                    value: widget.allocationLabel ?? '100% Business',
                    icon: LucideIcons.split,
                    onTap: widget.onTapAllocation,
                  ),
                  const SizedBox(height: S.md),
                  _DetailInputField(
                    label: 'NOTES',
                    hintText: 'Job site, purpose, or audit note',
                    controller: widget.notesController,
                    maxLines: 3,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailInputField extends StatelessWidget {
  final String label;
  final String hintText;
  final TextEditingController controller;
  final bool highlighted;
  final TextInputType? keyboardType;
  final int maxLines;

  const _DetailInputField({
    required this.label,
    required this.hintText,
    required this.controller,
    this.highlighted = false,
    this.keyboardType,
    this.maxLines = 1,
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
          Text(label, style: AppType.eyebrow),
          const SizedBox(height: S.xs),
          TextField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: AppType.body,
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

class _DetailPickerRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  const _DetailPickerRow({
    required this.label,
    required this.value,
    required this.icon,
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
          color: AppColor.surfaceMuted,
          borderRadius: R.controlR,
          border: Border.all(color: AppColor.hairline),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: AppColor.inkMuted),
            const SizedBox(width: S.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: AppType.eyebrow),
                  const SizedBox(height: S.xxs),
                  Text(
                    value,
                    style: AppType.bodyStrong,
                  ),
                ],
              ),
            ),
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
