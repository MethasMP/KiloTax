import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/vehicle_expense.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

class ExpenseTaxDetailsSection extends StatefulWidget {
  final TextEditingController abnController,
      invoiceNumberController,
      gstController;
  final Widget supplierStatus;
  final bool highlightGst;
  const ExpenseTaxDetailsSection(
      {super.key,
      required this.abnController,
      required this.invoiceNumberController,
      required this.gstController,
      required this.supplierStatus,
      required this.highlightGst});
  @override
  State<ExpenseTaxDetailsSection> createState() =>
      _ExpenseTaxDetailsSectionState();
}

class _ExpenseTaxDetailsSectionState extends State<ExpenseTaxDetailsSection> {
  @override
  Widget build(BuildContext context) {
    Widget summary(BuildContext context, Widget? child) {
      final details = [
        if (widget.gstController.text.isNotEmpty)
          'GST ${widget.gstController.text}',
        if (widget.abnController.text.isNotEmpty)
          'ABN ${widget.abnController.text}',
        if (widget.invoiceNumberController.text.isNotEmpty)
          '#${widget.invoiceNumberController.text}',
      ];
      return Text(
          details.isEmpty
              ? 'GST, ABN and invoice number if shown'
              : details.join(' · '),
          style: AppType.secondary);
    }

    return Material(
        color: AppColor.surface,
        borderRadius: R.cardR,
        child: ExpansionTile(
            leading:
                const Icon(LucideIcons.fileText, color: AppColor.ink, size: 20),
            trailing: const Icon(LucideIcons.chevronsUpDown, size: 18),
            shape: const Border(),
            collapsedShape: const Border(),
            initiallyExpanded: widget.highlightGst,
            title: const Text('Tax & audit details', style: AppType.cardTitle),
            subtitle: ListenableBuilder(
                listenable: Listenable.merge([
                  widget.gstController,
                  widget.invoiceNumberController,
                  widget.abnController
                ]),
                builder: summary),
            childrenPadding: S.cardPad,
            children: [
              _DetailInputField(
                  label: 'GST',
                  hintText: 'Leave blank if unknown',
                  controller: widget.gstController,
                  highlighted: widget.highlightGst,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true)),
              const SizedBox(height: S.md),
              _DetailInputField(
                  label: 'Supplier ABN (if printed)',
                  hintText: '11-digit ABN',
                  controller: widget.abnController,
                  keyboardType: TextInputType.number),
              widget.supplierStatus,
              const SizedBox(height: S.md),
              _DetailInputField(
                  label: 'INVOICE #',
                  hintText: 'Receipt or tax invoice number',
                  controller: widget.invoiceNumberController),
            ]));
  }
}

class ExpenseWorkDetails extends StatelessWidget {
  final String vehicle;
  final VoidCallback onTapVehicle, onSplit;
  final TextEditingController notes, item;
  final DateTime purchaseDate;
  final DateTime? issueDate;
  final ValueChanged<DateTime?> onIssueChanged;
  final List<ReceiptAllocation> allocations;
  const ExpenseWorkDetails(
      {super.key,
      required this.vehicle,
      required this.onTapVehicle,
      required this.onSplit,
      required this.notes,
      required this.item,
      required this.purchaseDate,
      required this.issueDate,
      required this.onIssueChanged,
      required this.allocations});

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    var issued = issueDate;
    await AppBottomSheet.show<void>(context,
        builder: (sheet) => AppBottomSheet(
            child: SingleChildScrollView(
                child: StatefulBuilder(
                    builder: (context, refresh) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text('Work use', style: AppType.title),
                              const SizedBox(height: 6),
                              const Text(
                                  'Keep the itemised receipt and explain how the purchase helped you earn income.',
                                  style: AppType.secondary),
                              const SizedBox(height: 20),
                              _DetailInputField(
                                  label: 'WHAT YOU BOUGHT',
                                  hintText: 'e.g. Drill bits and fixings',
                                  controller: item,
                                  maxLines: 2),
                              const SizedBox(height: 12),
                              _DetailInputField(
                                  label: 'WORK PURPOSE',
                                  hintText:
                                      'e.g. Cabinet installation at the Carlton site. Two of three packs used for work.',
                                  controller: notes,
                                  maxLines: 4),
                              ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(LucideIcons.calendarDays,
                                      color: AppColor.ink),
                                  title: const Text('Receipt issue date',
                                      style: AppType.bodyStrong),
                                  subtitle: Text(issued == null
                                      ? 'Add if different from purchase date'
                                      : Formatters.date(issued!)),
                                  trailing: issued == null
                                      ? const Icon(Icons.add)
                                      : IconButton(
                                          tooltip: 'Clear issue date',
                                          onPressed: () {
                                            refresh(() => issued = null);
                                            onIssueChanged(null);
                                          },
                                          icon: const Icon(Icons.close)),
                                  onTap: () async {
                                    FocusScope.of(context).unfocus();
                                    final today = DateTime.now();
                                    final initial = issued ?? purchaseDate;
                                    final date = await showDatePicker(
                                        context: context,
                                        initialDate: initial.isAfter(today)
                                            ? today
                                            : initial,
                                        firstDate: DateTime(1900),
                                        lastDate: today);
                                    if (date == null || !context.mounted) {
                                      return;
                                    }
                                    refresh(() => issued = date);
                                    onIssueChanged(date);
                                  }),
                              const SizedBox(height: 12),
                              FilledButton(
                                  style: FilledButton.styleFrom(
                                      backgroundColor: AppColor.brand,
                                      minimumSize: const Size(0, 52)),
                                  onPressed: () => Navigator.pop(sheet),
                                  child: const Text('Done')),
                            ])))));
  }

  @override
  Widget build(BuildContext context) {
    final work = allocations
        .where((a) => a.purpose == AllocationPurpose.work)
        .fold<double>(0, (sum, a) => sum + a.amount);
    final other = allocations
        .where((a) => a.purpose != AllocationPurpose.work)
        .fold<double>(0, (sum, a) => sum + a.amount);
    return Material(
        color: AppColor.surface,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          ListTile(
              key: const ValueKey('receipt-evidence-guide'),
              onTap: () => _open(context),
              leading: const CircleAvatar(
                  backgroundColor: AppColor.brandTint,
                  foregroundColor: AppColor.brand,
                  child: Icon(LucideIcons.briefcaseBusiness, size: 20)),
              title: const Text('Work use', style: AppType.cardTitle),
              subtitle: ListenableBuilder(
                  listenable: Listenable.merge([notes, item]),
                  builder: (context, child) {
                    final summary = [
                      item.text.trim(),
                      notes.text.trim(),
                      if (issueDate != null)
                        'Issued ${Formatters.date(issueDate!)}'
                    ].where((v) => v.isNotEmpty).join(' · ');
                    return Text(
                        summary.isEmpty
                            ? 'Add an item and work purpose'
                            : summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.secondary);
                  }),
              trailing: const Icon(Icons.chevron_right)),
          const Divider(height: 1, indent: 16, endIndent: 16),
          ListTile(
              onTap: onTapVehicle,
              leading: const Icon(LucideIcons.carFront,
                  size: 20, color: AppColor.ink),
              title: Text(vehicle, style: AppType.bodyStrong),
              trailing: const Icon(Icons.chevron_right)),
          const Divider(height: 1, indent: 16, endIndent: 16),
          ListTile(
              key: const ValueKey('split-receipt'),
              onTap: onSplit,
              leading:
                  const Icon(LucideIcons.split, size: 20, color: AppColor.ink),
              title: Text(
                  allocations.isEmpty ? 'Split Work / Private' : 'Edit split',
                  style: AppType.bodyStrong),
              subtitle: allocations.isEmpty
                  ? null
                  : Text(
                      '${work.toStringAsFixed(2)} work · ${other.toStringAsFixed(2)} private or unassigned'),
              trailing: const Icon(Icons.chevron_right)),
        ]));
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
