import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../../core/layout/app_text_scale.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/annual_odometer.dart';
import '../../../data/models/vehicle.dart';
import '../../../services/engine/accountant_handoff_service.dart';
import '../../../services/engine/accounting_export_validator.dart';
import '../../../services/engine/tax_email_dispatch_service.dart';
import '../../../state/app_state.dart';
import '../../widgets/adaptive_row.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../logbook/logbook_progress_screen.dart';

/// Review tax records Screen
/// Gives the taxpayer 100% confidence before handing off vehicle records to their accountant.
/// Shows:
/// 1. Vehicle & Tax Method summary
/// 2. Pre-flight health checklist (unspecified trips, receipts, odometer continuity)
/// 3. Clear preview of the EXACT 2 deliverable files:
///    - Case 1 (CPK): [Summary_Declaration.pdf] + [Trip_Ledger.csv]
///    - Case 2 (Logbook): [Master_Tax_Report.pdf] + [Tax_Data.xlsx]
/// 4. 1-tap dispatch to Accountant
class PreFlightReviewScreen extends StatefulWidget {
  final AppState appState;
  final Directory? outputDirectory;
  final AccountantHandoffPackage? initialPackage;
  final ValidationResult? validationResult;
  final Future<void> Function()? onExport;

  const PreFlightReviewScreen({
    super.key,
    required this.appState,
    this.outputDirectory,
    this.initialPackage,
    this.validationResult,
    this.onExport,
  });

  static Future<void> show(
    BuildContext context, {
    required AppState appState,
    Directory? outputDirectory,
    AccountantHandoffPackage? initialPackage,
    ValidationResult? validationResult,
    Future<void> Function()? onExport,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PreFlightReviewScreen(
          appState: appState,
          outputDirectory: outputDirectory,
          initialPackage: initialPackage,
          validationResult: validationResult,
          onExport: onExport,
        ),
      ),
    );
  }

  @override
  State<PreFlightReviewScreen> createState() => _PreFlightReviewScreenState();
}

class _PreFlightReviewScreenState extends State<PreFlightReviewScreen> {
  bool _isLoading = false;
  AccountantHandoffPackage? _package;
  late ValidationResult _validationResult;
  final Set<String> _acknowledgedWarningCodes = {};
  int? _pdfBytes;
  int? _dataBytes;

  bool get _allWarningsAcknowledged =>
      _validationResult.warnings.every((w) => _acknowledgedWarningCodes.contains(w.code));

  bool get _canProceedToExport =>
      _validationResult.canExport && _allWarningsAcknowledged;

  @override
  void initState() {
    super.initState();
    _validationResult = widget.validationResult ??
        const AccountingExportValidator().validate(widget.appState);
    if (widget.initialPackage != null) {
      _package = widget.initialPackage;
      _isLoading = false;
      unawaited(_loadPackageFileSizes(widget.initialPackage!));
    } else {
      _preparePackage();
    }
  }

  Future<void> _loadPackageFileSizes(AccountantHandoffPackage package) async {
    try {
      final results = await Future.wait([
        package.pdfFile.length(),
        package.dataFile.length(),
      ]);
      if (!mounted) return;
      setState(() {
        _pdfBytes = results[0];
        _dataBytes = results[1];
      });
    } catch (_) {}
  }

  Future<void> _preparePackage() async {
    final vehicle = widget.appState.primaryVehicle;
    if (vehicle == null) return;

    setState(() => _isLoading = true);
    try {
      final tempDir = widget.outputDirectory ?? await getTemporaryDirectory();
      final userProfile = widget.appState.userProfile;
      final taxpayerName = userProfile.taxpayerName?.trim().isNotEmpty == true
          ? userProfile.taxpayerName
          : widget.appState.currentUser?.displayName;
      final abn = userProfile.abn;

      final package = await const AccountantHandoffService().buildPackage(
        vehicle: vehicle,
        taxRule: widget.appState.activeTaxRule,
        trips: widget.appState.trips,
        expenses: widget.appState.expenses,
        outputDirectory: tempDir,
        taxpayerName: taxpayerName,
        abn: abn,
      );
      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _package = package;
          _isLoading = false;
        });
        unawaited(_loadPackageFileSizes(package));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        AppToast.show(context, 'Couldn’t prepare tax records. Try again.', isError: true);
      }
    }
  }

  void _revalidate() {
    setState(() {
      _validationResult =
          const AccountingExportValidator().validate(widget.appState);
    });
    if (widget.initialPackage == null) {
      _preparePackage();
    }
  }

  Future<void> _showClosingOdometerDialog() async {
    final vehicle = widget.appState.primaryVehicle;
    if (vehicle == null) return;
    final trips = widget.appState.trips
        .where((t) => !t.isDeleted && t.vehicleId == vehicle.id && t.endOdometer > 0)
        .toList()
      ..sort((a, b) => b.endOdometer.compareTo(a.endOdometer));
    final suggested = trips.isNotEmpty
        ? trips.first.endOdometer
        : vehicle.initialOdometer;

    final savedValue = await showDialog<double>(
      context: context,
      builder: (_) => _ClosingOdometerDialog(initialValue: suggested),
    );

    if (savedValue != null && mounted) {
      final fy = widget.appState.activeTaxRule.financialYear;
      final existing = widget.appState.annualOdometers
          .where((a) => a.vehicleId == vehicle.id && a.financialYear == fy)
          .firstOrNull;
      final record = existing != null
          ? existing.copyWith(
              closingOdometer: savedValue,
              closingDate: DateTime.now(),
            )
          : AnnualVehicleOdometer(
              id: 'odo_${vehicle.id}_$fy',
              vehicleId: vehicle.id,
              financialYear: fy,
              openingDate: DateTime.now(),
              openingOdometer: vehicle.initialOdometer,
              closingDate: DateTime.now(),
              closingOdometer: savedValue,
            );
      widget.appState.recordAnnualOdometer(record);
      _revalidate();
    }
  }

  Future<void> _fixValidationError(String code) async {
    HapticFeedback.lightImpact();
    if (code == 'NO_CLOSING_ODOMETER') {
      await _showClosingOdometerDialog();
    } else if (code == 'NO_TRIPS') {
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _fixWarning(String code) async {
    HapticFeedback.lightImpact();
    if (code == 'SHORT_LOGBOOK') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChangeNotifierProvider<AppState>.value(
            value: widget.appState,
            child: const LogbookProgressScreen(),
          ),
        ),
      );
      if (mounted) _revalidate();
    }
  }

  Future<void> _handlePreviewPdf() async {
    final pkg = _package;
    if (pkg == null) return;

    HapticFeedback.lightImpact();
    final pdfBytes = await pkg.pdfFile.readAsBytes();
    if (!mounted) return;

    await Printing.layoutPdf(
      onLayout: (format) async => pdfBytes,
      name: pkg.pdfFile.uri.pathSegments.last,
    );
  }

  Future<void> _handleConfirmAndSend() async {
    final pkg = _package;
    if (pkg == null) return;

    if (widget.onExport != null) {
      HapticFeedback.mediumImpact();
      setState(() => _isLoading = true);
      try {
        await widget.onExport!();
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _isLoading = true);

    try {
      Rect? shareOrigin;
      final renderBox = context.findRenderObject();
      if (renderBox is RenderBox && renderBox.hasSize) {
        shareOrigin = renderBox.localToGlobal(Offset.zero) & renderBox.size;
      }

      final dispatchResult = await TaxEmailDispatchService.dispatchTaxPackEmail(
        attachmentPaths: pkg.attachmentPaths,
        subject: pkg.emailSubject,
        body: pkg.emailBody,
        sharePositionOrigin: shareOrigin,
      );

      if (!mounted) return;
      setState(() => _isLoading = false);

      final message = switch (dispatchResult) {
        EmailDispatchResult.sentViaMailApp => 'Sent 2 tax files to email',
        EmailDispatchResult.fallbackToShareSheet => 'Shared 2 tax files',
        EmailDispatchResult.failed => 'Failed to dispatch files',
      };

      AppToast.show(
        context,
        message,
        isError: dispatchResult == EmailDispatchResult.failed,
      );

      if (dispatchResult != EmailDispatchResult.failed) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppToast.show(context, 'Couldn’t share the files. Try again.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = widget.appState.primaryVehicle;
    final rule = widget.appState.activeTaxRule;

    if (vehicle == null) {
      return AdaptiveActionPage(
        backgroundColor: AppColor.canvas,
        appBar: AppBar(title: const Text('Review tax records')),
        bodyBuilder: (context, budget) => SizedBox(
          height: budget.maxHeight,
          child: const Center(child: Text('Add or select a vehicle to review its tax records.')),
        ),
      );
    }

    final isCpk = vehicle.taxMethod == TaxMethod.centsPerKm;
    final isInitialLoading = _isLoading && _package == null;

    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      appBar: AppBar(
        title: Text(
          'Review tax records',
          style: AppType.section.copyWith(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        backgroundColor: AppColor.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      footerPadding: const EdgeInsets.fromLTRB(S.lg, S.md, S.lg, S.lg),
      bottomAction: isInitialLoading
          ? null
          : AdaptiveRow(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(LucideIcons.eye, size: 16),
                    label: const Text('Preview PDF'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColor.surfaceNavy,
                      side: const BorderSide(color: AppColor.line),
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isLoading ? null : _handlePreviewPdf,
                  ),
                ),
                const SizedBox(width: S.md),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    key: const Key('export_button'),
                    icon: const Icon(LucideIcons.send, size: 16),
                    label: Text(
                        (_package?.reviewIssues.isNotEmpty ?? true)
                            ? 'Share draft for review'
                            : 'Share records'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColor.surfaceNavy,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    onPressed: (_isLoading || !_canProceedToExport)
                        ? null
                        : _handleConfirmAndSend,
                  ),
                ),
              ],
            ),
      bodyBuilder: (context, budget) {
        if (isInitialLoading) {
          return SizedBox(
            height: budget.maxHeight,
            child: const Center(child: CircularProgressIndicator()),
          );
        }

        final sectionGap = budget.isCompact ? S.md : 14.0;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            S.lg,
            budget.isCompact ? S.md : S.lg,
            S.lg,
            S.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(S.lg),
                decoration: BoxDecoration(
                  color: AppColor.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColor.line),
                ),
                child: AdaptiveRow(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColor.surfaceNavy,
                        borderRadius: R.controlR,
                      ),
                      child: const Icon(LucideIcons.car,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${vehicle.make} ${vehicle.model}',
                            style: AppType.cardTitle.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: S.xxs),
                          Text(
                            '${vehicle.regoPlate} • FY${rule.financialYear}',
                            style: AppType.secondary,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isCpk
                            ? AppColor.surfaceMuted
                            : AppColor.positiveTint,
                        borderRadius: R.chipR,
                        border: Border.all(
                          color: isCpk
                              ? AppColor.line
                              : AppColor.positive.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        isCpk ? 'Cents per kilometre' : 'Logbook',
                        style: AppType.navLabel.copyWith(
                          fontWeight: FontWeight.w700,
                          color: isCpk
                              ? AppColor.surfaceNavy
                              : AppColor.positive,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: sectionGap),

              if (_package != null) ...[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceNavy,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AdaptiveRow(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'Estimated deduction · Box D1',
                              style: AppType.eyebrow.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                          if (_package!.reviewIssues.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: S.sm, vertical: 3),
                              decoration: BoxDecoration(
                                color:
                                    AppColor.positive.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: AppColor.positive
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                              child: AdaptiveRow(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.shieldCheck,
                                    size: 13,
                                    color: AppColor.positive,
                                  ),
                                  const SizedBox(width: S.xs),
                                  Text(
                                    'Accountant-Ready',
                                    style: AppType.navLabel.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColor.positive,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      DisplayTextClamp(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '\$${_package!.claimAmount.toStringAsFixed(2)}',
                            style: AppType.metric.copyWith(
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: S.sm),
                      Text(
                        isCpk
                            ? 'Calculated at ${(rule.centsPerKmRate * 100).toInt()}c/km for ${Formatters.distance(_package!.claimAmount / rule.centsPerKmRate)} (capped at 5,000 km)'
                            : 'Calculated at ${_package!.businessPercentage.toStringAsFixed(1)}% logbook business use across ${_package!.totalExpenses} expense items',
                        style: AppType.secondary.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
              ],

              if (_validationResult.errors.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(S.lg),
                  decoration: BoxDecoration(
                    color: AppColor.critical.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColor.critical.withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(LucideIcons.alertOctagon,
                              color: AppColor.critical, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Fix these items before sharing',
                              style: AppType.bodyStrong.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColor.critical,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ..._validationResult.errors.map(
                        (err) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                '• ',
                                style: AppType.bodyStrong.copyWith(
                                  color: AppColor.critical,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  err.message,
                                  style: AppType.secondary.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: AppColor.ink,
                                  ),
                                ),
                              ),
                              if (err.code == 'NO_CLOSING_ODOMETER' ||
                                  err.code == 'NO_TRIPS')
                                TextButton(
                                  key: Key('fix_error_${err.code}'),
                                  onPressed: () =>
                                      _fixValidationError(err.code),
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColor.critical,
                                    minimumSize: const Size(48, 48),
                                  ),
                                  child: Text(
                                    'Fix Now',
                                    style: AppType.secondary.copyWith(
                                      color: AppColor.critical,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sectionGap),
              ],

              if (_validationResult.warnings.isNotEmpty) ...[
                ..._validationResult.warnings.map(
                  (warn) => Container(
                    margin: EdgeInsets.only(bottom: sectionGap),
                    padding: const EdgeInsets.all(S.lg),
                    decoration: BoxDecoration(
                      color: AppColor.attentionStrong.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColor.attentionStrong),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(LucideIcons.triangleAlert,
                                color: AppColor.attentionStrong, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Check before sharing',
                                    style: AppType.secondary.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColor.ink,
                                    ),
                                  ),
                                  const SizedBox(height: S.xs),
                                  Text(
                                    warn.message,
                                    style: AppType.secondary.copyWith(
                                      color: AppColor.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(
                            height: 20, color: AppColor.attentionStrong),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: S.sm,
                          runSpacing: S.xs,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Checkbox(
                                  key: Key('warning_ack_${warn.code}'),
                                  value: _acknowledgedWarningCodes
                                      .contains(warn.code),
                                  activeColor: AppColor.surfaceNavy,
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == true) {
                                        _acknowledgedWarningCodes
                                            .add(warn.code);
                                      } else {
                                        _acknowledgedWarningCodes
                                            .remove(warn.code);
                                      }
                                    });
                                  },
                                ),
                                Flexible(
                                  child: Text(
                                    'I understand',
                                    style: AppType.secondary.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: AppColor.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (warn.code == 'SHORT_LOGBOOK')
                              TextButton(
                                key: Key('fix_warning_${warn.code}'),
                                onPressed: () => _fixWarning(warn.code),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColor.attentionStrong,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: Text(
                                  'View logbook progress',
                                  style: AppType.secondary.copyWith(
                                    color: AppColor.attentionStrong,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              Text(
                'Records to check',
                style: AppType.bodyStrong.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: S.sm),
              Container(
                decoration: BoxDecoration(
                  color: AppColor.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColor.line),
                ),
                child: Column(
                  children: [
                    _buildChecklistTile(
                      icon: _package?.unspecifiedTripsCount == 0
                          ? LucideIcons.circleCheck
                          : LucideIcons.circleAlert,
                      iconColor: _package?.unspecifiedTripsCount == 0
                          ? AppColor.positive
                          : AppColor.attentionStrong,
                      title: 'Work purposes',
                      subtitle: _package?.unspecifiedTripsCount == 0
                          ? 'All business trips have a work purpose.'
                          : '${_package?.unspecifiedTripsCount} trips have unstated purpose (will be exported as [Unspecified])',
                    ),
                    const Divider(height: 1, indent: 48),
                    if (!isCpk) ...[
                      _buildChecklistTile(
                        icon: _package?.unverifiedReceiptsCount == 0
                            ? LucideIcons.circleCheck
                            : LucideIcons.circleAlert,
                        iconColor: _package?.unverifiedReceiptsCount == 0
                            ? AppColor.positive
                            : AppColor.brand,
                        title: 'Verified receipts',
                        subtitle:
                            '${_package?.verifiedReceiptsCount} of ${_package?.totalExpenses} expenses backed by verified receipts',
                      ),
                      const Divider(height: 1, indent: 48),
                    ],
                    _buildChecklistTile(
                      icon: widget.appState.pendingOdometerGaps.isEmpty
                          ? LucideIcons.circleCheck
                          : LucideIcons.circleAlert,
                      iconColor: widget.appState.pendingOdometerGaps.isEmpty
                          ? AppColor.positive
                          : AppColor.attentionStrong,
                      title: 'Odometer gaps',
                      subtitle: widget.appState.pendingOdometerGaps.isEmpty
                          ? 'No unexplained odometer gaps detected'
                          : '${widget.appState.pendingOdometerGaps.length} odometer gaps pending review',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: S.lg),

              Text(
                'Files for your accountant',
                style: AppType.bodyStrong.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: S.sm),
              if (_package != null) ...[
                Container(
                  padding: const EdgeInsets.all(S.md),
                  decoration: BoxDecoration(
                    color: AppColor.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColor.line),
                  ),
                  child: Column(
                    children: [
                      _buildFileDeliverableRow(
                        icon: LucideIcons.fileText,
                        iconBg: const Color(0xFFEFF6FF),
                        iconColor: const Color(0xFF2563EB),
                        fileName: _package!.pdfFile.uri.pathSegments.last,
                        fileDescription: isCpk
                            ? 'PDF · Box D1 summary and declaration'
                            : 'Master Tax Report: 12-Wk Period & D1 401-406 (PDF)',
                        fileSize: _pdfBytes != null
                            ? '${(_pdfBytes! / 1024).toStringAsFixed(0)} KB'
                            : 'PDF',
                      ),
                      const Divider(height: 16),
                      _buildFileDeliverableRow(
                        icon: isCpk
                            ? LucideIcons.fileSpreadsheet
                            : LucideIcons.sheet,
                        iconBg: isCpk
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFF0FDF4),
                        iconColor: isCpk
                            ? AppColor.positive
                            : const Color(0xFF16A34A),
                        fileName: _package!.dataFile.uri.pathSegments.last,
                        fileDescription: isCpk
                            ? 'Excel · summary and trip history'
                            : '3-Tab Workbook: Summary, Trips, Expenses (XLSX)',
                        fileSize: _dataBytes != null
                            ? '${(_dataBytes! / 1024).toStringAsFixed(0)} KB'
                            : 'XLSX',
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildChecklistTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: S.md),
      child: AdaptiveRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: S.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.bodyStrong),
                const SizedBox(height: S.xxs),
                Text(subtitle, style: AppType.secondary),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileDeliverableRow({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String fileName,
    required String fileDescription,
    required String fileSize,
  }) {
    return AdaptiveRow(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: R.chipR,
          ),
          child: Icon(icon, color: iconColor, size: 18),
        ),
        const SizedBox(width: S.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fileName,
                style: AppType.secondary.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColor.ink,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 1),
              Text(
                fileDescription,
                style: AppType.navLabel.copyWith(fontWeight: FontWeight.w400),
              ),
            ],
          ),
        ),
        const SizedBox(width: S.sm),
        Text(
          fileSize,
          style: AppType.navLabel.copyWith(fontFeatures: AppType.tabular),
        ),
      ],
    );
  }
}

class _ClosingOdometerDialog extends StatefulWidget {
  final double initialValue;

  const _ClosingOdometerDialog({required this.initialValue});

  @override
  State<_ClosingOdometerDialog> createState() => _ClosingOdometerDialogState();
}

class _ClosingOdometerDialogState extends State<_ClosingOdometerDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialValue > 0 ? widget.initialValue.toStringAsFixed(0) : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Closing odometer reading'),
      content: TextField(
        key: const Key('closing_odometer_input'),
        controller: _controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: AppType.cardNumeric,
        decoration: InputDecoration(
          labelText: 'Odometer (km)',
          hintText: '0',
          hintStyle: AppType.numericHint(AppType.cardNumeric),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('closing_odometer_save'),
          onPressed: () {
            final parsed = double.tryParse(_controller.text.trim());
            if (parsed != null && parsed > 0) {
              Navigator.of(context).pop(parsed);
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
