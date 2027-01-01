import '../../../services/vehicle/vehicle_classification_engine.dart';
import '../vehicle/widgets/vehicle_capacity_fields.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/layout/app_text_scale.dart';
import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/tax_summary.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../services/engine/accountant_export_scope.dart';
import '../../../services/engine/accountant_share_service.dart';
import '../../../services/engine/evidence_review_service.dart';
import '../../../services/engine/tax_calculator_service.dart';
import '../../../services/engine/tax_pack_share_helper.dart';
import '../../../services/tax/ato_tax_period_engine.dart';
import '../../../state/app_state.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../evidence/evidence_review_screen.dart';
import '../home/widgets/trips_ledger_tab.dart';
import '../vehicle/vehicle_setup_flow.dart';

class TaxSummaryScreen extends StatefulWidget {
  final EvidenceReviewService evidenceService;
  final String? initialVehicleId;
  final String? initialFinancialYear;
  final int scopeRequest;
  final VoidCallback? onViewTrips;
  final Future<void> Function(BuildContext, AppState)? onSend;

  const TaxSummaryScreen({
    super.key,
    this.initialVehicleId,
    this.initialFinancialYear,
    this.scopeRequest = 0,
    this.evidenceService = const EvidenceReviewService(),
    this.onViewTrips,
    this.onSend,
  });

  @override
  State<TaxSummaryScreen> createState() => _TaxSummaryScreenState();
}

class _TaxSummaryScreenState extends State<TaxSummaryScreen> {
  AppState? _appState;
  String? _vehicleId;
  String? _financialYear;
  Map<String, AtoTaxRule> _rules = {};
  String get _year => AccountantExportScope.normalizeYear(
      _financialYear ?? _appState!.activeTaxRule.financialYear);
  Vehicle? get _selectedVehicle => _vehicleId == null
      ? _appState!.primaryVehicle
      : _appState!.vehicles.where((v) => v.id == _vehicleId).firstOrNull;
  AtoTaxRule? get _rule {
    final active = _appState!.activeTaxRule;
    final rule =
        _year == AccountantExportScope.normalizeYear(active.financialYear)
            ? active
            : _rules[_year];
    return rule?.isVerified == true ? rule : null;
  }

  Map<String, ReceiptFileInspection> _receiptFiles = const {};
  bool _checking = true;
  bool _checkFailed = false;
  bool _exporting = false;
  int _generation = 0;
  List<VehicleExpense> _inspectedExpenses = const [];
  String? _inspectedVehicleId;
  String? _inspectedFinancialYear;

  EvidenceReviewReport? _cachedReport;
  String? _memoVehicleId;
  double? _memoPayload;
  int? _memoSeats;
  TaxMethod? _memoTaxMethod;
  bool? _memoAutoCompare;
  String? _memoYear;
  bool? _memoHasGaps;
  List<Trip> _memoTrips = const [];
  List<VehicleExpense> _memoExpenses = const [];
  Map<String, ReceiptFileInspection> _memoReceiptFiles = const {};

  TaxSummary? _cachedSummary;
  EvidenceReviewReport? _memoSummaryReport;
  AtoTaxRule? _memoRule;
  double? _memoSavedWorkUse;

  EvidenceReviewReport get _report {
    final state = _appState!;
    final vehicle = _selectedVehicle;
    final hasGaps =
        vehicle != null && state.odometerGapsForVehicle(vehicle.id).isNotEmpty;
    if (_cachedReport != null &&
        _memoVehicleId == vehicle?.id &&
        _memoPayload == vehicle?.payloadKg &&
        _memoSeats == vehicle?.seatingCapacity &&
        _memoTaxMethod == vehicle?.taxMethod &&
        _memoAutoCompare == vehicle?.autoCompareBoth &&
        _memoYear == _year &&
        _memoHasGaps == hasGaps &&
        identical(_memoReceiptFiles, _receiptFiles) &&
        listEquals(_memoTrips, state.trips) &&
        listEquals(_memoExpenses, state.expenses)) {
      return _cachedReport!;
    }
    final evaluated = widget.evidenceService.evaluate(
      vehicle: vehicle,
      financialYear: _year,
      trips: state.trips,
      expenses: state.expenses,
      receiptFiles: _receiptFiles,
      hasOdometerGaps: hasGaps,
    );
    _cachedReport = evaluated;
    _memoVehicleId = vehicle?.id;
    _memoPayload = vehicle?.payloadKg;
    _memoSeats = vehicle?.seatingCapacity;
    _memoTaxMethod = vehicle?.taxMethod;
    _memoAutoCompare = vehicle?.autoCompareBoth;
    _memoYear = _year;
    _memoHasGaps = hasGaps;
    _memoReceiptFiles = _receiptFiles;
    _memoTrips = List.of(state.trips);
    _memoExpenses = List.of(state.expenses);
    return evaluated;
  }

  TaxSummary? _summaryFor(EvidenceReviewReport report, AtoTaxRule? rule) {
    if (rule == null) return null;
    final workUse = _appState!.savedWorkUseFor(report.vehicle?.id, _year);
    if (_cachedSummary != null &&
        identical(_memoSummaryReport, report) &&
        _memoRule == rule &&
        _memoSavedWorkUse == workUse) {
      return _cachedSummary;
    }
    final evaluated = TaxCalculatorService.evaluateSummary(
      trips: report.trips,
      expenses: report.expenses,
      taxRule: rule,
      logbookWorkUse: workUse,
      vehicle: report.vehicle,
    );
    _cachedSummary = evaluated;
    _memoSummaryReport = report;
    _memoRule = rule;
    _memoSavedWorkUse = workUse;
    return evaluated;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (identical(state, _appState)) return;
    _appState?.removeListener(_refresh);
    _appState = state;
    _vehicleId = widget.initialVehicleId ?? state.primaryVehicle?.id;
    _financialYear = AccountantExportScope.normalizeYear(
        widget.initialFinancialYear ?? state.activeTaxRule.financialYear);
    _rules = {
      ...state.taxRuleService.rulesByYear,
      if (state.activeTaxRule.isVerified)
        AccountantExportScope.normalizeYear(state.activeTaxRule.financialYear):
            state.activeTaxRule,
    };
    state.addListener(_refresh);
    _loadRules(state);
    _inspect();
  }

  @override
  void didUpdateWidget(covariant TaxSummaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scopeRequest != widget.scopeRequest) {
      _vehicleId = widget.initialVehicleId;
      _financialYear = widget.initialFinancialYear;
      _inspect();
    }
  }

  @override
  void dispose() {
    _generation++;
    _appState?.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final state = _appState!;
    final serviceRules = state.taxRuleService.rulesByYear;
    if (serviceRules.isNotEmpty) {
      _rules = {
        ..._rules,
        ...serviceRules,
        if (state.activeTaxRule.isVerified)
          AccountantExportScope.normalizeYear(
              state.activeTaxRule.financialYear): state.activeTaxRule,
      };
    }
    final report = _report;
    if (_inspectedVehicleId != report.vehicle?.id ||
        _inspectedFinancialYear != report.financialYear ||
        !listEquals(_inspectedExpenses, report.expenses)) {
      _inspect();
    } else {
      setState(() {});
    }
  }

  Future<void> _inspect() async {
    final generation = ++_generation;
    final report = _report;
    _inspectedExpenses = List.of(report.expenses);
    _inspectedVehicleId = report.vehicle?.id;
    _inspectedFinancialYear = report.financialYear;
    setState(() {
      _receiptFiles = const {};
      _checking = true;
      _checkFailed = false;
    });
    try {
      final files =
          await widget.evidenceService.inspectReceipts(report.expenses);
      if (!mounted || generation != _generation) return;
      setState(() {
        _receiptFiles = files;
        _checking = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _checking = false;
        _checkFailed = true;
      });
    }
  }

  Future<void> _loadRules(AppState state) async {
    final rules = await AccountantExportScope.loadRules(state);
    if (mounted && identical(state, _appState)) {
      setState(() => _rules = rules);
    }
  }

  Future<void> _primaryAction(EvidenceReviewReport report) async {
    if (_exporting || !report.canExport || _rule == null) return;
    HapticFeedback.mediumImpact();
    final state = _appState!;
    final vehicleId = report.vehicle!.id;
    final year = report.financialYear;
    setState(() => _exporting = true);
    try {
      if (widget.onSend != null) {
        await widget.onSend!(context, state);
      } else {
        await TaxPackShareHelper.shareTaxPack(context, state,
            vehicleId: vehicleId, financialYear: year);
        if (VehicleClassificationEngine.canIllustrateCarMethods(
                report.vehicle) &&
            state.currentUser?.id != null &&
            state.currentUser?.accessToken != null) {
          await _shareAccountantLink(state, year);
        }
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
        _inspect();
      }
    }
  }

  Future<void> _shareAccountantLink(AppState state, String fyLabel) async {
    try {
      final shareService = AccountantShareService();
      var userId = state.currentUser?.id;
      var accessToken = state.currentUser?.accessToken;
      if (userId == null || accessToken == null) {
        final anon = await shareService.signInAnonymously();
        userId = anon.userId;
        accessToken = anon.accessToken;
      }
      final link = await shareService.createShareLink(
        userId: userId,
        accessToken: accessToken,
        fyLabel: fyLabel,
      );
      await Clipboard.setData(ClipboardData(text: link.shareUri.toString()));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Raw account records link copied (14 days; not a scoped tax claim).'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create share link: $e')),
      );
    }
  }

  void _reviewRecords() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EvidenceReviewScreen(
            appState: _appState!,
            vehicleId: _selectedVehicle?.id,
            financialYear: _year,
            onOpenPack: () => Navigator.of(context).pop()),
      ));

  Future<void> _addVehicle() async {
    final state = _appState!;
    final vehicle = await Navigator.of(context).push<Vehicle>(
      MaterialPageRoute(
        builder: (routeContext) => VehicleSetupFlow(
          onVehicleCreated: (created) =>
              Navigator.of(routeContext).pop(created),
          onCancel: () => Navigator.of(routeContext).pop(),
        ),
      ),
    );
    if (!mounted || vehicle == null) return;
    await state.addVehicle(vehicle);
    if (!mounted) return;
    setState(() => _vehicleId = vehicle.id);
    _inspect();
  }

  void _viewRecords() {
    if (_selectedVehicle?.id == _appState!.primaryVehicle?.id &&
        _year ==
            AccountantExportScope.normalizeYear(
                _appState!.activeTaxRule.financialYear) &&
        widget.onViewTrips != null) {
      widget.onViewTrips!();
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => TripsLedgerTab(
                appState: _appState!,
                initialVehicleId: _selectedVehicle?.id,
                financialYear: _year,
              )));
    }
  }

  List<String> _availableYears(AppState state) {
    const periods = AtoTaxPeriodEngine();
    final years = <String>{
      _year,
      AccountantExportScope.normalizeYear(state.activeTaxRule.financialYear),
      ..._rules.keys.map(AccountantExportScope.normalizeYear),
      ...state.trips.map((t) => AccountantExportScope.normalizeYear(
          periods.forDate(t.date).shortLabel)),
      ...state.expenses.map((e) => AccountantExportScope.normalizeYear(
          periods.forDate(e.date).shortLabel)),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    return years;
  }

  Widget _scopeSelectors() {
    final state = _appState!;
    final years = _availableYears(state);
    final yearPicker = DropdownButtonFormField<String>(
      key: ValueKey('export-year-$_year'),
      initialValue: _year,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Financial year',
        filled: true,
        fillColor: AppColor.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: R.controlR,
          borderSide: const BorderSide(color: AppColor.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: R.controlR,
          borderSide: const BorderSide(color: AppColor.hairline),
        ),
      ),
      items: years
          .map((year) => DropdownMenuItem(
              value: year,
              child: Text('FY $year',
                  maxLines: 1, overflow: TextOverflow.ellipsis)))
          .toList(),
      onChanged: _exporting
          ? null
          : (value) {
              if (value == null || value == _year) return;
              setState(() => _financialYear = value);
              _inspect();
            },
    );
    final vehiclePicker = DropdownButtonFormField<String>(
      key: ValueKey('export-vehicle-${_selectedVehicle?.id}'),
      initialValue: _selectedVehicle?.id,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Vehicle',
        filled: true,
        fillColor: AppColor.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: R.controlR,
          borderSide: const BorderSide(color: AppColor.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: R.controlR,
          borderSide: const BorderSide(color: AppColor.hairline),
        ),
      ),
      hint: const Text('No vehicles'),
      items: state.vehicles
          .map((vehicle) => DropdownMenuItem(
              value: vehicle.id,
              child: Text(vehicle.displayName,
                  maxLines: 1, overflow: TextOverflow.ellipsis)))
          .toList(),
      onChanged: _exporting || state.vehicles.isEmpty
          ? null
          : (value) {
              if (value == null || value == _selectedVehicle?.id) return;
              setState(() => _vehicleId = value);
              _inspect();
            },
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 360 || AppTextScale.isAccessibility(context)) {
        return Column(children: [
          yearPicker,
          const SizedBox(height: S.md),
          vehiclePicker,
        ]);
      }
      return Row(children: [
        Expanded(child: yearPicker),
        const SizedBox(width: S.md),
        Expanded(child: vehiclePicker),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final vehicle = report.vehicle;
    final rule = _rule;
    final summary = _summaryFor(report, rule);
    final isCpk =
        (vehicle?.taxMethod ?? TaxMethod.centsPerKm) == TaxMethod.centsPerKm;
    final canIllustrate =
        VehicleClassificationEngine.canIllustrateCarMethods(vehicle);
    final needsEligibility = vehicle != null &&
        !VehicleClassificationEngine.canIssueCarClaim(vehicle);
    final needsCapacity = vehicle != null &&
        VehicleClassificationEngine.eligibility(vehicle) ==
            VehicleTaxEligibility.needsCapacity;
    final showAutoCompare = canIllustrate &&
        vehicle != null &&
        (vehicle.isAutoCompareEnabled ||
            (vehicle.autoCompareBoth &&
                vehicle.taxMethod != TaxMethod.actualExpenses));
    final needsVehicle = _appState!.vehicles.isEmpty;
    final needsRecords = vehicle != null && !report.hasRecords;
    final showReviewFirst = report.hasRecords &&
        (needsEligibility ||
            _checking ||
            _checkFailed ||
            report.items.isNotEmpty);
    final (actionLabel, actionIcon, VoidCallback? action) = needsEligibility
        ? (
            needsCapacity ? 'Check vehicle capacity' : 'Use actual costs',
            Icons.info_outline,
            () async {
              if (needsCapacity) {
                final result =
                    await showVehicleCapacityDialog(context, vehicle);
                if (result != null && mounted) {
                  final saved = await _appState!.updateVehicleCapacity(
                      vehicle.id,
                      payloadKg: result.payload,
                      seatingCapacity: result.seats);
                  if (mounted && !saved)
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Could not save capacity. Try again.')));
                }
              } else {
                _appState!.updateVehicleTaxMethod(
                    vehicle.id, TaxMethod.actualExpenses);
              }
            }
          )
        : switch ((
            needsVehicle,
            needsRecords,
          )) {
            (true, _) => ('Add vehicle', Icons.add, _addVehicle),
            (_, true) => ('Open Trips', Icons.route_outlined, _viewRecords),
            _ => (
                'Review pack',
                Icons.folder_zip_outlined,
                !report.canExport || rule == null
                    ? null
                    : () => _primaryAction(report),
              ),
          };
    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      footerPadding: const EdgeInsets.fromLTRB(S.xl, S.md, S.xl, S.lg),
      bottomAction: FilledButton.icon(
        key: const ValueKey('tax-primary-action'),
        onPressed: _exporting ? null : action,
        style: FilledButton.styleFrom(
          backgroundColor: AppColor.brand,
          foregroundColor: AppColor.onNavy,
          elevation: 0,
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: AppType.bodyStrong.copyWith(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
        icon: _exporting
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColor.onNavy,
                ),
              )
            : Icon(actionIcon, size: 22),
        label: Text(_exporting ? 'Preparing pack…' : actionLabel,
            textAlign: TextAlign.center),
      ),
      bodyBuilder: (context, budget) {
        final sectionSpacing = budget.isCompact ? S.md : S.lg;
        final prioritizeSummary =
            budget.isCompact && budget.isAccessibilityText && vehicle != null;
        final scope = _buildScopeCard(report: report, rule: rule);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            S.xl,
            S.md,
            S.xl,
            budget.isCompact ? S.lg : S.xxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!needsVehicle && !prioritizeSummary) ...[
                scope,
                SizedBox(height: sectionSpacing),
              ],
              if (rule == null) ...[
                _sectionCard(
                  const ListTile(
                    leading: Icon(Icons.info_outline, color: AppColor.inkMuted),
                    title: Text('Tax settings are unavailable for this year',
                        style: AppType.bodyStrong),
                    subtitle: Text('Choose another year or try again later.',
                        style: AppType.secondary),
                  ),
                ),
                SizedBox(height: sectionSpacing),
              ],
              if (showReviewFirst) ...[
                _buildReadiness(report),
                SizedBox(height: sectionSpacing),
              ],
              _buildPackOverview(
                report,
                summary: summary,
                rule: rule,
                isCpk: isCpk,
                budget: budget,
                estimate: !canIllustrate ||
                        summary == null ||
                        !report.hasRecords
                    ? null
                    : (isCpk ? summary.centsPerKmClaim : summary.logbookClaim),
                showAutoCompare: showAutoCompare,
              ),
              SizedBox(height: sectionSpacing),
              if (report.hasRecords && !showReviewFirst) ...[
                _buildReadiness(report),
                SizedBox(height: sectionSpacing),
              ],
              if (!needsVehicle && prioritizeSummary) ...[
                scope,
                SizedBox(height: sectionSpacing),
              ],
              if (report.hasRecords &&
                  summary != null &&
                  rule != null &&
                  showAutoCompare) ...[
                _buildAutoCompareCard(
                  summary: summary,
                  taxRule: rule,
                  vehicle: vehicle,
                  isCpk: isCpk,
                  budget: budget,
                ),
                SizedBox(height: sectionSpacing),
              ],
              _buildPackContents(hasRecords: report.hasRecords),
              if (canIllustrate &&
                  report.hasRecords &&
                  summary != null &&
                  rule != null) ...[
                SizedBox(height: sectionSpacing),
                _sectionCard(
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      leading: const Icon(Icons.calculate_outlined,
                          color: AppColor.inkMuted),
                      childrenPadding:
                          const EdgeInsets.fromLTRB(S.md, 0, S.md, S.md),
                      title: const Text('Calculation details',
                          style: AppType.bodyStrong),
                      subtitle: Text(
                        '${(rule.centsPerKmRate * 100).round()}¢/km · ${rule.legislativeRef ?? 'ATO rate'}',
                        style: AppType.secondary,
                      ),
                      children: [
                        _buildCompactTaxClaimStrip(
                          taxRule: rule,
                          businessKm: summary.businessKm,
                          totalClaim: isCpk
                              ? summary.centsPerKmClaim
                              : summary.logbookClaim,
                          isCpk: isCpk,
                          primaryVehicle: vehicle,
                        ),
                        if (!showAutoCompare &&
                            vehicle?.taxMethod != TaxMethod.actualExpenses)
                          _buildArbitrageAdvisorCard(summary: summary),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildScopeCard({
    required EvidenceReviewReport report,
    required AtoTaxRule? rule,
  }) {
    final vehicle = report.vehicle;
    final rateLabel =
        rule == null ? null : '${(rule.centsPerKmRate * 100).round()}¢/km';
    final syncLabel = _appState!.taxRuleService.hasSyncedFromCloud
        ? 'Cloud synced'
        : 'Offline cache';
    return _sectionCard(
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const PageStorageKey('tax-report-scope'),
          initiallyExpanded: vehicle == null,
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColor.brandTint,
              borderRadius: R.controlR,
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: AppColor.brand,
              size: 18,
            ),
          ),
          title: const Text('Vehicle and year', style: AppType.bodyStrong),
          subtitle: Text(
            vehicle == null
                ? 'FY ${report.financialYear}${rateLabel != null ? ' · $rateLabel' : ''}'
                : '${vehicle.displayName} · FY ${report.financialYear}${rateLabel != null ? ' · $rateLabel' : ''}',
            style: AppType.secondary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          childrenPadding: const EdgeInsets.fromLTRB(S.md, S.xs, S.md, S.md),
          children: [
            _scopeSelectors(),
            if (rule != null) ...[
              const SizedBox(height: S.sm),
              Row(
                children: [
                  Icon(
                    _appState!.taxRuleService.hasSyncedFromCloud
                        ? Icons.cloud_done_outlined
                        : Icons.storage_outlined,
                    size: 14,
                    color: AppColor.inkSubtle,
                  ),
                  const SizedBox(width: S.xs),
                  Expanded(
                    child: Text(
                      '$syncLabel · ATO ${rule.financialYear} ($rateLabel)',
                      style: AppType.navLabel.copyWith(
                        color: AppColor.inkSubtle,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionCard(Widget child, {Key? key}) => Material(
        key: key,
        color: AppColor.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(R.card)),
          side: BorderSide(color: AppColor.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  Widget _buildPackOverview(
    EvidenceReviewReport report, {
    required TaxSummary? summary,
    required AtoTaxRule? rule,
    required bool isCpk,
    required ViewportBudget budget,
    double? estimate,
    bool showAutoCompare = false,
  }) {
    final vehicle = report.vehicle;
    final needsVehicle = _appState!.vehicles.isEmpty;
    if (vehicle == null || !report.hasRecords || estimate == null) {
      return _sectionCard(
        Padding(
          padding: const EdgeInsets.all(S.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                switch (vehicle) {
                  null => needsVehicle
                      ? 'Add a vehicle to get started'
                      : 'Choose a vehicle',
                  _ when !report.hasRecords =>
                    'No records for this financial year',
                  _ => 'Your vehicle records',
                },
                style: AppType.section,
              ),
              const SizedBox(height: S.xs),
              Text(
                vehicle == null
                    ? 'Your accountant pack covers one vehicle and one financial year.'
                    : !VehicleClassificationEngine.canIssueCarClaim(vehicle)
                        ? 'Confirm vehicle capacity and eligible tax method. Your records are unchanged.'
                        : vehicle.taxMethod == TaxMethod.actualExpenses
                            ? 'Actual costs records are available for accountant review; no statutory car deduction is calculated.'
                            : 'Open Trips to add a record, or choose another vehicle or year.',
                style: AppType.secondary,
              ),
            ],
          ),
        ),
        key: const ValueKey('accountant-pack-overview'),
      );
    }

    final maxKm = rule?.centsPerKmMaxKm ?? 5000.0;
    final businessKm = summary?.businessKm ?? 0.0;
    final cpkProgress = maxKm > 0 ? (businessKm / maxKm).clamp(0.0, 1.0) : 0.0;

    return Material(
      key: const ValueKey('accountant-pack-overview'),
      color: AppColor.surfaceNavy,
      borderRadius: R.cardR,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(S.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: S.sm,
              runSpacing: S.xs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Estimated deduction',
                  style:
                      AppType.secondary.copyWith(color: AppColor.onNavyMuted),
                ),
                Wrap(
                  spacing: S.xs,
                  runSpacing: S.xs,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: S.sm, vertical: S.xxs),
                      decoration: BoxDecoration(
                        color: AppColor.navyRaised,
                        borderRadius: R.chipR,
                        border: Border.all(color: AppColor.navyLine),
                      ),
                      child: Text(
                        '${vehicle.taxMethod.title} · FY ${report.financialYear}',
                        style: AppType.navLabel.copyWith(
                          color: AppColor.onNavyMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (showAutoCompare)
                      Container(
                        key: const ValueKey('auto-compare-badge'),
                        padding: const EdgeInsets.symmetric(
                            horizontal: S.sm, vertical: S.xxs),
                        decoration: BoxDecoration(
                          color: AppColor.brand.withValues(alpha: 0.25),
                          borderRadius: R.chipR,
                        ),
                        child: Text(
                          'Auto-compare',
                          style: AppType.navLabel.copyWith(
                            color: AppColor.brandTint,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: S.sm),
            DisplayTextClamp(
              child: Text(
                Formatters.currency(estimate),
                style: AppType.metricHero.copyWith(color: AppColor.onNavy),
              ),
            ),
            if (isCpk && rule != null) ...[
              const SizedBox(height: S.md),
              Wrap(
                spacing: S.md,
                runSpacing: S.xxs,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    '${Formatters.distance(businessKm)} business',
                    style: AppType.navLabel.copyWith(
                      color: AppColor.onNavyMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${maxKm.toStringAsFixed(0)} km cap',
                    style: AppType.navLabel.copyWith(
                      color: AppColor.navy300,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: S.xs),
              ClipRRect(
                borderRadius: R.chipR,
                child: LinearProgressIndicator(
                  value: cpkProgress,
                  minHeight: 6,
                  backgroundColor: AppColor.navyRaised,
                  color: cpkProgress >= 1.0
                      ? AppColor.attention
                      : AppColor.brandBright,
                ),
              ),
            ],
            const SizedBox(height: S.md),
            const Divider(height: 1, color: AppColor.navyLine),
            const SizedBox(height: S.md),
            if (budget.isAccessibilityText || budget.isCompact)
              Wrap(
                spacing: S.lg,
                runSpacing: S.md,
                children: [
                  _heroStat(
                    'Trips',
                    '${report.trips.length} ${report.trips.length == 1 ? 'trip' : 'trips'}',
                  ),
                  _heroStat(
                    'Expenses',
                    '${report.expenses.length} ${report.expenses.length == 1 ? 'expense' : 'expenses'}',
                  ),
                  _heroStat(
                    isCpk ? 'ATO Rate' : 'Business use',
                    isCpk && rule != null
                        ? '${(rule.centsPerKmRate * 100).round()}¢/km'
                        : '${(summary?.businessPercentage ?? 0).toStringAsFixed(0)}%',
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: _heroStat(
                      'Trips',
                      '${report.trips.length} ${report.trips.length == 1 ? 'trip' : 'trips'}',
                    ),
                  ),
                  Expanded(
                    child: _heroStat(
                      'Expenses',
                      '${report.expenses.length} ${report.expenses.length == 1 ? 'expense' : 'expenses'}',
                    ),
                  ),
                  Expanded(
                    child: _heroStat(
                      isCpk ? 'ATO Rate' : 'Business use',
                      isCpk && rule != null
                          ? '${(rule.centsPerKmRate * 100).round()}¢/km'
                          : '${(summary?.businessPercentage ?? 0).toStringAsFixed(0)}%',
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _heroStat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppType.navLabel.copyWith(color: AppColor.navy300),
          ),
          const SizedBox(height: S.xxs),
          Text(
            value,
            style: AppType.bodyStrong.copyWith(
              color: AppColor.onNavy,
              fontFeatures: AppType.tabular,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );

  Widget _buildPackContents({required bool hasRecords}) => _sectionCard(
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            leading:
                const Icon(Icons.folder_outlined, color: AppColor.inkMuted),
            title: Text(
              hasRecords ? 'What’s in the pack' : 'What the pack includes',
              style: AppType.bodyStrong,
            ),
            subtitle: const Text('PDF, spreadsheet and available receipts',
                style: AppType.secondary),
            children: [
              _packFile(Icons.picture_as_pdf_outlined, 'Summary report',
                  'PDF · summary and items to review'),
              _packFile(Icons.table_chart_outlined, 'Detailed records',
                  'Excel · trips and expenses'),
              _packFile(Icons.receipt_long_outlined, 'Receipt files',
                  'Copies of available receipt files'),
            ],
          ),
        ),
      );

  Widget _packFile(IconData icon, String title, String detail) => ListTile(
        dense: true,
        minVerticalPadding: 8,
        minTileHeight: 56,
        leading: Icon(icon, color: AppColor.brand, size: 22),
        title: Text(title, style: AppType.bodyStrong),
        subtitle: Text(detail, style: AppType.secondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: S.md),
      );

  Widget _buildReadiness(EvidenceReviewReport report) {
    final tripCount = report.items.whereType<TripReviewItem>().length;
    final expenseCount = report.items.whereType<ExpenseReviewItem>().length;
    final setupCount = report.items
        .where((item) =>
            item is OdometerReviewItem ||
            (item is SetupReviewItem &&
                item.reason != SetupReviewReason.noRecords))
        .length;
    final eligibilityBlocked = report.vehicle != null &&
        !VehicleClassificationEngine.canIssueCarClaim(report.vehicle!);
    final headline = _checking
        ? 'Checking receipt files…'
        : _checkFailed
            ? 'Couldn’t check receipt files'
            : report.items.isEmpty
                ? 'No records need attention'
                : '${report.items.length} ${report.items.length == 1 ? 'item needs' : 'items need'} attention';
    final checksComplete =
        report.canExport && !_checking && !_checkFailed && report.items.isEmpty;

    return Material(
      color: AppColor.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: checksComplete
              ? AppColor.positive.withValues(alpha: 0.5)
              : AppColor.hairline,
          width: checksComplete ? 1.5 : 1.0,
        ),
        borderRadius: R.cardR,
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(S.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: S.sm, vertical: S.xxs),
                  decoration: BoxDecoration(
                    color: checksComplete
                        ? AppColor.positiveTint
                        : report.items.isNotEmpty || _checkFailed
                            ? AppColor.attentionTint
                            : AppColor.surfaceMuted,
                    borderRadius: R.chipR,
                  ),
                  child: Text(
                    checksComplete ? 'Checks complete' : 'Record check',
                    style: AppType.navLabel.copyWith(
                      color: checksComplete
                          ? AppColor.positiveInk
                          : report.items.isNotEmpty || _checkFailed
                              ? AppColor.attentionInk
                              : AppColor.inkMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.sm),
            Text(headline, style: AppType.cardTitle),
            if (eligibilityBlocked) ...[
              const SizedBox(height: S.sm),
              const Text(
                  'Confirm vehicle capacity and eligible tax method before preparing a car claim.',
                  style: AppType.secondary),
            ],
            if (_checking && report.hasRecords) ...[
              const SizedBox(height: S.md),
              const LinearProgressIndicator(),
            ],
            if (_checkFailed && report.hasRecords) ...[
              const SizedBox(height: S.sm),
              const Text(
                  'Could not check receipt files. Your records are still available to review.',
                  style: AppType.secondary),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _inspect,
                  icon: const Icon(Icons.refresh, size: 20),
                  label: const Text('Retry receipt check'),
                ),
              ),
            ],
            for (final item in report.items.take(3))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.description, style: AppType.bodyStrong),
                subtitle: switch (item) {
                  TripReviewItem() => Text(
                      Formatters.dateTime(report.trips
                          .firstWhere((t) => t.id == item.tripId)
                          .date),
                      style: AppType.secondary,
                    ),
                  ExpenseReviewItem() => Builder(builder: (_) {
                      final expense = report.expenses
                          .firstWhere((e) => e.id == item.expenseId);
                      return Text(
                        '${expense.supplier ?? expense.category.displayName} · ${Formatters.date(expense.date)}',
                        style: AppType.secondary,
                      );
                    }),
                  _ => null,
                },
                trailing:
                    const Icon(Icons.chevron_right, color: AppColor.inkSubtle),
                onTap: () async {
                  final generation = _generation;
                  await openEvidenceItem(context, _appState!, report, item);
                  if (!mounted) return;
                  if (item is ExpenseReviewItem && generation == _generation) {
                    await _inspect();
                  } else {
                    _refresh();
                  }
                },
              ),
            if (report.hasRecords) ...[
              const SizedBox(height: S.xs),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _reviewRecords(),
                  child: Text(_checking || _checkFailed
                      ? 'Review records'
                      : report.items.isEmpty
                          ? 'Review records'
                          : 'Review ${report.items.length} ${report.items.length == 1 ? 'item' : 'items'}'),
                ),
              ),
            ],
            if (report.vehicle != null) ...[
              const SizedBox(height: S.xs),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  title:
                      const Text('Record checklist', style: AppType.bodyStrong),
                  subtitle: const Text('View the records behind this summary',
                      style: AppType.secondary),
                  children: [
                    const SizedBox(height: S.sm),
                    _statusRow(Icons.route_outlined, 'Trip details', tripCount,
                        'to review'),
                    _statusRow(
                        Icons.receipt_long_outlined,
                        'Receipts',
                        expenseCount,
                        _checking || _checkFailed
                            ? 'awaiting file check'
                            : 'to review',
                        unresolved: _checking || _checkFailed),
                    if (setupCount > 0)
                      _statusRow(Icons.directions_car_outlined,
                          'Vehicle & odometer', setupCount, 'to review'),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title:
                          const Text('Trip history', style: AppType.bodyStrong),
                      subtitle: Text('${report.trips.length} drives recorded',
                          style: AppType.secondary),
                      trailing: TextButton(
                        onPressed: _viewRecords,
                        child: const Text('View'),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Business trip details',
                          style: AppType.bodyStrong),
                      subtitle: Text(
                          report.trips.isEmpty
                              ? 'No trips recorded yet'
                              : '$tripCount trips to review',
                          style: AppType.secondary),
                      onTap:
                          report.trips.isEmpty ? null : () => _reviewRecords(),
                      trailing: report.trips.isEmpty
                          ? null
                          : const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusRow(IconData icon, String title, int count, String suffix,
      {bool unresolved = false}) {
    final pending = count > 0 || unresolved;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 20,
      leading: Icon(icon, color: AppColor.inkMuted, size: 20),
      title: Text(title, style: AppType.bodyStrong),
      subtitle: Text(
          unresolved
              ? suffix
              : count > 0
                  ? '$count $suffix'
                  : 'No outstanding checks',
          style: AppType.secondary.copyWith(
              color: pending ? AppColor.attentionInk : AppColor.inkMuted)),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: () => _reviewRecords(),
    );
  }

  Widget _buildCompactTaxClaimStrip({
    required AtoTaxRule taxRule,
    required double businessKm,
    required double totalClaim,
    required bool isCpk,
    required Vehicle? primaryVehicle,
  }) {
    final rateCents = (taxRule.centsPerKmRate * 100).toInt();
    return Container(
      padding: const EdgeInsets.all(S.lg),
      decoration: BoxDecoration(
          color: AppColor.surfaceMuted,
          border: Border.all(color: AppColor.hairline),
          borderRadius: R.cardR),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Estimated deduction', style: AppType.bodyStrong),
        const SizedBox(height: S.sm),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(Formatters.currency(totalClaim),
              style: AppType.title.copyWith(fontFeatures: AppType.tabular)),
        ),
        const SizedBox(height: S.sm),
        Text(
            isCpk
                ? 'Cents per kilometre · $rateCents¢/km'
                : '${primaryVehicle?.taxMethod.title ?? 'Logbook'} · Recorded expenses',
            style: AppType.secondary),
        if (isCpk) ...[
          const SizedBox(height: S.sm),
          Text(
              '${Formatters.distance(businessKm)} business recorded · Calculation limited to ${taxRule.centsPerKmMaxKm.toStringAsFixed(0)} km',
              style: AppType.secondary),
          if (businessKm >= taxRule.centsPerKmMaxKm)
            Text('Kilometre limit reached for this estimate.',
                style:
                    AppType.secondary.copyWith(color: AppColor.attentionInk)),
        ],
        const SizedBox(height: S.sm),
        const Text(
            'Based on the records entered so far. This is a deduction estimate, not a tax refund.',
            style: AppType.secondary),
      ]),
    );
  }

  Widget _buildAutoCompareCard({
    required TaxSummary summary,
    required AtoTaxRule taxRule,
    required Vehicle vehicle,
    required bool isCpk,
    required ViewportBudget budget,
  }) {
    final rateCents = (taxRule.centsPerKmRate * 100).toInt();
    final diff = summary.taxSavingsDiff;
    final hasMeaningfulDiff = diff >= 0.01;
    final logbookLeads =
        hasMeaningfulDiff && summary.logbookClaim > summary.centsPerKmClaim;
    final cpkLeads =
        hasMeaningfulDiff && summary.centsPerKmClaim > summary.logbookClaim;
    final canSwitchPrimary = vehicle.id == _appState?.primaryVehicle?.id;
    final shouldOfferSwitchToCpk = canSwitchPrimary && !isCpk && cpkLeads;
    final shouldOfferSwitchToLogbook =
        canSwitchPrimary && isCpk && logbookLeads;

    final logbookTile = _buildMethodEstimateTile(
      key: const ValueKey('auto-compare-logbook-tile'),
      title: 'Logbook',
      amount: summary.logbookClaim,
      detail: '${summary.businessPercentage.toStringAsFixed(0)}% business use',
      isLeading: logbookLeads,
      isActiveForPack: !isCpk,
    );
    final cpkTile = _buildMethodEstimateTile(
      key: const ValueKey('auto-compare-cpk-tile'),
      title: 'Cents / km',
      amount: summary.centsPerKmClaim,
      detail:
          '$rateCents¢/km · up to ${taxRule.centsPerKmMaxKm.toStringAsFixed(0)} km',
      isLeading: cpkLeads,
      isActiveForPack: isCpk,
    );

    final statusSummary = !hasMeaningfulDiff
        ? 'Both methods produce the same estimate from current records.'
        : logbookLeads
            ? 'Logbook estimate is ${Formatters.currency(diff)} higher from current records.'
            : 'Cents per km estimate is ${Formatters.currency(diff)} higher from current records.';

    return Container(
      key: const ValueKey('auto-compare-card'),
      padding: const EdgeInsets.all(S.lg),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: S.sm,
            runSpacing: S.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Compare method estimates', style: AppType.cardTitle),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.sm, vertical: S.xxs),
                decoration: BoxDecoration(
                  color: AppColor.brandTint,
                  borderRadius: R.chipR,
                ),
                child: Text(
                  'Auto-compare',
                  style: AppType.navLabel.copyWith(
                    color: AppColor.brand,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.xs),
          Text(statusSummary, style: AppType.secondary),
          const SizedBox(height: S.md),
          LayoutBuilder(
            builder: (context, constraints) {
              if (budget.isAccessibilityText || constraints.maxWidth < 260) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    logbookTile,
                    const SizedBox(height: S.sm),
                    cpkTile,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: logbookTile),
                    const SizedBox(width: S.md),
                    Expanded(child: cpkTile),
                  ],
                ),
              );
            },
          ),
          if (shouldOfferSwitchToCpk || shouldOfferSwitchToLogbook) ...[
            const SizedBox(height: S.md),
            OutlinedButton(
              key: const ValueKey('auto-compare-switch-method'),
              onPressed: _exporting
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      _appState?.updateVehicleTaxMethod(
                        vehicle.id,
                        shouldOfferSwitchToCpk
                            ? TaxMethod.centsPerKm
                            : TaxMethod.logbook,
                      );
                    },
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColor.ink,
                side: const BorderSide(color: AppColor.line),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: R.controlR),
              ),
              child: Text(
                shouldOfferSwitchToCpk
                    ? 'Switch pack to Cents per km'
                    : 'Switch pack to Logbook',
                textAlign: TextAlign.center,
              ),
            ),
          ],
          const SizedBox(height: S.md),
          const Text(
            'These estimates use the records available. A different method may require additional evidence. Review the method and records with your accountant before changing.',
            style: AppType.secondary,
          ),
        ],
      ),
    );
  }

  Widget _buildMethodEstimateTile({
    required Key key,
    required String title,
    required double amount,
    required String detail,
    required bool isLeading,
    required bool isActiveForPack,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(S.md),
      decoration: BoxDecoration(
        color: isLeading ? AppColor.positiveTint : AppColor.surfaceMuted,
        borderRadius: R.controlR,
        border: Border.all(
          color: isLeading
              ? AppColor.positive.withValues(alpha: 0.4)
              : AppColor.hairline,
          width: isLeading ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: S.xs,
            runSpacing: S.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: AppType.bodyStrong),
              if (isLeading)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6, vertical: S.xxs),
                  decoration: BoxDecoration(
                    color: AppColor.positiveTintStrong,
                    borderRadius: R.chipR,
                  ),
                  child: Text(
                    'Higher',
                    style: AppType.navLabel.copyWith(
                      color: AppColor.positiveInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: S.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Formatters.currency(amount),
              style: AppType.metricSmall,
            ),
          ),
          const SizedBox(height: S.xs),
          Text(detail, style: AppType.secondary),
          if (isActiveForPack) ...[
            const SizedBox(height: S.xs),
            Text(
              'Selected for pack',
              style: AppType.navLabel.copyWith(
                color: AppColor.inkSubtle,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildArbitrageAdvisorCard({
    required TaxSummary summary,
  }) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title:
            const Text('Compare method estimates', style: AppType.bodyStrong),
        subtitle: const Text('View amounts and evidence requirements',
            style: AppType.secondary),
        childrenPadding: const EdgeInsets.only(bottom: S.md),
        children: [
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cents / km estimate'),
              subtitle: Text(Formatters.currency(summary.centsPerKmClaim),
                  style: AppType.cardNumeric)),
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Logbook estimate'),
              subtitle: Text(Formatters.currency(summary.logbookClaim),
                  style: AppType.cardNumeric)),
          const Text(
              'These estimates use the records available. A different method may require additional evidence. Review the method and records with your accountant before changing.',
              style: AppType.secondary),
        ],
      ),
    );
  }
}
