import 'widgets/expense_landscape.dart';
import '../../widgets/ledger_header.dart';
import '../../widgets/ledger_week_strip.dart';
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
import '../../../data/models/vehicle.dart';
import '../../../data/models/trip.dart';
import '../../../services/engine/evidence_review_service.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'receipt_inbox_screen.dart';
import 'expense_detail_screen.dart';

class EvidenceExpensesScreen extends StatefulWidget {
  final DateTime? selectedDay;
  final ValueChanged<DateTime?>? onDayChanged;
  const EvidenceExpensesScreen(
      {super.key, this.selectedDay, this.onDayChanged, this.onOpenPack});

  final VoidCallback? onOpenPack;

  @override
  State<EvidenceExpensesScreen> createState() => _EvidenceExpensesScreenState();
}

class _EvidenceExpensesScreenState extends State<EvidenceExpensesScreen> {
  bool _calendarOpen = false;
  DateTime? _localDay;
  DateTime? get _day =>
      widget.onDayChanged == null ? _localDay : widget.selectedDay;
  set _day(DateTime? value) {
    if (widget.onDayChanged != null) {
      widget.onDayChanged!(value);
    } else {
      _localDay = value;
    }
  }

  int _selectedFilter = 0; // 0 = All, 1 = Vehicle, 2 = Business
  bool _onlyWithReceipts = false;
  bool _sortByAmount = false;

  EvidenceReviewReport? _memoReport;
  DateTime? _memoDay;
  int? _memoFilter;
  bool? _memoOnlyReceipts;
  bool? _memoSortByAmount;
  List<VehicleExpense> _memoFiltered = const [];
  Map<String, Trip> _memoTripsById = const {};
  Map<String, String> _memoActions = const {};

  (List<VehicleExpense>, Map<String, Trip>, Map<String, String>)
      _computeExpenseView(EvidenceReviewReport report) {
    if (identical(_memoReport, report) &&
        _memoDay == _day &&
        _memoFilter == _selectedFilter &&
        _memoOnlyReceipts == _onlyWithReceipts &&
        _memoSortByAmount == _sortByAmount) {
      return (_memoFiltered, _memoTripsById, _memoActions);
    }
    final trips = {for (final trip in report.trips) trip.id: trip};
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
    final filtered = report.expenses.where((e) {
      if (_day != null && !DateUtils.isSameDay(_day, e.date)) return false;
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
    _memoReport = report;
    _memoDay = _day;
    _memoFilter = _selectedFilter;
    _memoOnlyReceipts = _onlyWithReceipts;
    _memoSortByAmount = _sortByAmount;
    _memoFiltered = filtered;
    _memoTripsById = trips;
    _memoActions = actions;
    return (filtered, trips, actions);
  }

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
                            'Filter and sort expenses',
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
                        'Only expenses with receipts',
                        style: AppType.bodyStrong,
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
                        'Largest amounts first',
                        style: AppType.bodyStrong,
                      ),
                      subtitle: const Text(
                        'Turn off to see newest expenses first.',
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
                      label: 'Apply filters',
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
    final report = context.select<AppState, EvidenceReviewReport>(
      (s) => s.evidenceReview,
    );
    final appState = context.read<AppState>();
    final expenses = report.expenses;
    final vehicle = report.vehicle;
    final (filtered, trips, actions) = _computeExpenseView(report);

    final pending = filtered.where((e) => actions.containsKey(e.id)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final totals = <String, double>{};
    for (final expense in filtered) {
      totals.update(expense.currency ?? 'AUD', (v) => v + expense.amount,
          ifAbsent: () => expense.amount);
    }

    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      bottomAction: SizedBox(
          width: double.infinity,
          child: vehicle == null
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColor.brand,
                      minimumSize: const Size(48, 48)),
                  label: const Text('Add a vehicle'),
                  icon: const Icon(AppIcons.add),
                  onPressed: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (ctx) => VehicleSetupFlow(
                            allowDeferredTaxMethod: true,
                            onVehicleCreated: (v) async {
                              await appState.addVehicle(v);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                            onCancel: () => Navigator.of(ctx).pop())));
                  })
              : FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColor.brand,
                      minimumSize: const Size(48, 48)),
                  icon: const Icon(AppIcons.edit),
                  label: const Text('Enter expense'),
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => ExpenseDetailScreen(
                              appState: appState,
                              merchant: '',
                              amount: 0,
                              categoryName: 'Materials',
                              receiptDate: DateTime.now()))))),
      bodyBuilder: (context, budget) {
        final horizontalPad = budget.isNarrow ? S.lg : S.xl;
        final sectionGap = budget.isCompact ? S.md : S.lg;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            S.xs,
            horizontalPad,
            sectionGap,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedgerHeader(
                title: 'Expenses',
                calendarVisible: _calendarOpen || _day != null,
                onToggleCalendar: () => setState(() {
                  _calendarOpen = !(_calendarOpen || _day != null);
                  if (!_calendarOpen) _day = null;
                }),
                action: IconButton(
                    icon: Badge(
                        isLabelVisible: _onlyWithReceipts || _sortByAmount,
                        backgroundColor: AppColor.brand,
                        child: const Icon(LucideIcons.sliders,
                            color: AppColor.ink, size: AppIconSize.control)),
                    tooltip: 'Filter and sort expenses',
                    onPressed: () => _showFilterSheet(context)),
              ),
              if (_calendarOpen || _day != null)
                LedgerWeekStrip(
                    day: _day,
                    recordDays: {
                      for (final e in expenses) DateUtils.dateOnly(e.date)
                    },
                    anchor: _day ??
                        (expenses.isEmpty
                            ? DateTime.now()
                            : expenses
                                .map((e) => e.date)
                                .reduce((a, b) => a.isAfter(b) ? a : b)),
                    onChanged: (value) => setState(() => _day = value)),
              const SizedBox(height: 12),
              ExpenseLandscape(
                  caption: 'Total shown\n' +
                      [
                        vehicle?.displayName ?? 'Vehicle setup',
                        'FY ${report.financialYear}',
                        if (vehicle?.taxMethod == TaxMethod.logbook) 'Logbook'
                      ].join(' · '),
                  values: [
                    if (totals.isEmpty) Formatters.currency(0),
                    for (final entry in totals.entries)
                      _money(entry.key, entry.value)
                  ],
                  stats: [
                    (
                      Icons.receipt_long_outlined,
                      '${filtered.where((e) => e.receiptPath?.trim().isNotEmpty ?? false).length}/${filtered.length} receipts'
                    ),
                    (
                      LucideIcons.route,
                      '${filtered.where((e) => trips.containsKey(e.linkedTripId)).length} linked'
                    ),
                  ]),
              Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (vehicle != null)
                      TextButton.icon(
                          style: TextButton.styleFrom(
                              foregroundColor: AppColor.ink,
                              textStyle: AppType.secondary
                                  .copyWith(fontFamily: 'Inter'),
                              padding: EdgeInsets.zero),
                          icon: const Icon(Icons.inbox_outlined),
                          label: const Text('Receipt drafts'),
                          onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      ReceiptInboxScreen(appState: appState)))),
                    if (expenses.isNotEmpty && widget.onOpenPack != null)
                      TextButton.icon(
                          icon: const Icon(Icons.folder_outlined, size: 18),
                          onPressed: widget.onOpenPack,
                          style: TextButton.styleFrom(
                              foregroundColor: AppColor.ink,
                              textStyle: AppType.secondary
                                  .copyWith(fontFamily: 'Inter'),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4)),
                          label: const Text('View accountant pack')),
                  ]),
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
              const SizedBox(height: S.sm),
              if (pending.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(bottom: S.sm),
                    child: Material(
                        color: AppColor.attentionTintSoft,
                        borderRadius: R.controlR,
                        child: InkWell(
                            borderRadius: R.controlR,
                            onTap: () => ExpenseDetailScreen.show(context,
                                appState: appState, expense: pending.first),
                            child: Padding(
                                padding: const EdgeInsets.all(S.md),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                          spacing: 12,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                                '${pending.length} ${pending.length == 1 ? 'expense needs' : 'expenses need'} review',
                                                style: AppType.bodyStrong
                                                    .copyWith(
                                                        color: AppColor
                                                            .attentionInk)),
                                            Text('Review expense',
                                                style: AppType.bodyStrong
                                                    .copyWith(
                                                        color: AppColor.brand))
                                          ]),
                                      const SizedBox(height: 4),
                                      Text(
                                          '${_merchant(pending.first)} · ${actions[pending.first.id]}',
                                          style: AppType.secondary)
                                    ]))))),
              if (expenses.isEmpty) ...[
                SizedBox(height: sectionGap),
                Text(
                  vehicle == null
                      ? 'Add a vehicle to get started'
                      : 'No expenses yet',
                  style: AppType.section,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: S.xs),
                  child: Text(
                    vehicle == null
                        ? 'Set up your vehicle to start saving expenses.'
                        : 'Use the centre button to scan a receipt, or enter the expense manually.',
                    style: AppType.secondary,
                  ),
                ),
              ],
              SizedBox(height: sectionGap),
              if (expenses.isNotEmpty) ...[
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Saved expenses', style: AppType.cardTitle),
                      if (filtered.isNotEmpty)
                        Text(
                            '${filtered.length} ${filtered.length == 1 ? 'expense' : 'expenses'}',
                            style: AppType.secondary)
                    ]),
                const SizedBox(height: 8),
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
                if (filtered.isEmpty) ...[
                  const Text('No expenses match your filters',
                      style: AppType.section),
                  const Text(
                    'Choose another date or change your filters to see more expenses.',
                    style: AppType.secondary,
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _day = null;
                        _selectedFilter = 0;
                        _onlyWithReceipts = false;
                      }),
                      child: const Text('Show all expenses'),
                    ),
                  ),
                ] else
                  for (final (index, exp) in filtered.indexed) ...[
                    if (!_sortByAmount &&
                        (index == 0 ||
                            !DateUtils.isSameDay(
                                exp.date, filtered[index - 1].date)))
                      Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(Formatters.date(exp.date),
                              style: AppType.bodyStrong)),
                    Padding(
                      padding: const EdgeInsets.only(bottom: S.sm + S.xxs),
                      child: Material(
                        key: ValueKey(exp.id),
                        color: AppColor.surface,
                        shape: const RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.all(Radius.circular(R.card)),
                          side: BorderSide(color: AppColor.hairline),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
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
                    ),
                  ],
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterTab(int index, String label, {bool expanded = true}) {
    final isSelected = _selectedFilter == index;
    final tab = Semantics(
        selected: isSelected,
        button: true,
        child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: R.controlR,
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
                  color: isSelected ? AppColor.ink : AppColor.surface,
                  borderRadius: R.controlR,
                  border: Border.all(
                    color: isSelected ? AppColor.ink : AppColor.line,
                  ),
                ),
                child: Text(
                  label,
                  style: AppType.secondary.copyWith(
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? AppColor.onNavy : AppColor.inkMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )));
    return expanded
        ? Expanded(
            child: Padding(
                padding: EdgeInsets.only(left: index == 0 ? 0 : 6), child: tab))
        : tab;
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

  Widget _evidenceLine(IconData icon, String text, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text, style: AppType.secondary.copyWith(color: color)))
      ]));

  Widget _buildExpenseTile(VehicleExpense e, Trip? trip, String? action) {
    final hasReceipt = e.receiptPath?.trim().isNotEmpty ?? false;
    final route = [trip?.originAddress, trip?.destinationAddress]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(' → ');
    final currency = e.currency ?? 'AUD';
    return Padding(
      padding: const EdgeInsets.all(S.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AdaptiveRow(children: [
          CircleAvatar(
              radius: 20,
              backgroundColor: AppColor.brandTint,
              foregroundColor: AppColor.brand,
              child: Icon(
                  switch (e.category) {
                    ExpenseCategory.fuel => LucideIcons.fuel,
                    ExpenseCategory.maintenanceTyres => LucideIcons.wrench,
                    ExpenseCategory.toolsMaterials => LucideIcons.hammer,
                    _ => LucideIcons.receipt,
                  },
                  size: 19)),
          const SizedBox(width: 10),
          Expanded(
              flex: 2, child: Text(_merchant(e), style: AppType.cardTitle)),
          const SizedBox(width: S.sm),
          Flexible(
              child: Text(_money(currency, e.amount),
                  style: AppType.cardNumeric, textAlign: TextAlign.end)),
        ]),
        const SizedBox(height: 8),
        Text(
            '${e.category.displayName} · ${_sortByAmount ? Formatters.date(e.date) : TimeOfDay.fromDateTime(e.date).format(context)}',
            style: AppType.secondary),
        const Divider(height: 22, color: AppColor.hairline),
        _evidenceLine(
            hasReceipt ? Icons.task_alt : Icons.receipt_long_outlined,
            [
              if (e.isVaultOnly) 'Excluded from claim',
              hasReceipt ? 'Receipt attached' : 'No receipt attached'
            ].join(' · '),
            hasReceipt ? AppColor.positiveInk : AppColor.inkMuted),
        if (trip != null)
          _evidenceLine(
              LucideIcons.route,
              !trip.shareRoute || route.isEmpty
                  ? 'Linked trip'
                  : 'Linked trip · $route',
              AppColor.brand),
        if (action != null) const Divider(color: AppColor.hairline),
        if (action != null)
          Text(action,
              style:
                  AppType.bodyStrong.copyWith(color: AppColor.attentionStrong)),
      ]),
    );
  }
}
