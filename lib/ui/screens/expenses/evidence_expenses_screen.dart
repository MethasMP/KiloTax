import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../state/app_state.dart';
import '../../widgets/adaptive_row.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../../widgets/tactile_primary_button.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../data/models/trip.dart';
import '../../../services/engine/evidence_review_service.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'receipt_inbox_screen.dart';
import 'expense_detail_screen.dart';
import 'scan_receipt_screen.dart';

class EvidenceExpensesScreen extends StatefulWidget {
  const EvidenceExpensesScreen({super.key, this.onOpenPack});

  final VoidCallback? onOpenPack;

  @override
  State<EvidenceExpensesScreen> createState() => _EvidenceExpensesScreenState();
}

class _EvidenceExpensesScreenState extends State<EvidenceExpensesScreen> {
  int _selectedFilter = 0; // 0 = All, 1 = Vehicle, 2 = Business
  bool _onlyWithReceipts = false;
  bool _sortByAmount = false;

  void _showFilterSheet(BuildContext context) {
    var receiptFilter = _onlyWithReceipts;
    var amountSort = _sortByAmount;
    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return AppBottomSheet(
            showDragHandle: false,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdaptiveRow(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Filter & Sort Expenses',
                            style: AppType.section,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close filters',
                          icon: const Icon(AppIcons.close,
                              size: AppIconSize.control,
                              color: AppColor.inkMuted),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: S.md),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Receipt attached only',
                        style: AppType.bodyStrong,
                      ),
                      subtitle: const Text(
                        'Hide manual expenses without photo evidence',
                        style: AppType.secondary,
                      ),
                      value: receiptFilter,
                      activeThumbColor: AppColor.positive,
                      onChanged: (val) {
                        setSheetState(() => receiptFilter = val);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Sort by amount (Highest first)',
                        style: AppType.bodyStrong,
                      ),
                      subtitle: const Text(
                        'Default is newest date first',
                        style: AppType.secondary,
                      ),
                      value: amountSort,
                      activeThumbColor: AppColor.positive,
                      onChanged: (val) {
                        setSheetState(() => amountSort = val);
                      },
                    ),
                    const SizedBox(height: 16),
                    TactilePrimaryButton(
                      label: 'Apply',
                      onPressed: () {
                        setState(() {
                          _onlyWithReceipts = receiptFilter;
                          _sortByAmount = amountSort;
                        });
                        Navigator.of(ctx).pop();
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final report = appState.evidenceReview;
    final expenses = report.expenses;
    final vehicle = report.vehicle;
    final trips = {for (final trip in report.trips) trip.id: trip};
    // File inspection runs in Evidence Review. An uninspected file alone
    // does not require the user to edit a saved expense.
    final actions = {
      for (final item in report.items.whereType<ExpenseReviewItem>())
        if (item.reasons.any((r) => r != ExpenseReviewReason.uncheckedPhoto))
          item.expenseId: ExpenseReviewItem(
                  expenseId: item.expenseId,
                  reasons: item.reasons
                      .where((r) => r != ExpenseReviewReason.uncheckedPhoto)
                      .toList())
              .description,
    };
    final pending = expenses.where((e) => actions.containsKey(e.id)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    var filtered = expenses.where((e) {
      if (_selectedFilter == 1 && !e.category.isCarExpense) return false;
      if (_selectedFilter == 2 && e.category.isCarExpense) return false;
      if (_onlyWithReceipts &&
          (e.receiptPath == null || e.receiptPath!.trim().isEmpty)) {
        return false;
      }
      return true;
    }).toList();

    if (_sortByAmount) {
      filtered.sort((a, b) => b.amount.compareTo(a.amount));
    } else {
      filtered.sort((a, b) => b.date.compareTo(a.date));
    }

    final totals = <String, double>{};
    for (final expense in filtered) {
      totals.update(expense.currency ?? 'AUD', (v) => v + expense.amount,
          ifAbsent: () => expense.amount);
    }

    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      appBar: AppBar(
        backgroundColor: AppColor.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Expenses · FY ${appState.activeTaxRule.financialYear}',
          style: AppType.section,
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.sliders,
                color: AppColor.ink, size: AppIconSize.control),
            tooltip: 'Filter & Sort',
            onPressed: () => _showFilterSheet(context),
          ),
        ],
      ),
      bottomAction: TactilePrimaryButton(
        label: vehicle == null ? 'Add a vehicle' : 'Scan receipt',
        leadingIcon: vehicle == null ? AppIcons.add : AppIcons.camera,
        height: 48,
        onPressed: () {
          if (vehicle != null) {
            ScanReceiptScreen.show(context, appState);
          } else {
            Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (ctx) => VehicleSetupFlow(
                    onVehicleCreated: (v) async {
                      await appState.addVehicle(v);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    onCancel: () => Navigator.of(ctx).pop())));
          }
        },
      ),
      bodyBuilder: (context, budget) {
        final horizontalPad = budget.isNarrow ? S.lg : S.xl;
        final sectionGap = budget.isCompact ? S.md : S.lg;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            S.lg,
            horizontalPad,
            sectionGap,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (appState.receiptStorageWarning != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(S.md),
                    child: Text(
                      appState.receiptStorageWarning!,
                      style: AppType.body,
                    ),
                  ),
                ),
                SizedBox(height: sectionGap),
              ],
              Container(
                padding: const EdgeInsets.all(S.lg),
                decoration: BoxDecoration(
                    color: AppColor.surfaceNavy, borderRadius: R.controlR),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(vehicle?.displayName ?? 'Vehicle setup',
                          style: AppType.secondary
                              .copyWith(color: AppColor.onNavyMuted)),
                      const SizedBox(height: S.sm),
                      Text(
                          vehicle == null
                              ? 'Start with your vehicle'
                              : pending.isEmpty
                                  ? (expenses.isEmpty
                                      ? 'Scan your first receipt'
                                      : 'Your expense records')
                                  : '${pending.length} to review',
                          style:
                              AppType.section.copyWith(color: AppColor.onNavy)),
                      const SizedBox(height: S.xs),
                      Text(
                          vehicle == null
                              ? 'Add a vehicle to keep its expenses together.'
                              : pending.isEmpty
                                  ? (expenses.isEmpty
                                      ? 'Check the shop, date and total after scanning. Link a work trip when relevant, then save.'
                                      : 'Open your tax pack to check the evidence before export.')
                                  : 'Next up · ${_merchant(pending.first)}\n${actions[pending.first.id]}',
                          style: AppType.body
                              .copyWith(color: AppColor.onNavyMuted)),
                      if (pending.isNotEmpty)
                        TextButton(
                            onPressed: () => ExpenseDetailScreen.show(context,
                                appState: appState, expense: pending.first),
                            style: TextButton.styleFrom(
                                foregroundColor: AppColor.onNavy),
                            child: const Text('Review expense')),
                    ]),
              ),
              if (vehicle != null)
                Wrap(spacing: S.sm, children: [
                  TextButton.icon(
                      icon: const Icon(Icons.inbox_outlined),
                      label: const Text('Receipt drafts'),
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) =>
                                  ReceiptInboxScreen(appState: appState)))),
                  TextButton.icon(
                      icon: const Icon(AppIcons.edit),
                      label: const Text('Manual entry'),
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) => ExpenseDetailScreen(
                                  appState: appState,
                                  merchant: '',
                                  amount: 0,
                                  categoryName: 'Materials',
                                  receiptDate: DateTime.now())))),
                ]),
              SizedBox(height: sectionGap),
              const Text('Expense ledger', style: AppType.section),
              if (budget.isAccessibilityText)
                Wrap(
                  spacing: S.sm,
                  runSpacing: S.sm,
                  children: [
                    _buildFilterTab(0, 'All', expanded: false),
                    _buildFilterTab(1, 'Vehicle', expanded: false),
                    _buildFilterTab(2, 'Business', expanded: false),
                  ],
                )
              else
                Row(
                  children: [
                    _buildFilterTab(0, 'All'),
                    _buildFilterTab(1, 'Vehicle'),
                    _buildFilterTab(2, 'Business'),
                  ],
                ),
              SizedBox(height: sectionGap),
              for (final entry in totals.entries)
                Text('Recorded spend · ${_money(entry.key, entry.value)}',
                    style: AppType.cardTitle),
              Text(
                  '${filtered.length} saved · ${filtered.where((e) => e.isVaultOnly).length} record only',
                  style: AppType.secondary),
              if (expenses.isNotEmpty && widget.onOpenPack != null)
                Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                        onPressed: widget.onOpenPack,
                        icon: const Icon(Icons.folder_outlined),
                        label: const Text('View tax pack'))),
              SizedBox(height: sectionGap),
              if (filtered.isEmpty)
                Text(
                    expenses.isEmpty
                        ? 'Saved expenses will appear here.'
                        : 'No expenses match these filters.',
                    style: AppType.body)
              else
                for (final exp in filtered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: S.sm + S.xxs),
                    child: InkWell(
                      key: ValueKey(exp.id),
                      onTap: () => ExpenseDetailScreen.show(
                        context,
                        appState: appState,
                        expense: exp,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      child: _buildExpenseTile(
                          exp, trips[exp.linkedTripId], actions[exp.id]),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterTab(int index, String label, {bool expanded = true}) {
    final isSelected = _selectedFilter == index;
    final tab = GestureDetector(
      onTap: () => setState(() => _selectedFilter = index),
      child: Container(
        constraints: BoxConstraints(
          minHeight: 48,
          minWidth: expanded ? 0 : 88,
        ),
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(
          horizontal: expanded ? S.xs : S.md,
          vertical: S.sm,
        ),
        decoration: BoxDecoration(
          color: isSelected ? AppColor.surface : Colors.transparent,
          borderRadius: R.controlR,
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: AppType.secondary.copyWith(
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? AppColor.surfaceNavy : AppColor.inkMuted,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
    return expanded ? Expanded(child: tab) : tab;
  }

  String _money(String currency, double amount) => currency == 'AUD'
      ? Formatters.currency(amount)
      : '$currency ${amount.toStringAsFixed(2)}';

  String _merchant(VehicleExpense e) {
    for (final name in [e.supplier, e.notes]) {
      if (name != null && name.trim().isNotEmpty) return name.trim();
    }
    return e.category.displayName;
  }

  Widget _buildExpenseTile(VehicleExpense e, Trip? trip, String? action) {
    final hasReceipt = e.receiptPath?.trim().isNotEmpty ?? false;
    final route = [trip?.originAddress, trip?.destinationAddress]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(' → ');
    final currency = e.currency ?? 'AUD';
    return Container(
      padding: const EdgeInsets.all(S.lg),
      decoration: BoxDecoration(
          color: AppColor.surface,
          borderRadius: R.controlR,
          border: Border.all(color: AppColor.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AdaptiveRow(children: [
          Expanded(child: Text(_merchant(e), style: AppType.cardTitle)),
          const SizedBox(width: S.sm),
          Text(_money(currency, e.amount), style: AppType.cardTitle),
        ]),
        Text('${e.category.displayName} · ${Formatters.date(e.date)}',
            style: AppType.secondary),
        const Divider(),
        Text(
            [
              if (e.isVaultOnly) 'Record only',
              hasReceipt ? 'Receipt attached' : 'No receipt attached'
            ].join(' · '),
            style: AppType.secondary),
        if (trip != null)
          Text(
              !trip.shareRoute || route.isEmpty
                  ? 'Linked trip'
                  : 'Linked trip · $route',
              style: AppType.secondary),
        if (action != null)
          Text(action,
              style:
                  AppType.bodyStrong.copyWith(color: AppColor.attentionStrong)),
      ]),
    );
  }
}
