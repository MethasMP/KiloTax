import '../evidence/scoped_odometer_review_screen.dart';
import '../expenses/expense_detail_screen.dart';
import '../workflow/workflow_trip_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../services/audit/forensic_audit_analyzer.dart';
import '../../../services/engine/evidence_review_service.dart';
import '../../../services/engine/tax_calculator_service.dart';
import '../../../services/evidence/ghost_trip_detector.dart';
import '../../../services/evidence/missed_receipt_detector.dart';
import '../../../services/evidence/passive_trip_ingestion_service.dart';
import '../../../services/notifications/notification_service.dart';
import '../../../services/tax/trip_tax_back_service.dart';
import '../../../state/app_state.dart';
import '../../widgets/account_avatar.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/kiloclaim_brand_lockup.dart';
import '../audit/ato_audit_shield_sheet.dart';
import '../auth/sign_in_screen.dart';
import '../evidence/evidence_review_screen.dart';
import '../expenses/scan_receipt_screen.dart';
import '../home/widgets/quick_capture_bottom_sheet.dart';
import '../home/widgets/scaffold_bottom_nav_bar.dart';
import '../logbook/logbook_setup_screen.dart';
import '../logbook/logbook_home_overview.dart';
import '../logbook/widgets/odometer_gap_review_card.dart';
import '../notifications/notifications_dropdown.dart';
import '../tax/tax_summary_screen.dart';
import '../trips/back_capture_trip_sheet.dart';
import '../trips/weekly_swipe_review_screen.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'models/home_record_summary.dart';
import 'widgets/account_settings_sheet.dart';
import 'widgets/home_recent_activity.dart';
import 'widgets/home_record_hero.dart';
import 'widgets/home_telemetry_capsule.dart';
import 'widgets/method_arbitrage_card.dart';

class TaskHomeBody extends StatefulWidget {
  final AppState appState;
  final EvidenceReviewService evidenceService;
  final VoidCallback? onViewAll;
  final VoidCallback? onReviewTrips;
  final VoidCallback? onViewTax;
  final List<PassiveTripCandidate> passiveCandidates;
  final void Function(PassiveTripCandidate, TripClassification)?
      onApprovePassiveCandidate;
  final void Function(PassiveTripCandidate)? onDismissPassiveCandidate;
  final double marginalTaxRate;

  const TaskHomeBody({
    super.key,
    required this.appState,
    this.evidenceService = const EvidenceReviewService(),
    this.onViewAll,
    this.onReviewTrips,
    this.onViewTax,
    this.passiveCandidates = const [],
    this.onApprovePassiveCandidate,
    this.onDismissPassiveCandidate,
    this.marginalTaxRate = 0.325,
  });

  @override
  State<TaskHomeBody> createState() => _TaskHomeBodyState();
}

class _TaskHomeBodyState extends State<TaskHomeBody> {
  AppState get appState => widget.appState;
  VoidCallback? get onViewAll => widget.onViewAll;
  VoidCallback? get onReviewTrips => widget.onReviewTrips;
  VoidCallback? get onViewTax => widget.onViewTax;

  Map<String, ReceiptFileInspection> _files = const {};
  bool _checking = true;
  bool _failed = false;
  int _generation = 0;
  List<VehicleExpense> _inspectedExpenses = const [];
  String? _inspectedVehicleId;
  String? _inspectedYear;

  EvidenceReviewReport get _report => widget.evidenceService.evaluate(
        vehicle: appState.primaryVehicle,
        financialYear: appState.activeTaxRule.financialYear,
        trips: appState.trips,
        expenses: appState.expenses,
        receiptFiles: _files,
        hasOdometerGaps: appState.pendingOdometerGaps.isNotEmpty,
      );

  @override
  void initState() {
    super.initState();
    appState.addListener(_refresh);
    _inspect();
  }

  @override
  void didUpdateWidget(covariant TaskHomeBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appState != appState) {
      oldWidget.appState.removeListener(_refresh);
      appState.addListener(_refresh);
      _inspect();
    } else if (oldWidget.evidenceService != widget.evidenceService) {
      _inspect();
    }
  }

  @override
  void dispose() {
    _generation++;
    appState.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final report = _report;
    if (_inspectedVehicleId != report.vehicle?.id ||
        _inspectedYear != report.financialYear ||
        !listEquals(_inspectedExpenses, report.expenses)) {
      _inspect();
    } else {
      setState(() {});
    }
  }

  Future<void> _inspect() async {
    final report = _report;
    _inspectedExpenses = List.of(report.expenses);
    _inspectedVehicleId = report.vehicle?.id;
    _inspectedYear = report.financialYear;
    final generation = ++_generation;
    setState(() {
      _files = const {};
      _checking = true;
      _failed = false;
    });
    try {
      final files =
          await widget.evidenceService.inspectReceipts(report.expenses);
      if (!mounted || generation != _generation) return;
      setState(() {
        _files = files;
        _checking = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failed = true;
        _checking = false;
      });
    }
  }

  Future<void> _openVehicleSetup(BuildContext context) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (routeContext) => VehicleSetupFlow(
            onVehicleCreated: (created) async {
              await appState.addVehicle(created);
              if (routeContext.mounted) {
                Navigator.of(routeContext).pop();
              }
            },
            onCancel: () => Navigator.of(routeContext).pop(),
          ),
        ),
      );

  Widget _buildHeaderTitle(BuildContext context, Vehicle? vehicle) {
    return Row(
      children: [
        const KiloClaimBrandMark(size: 36, tile: true),
        const SizedBox(width: S.md),
        Expanded(
          child: vehicle == null
              ? Semantics(
                  button: true,
                  header: true,
                  label: 'Set up vehicle',
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: const ValueKey('home-vehicle-setup-trigger'),
                      borderRadius: R.chipR,
                      onTap: () {
                        AppHaptic.light();
                        _openVehicleSetup(context);
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: S.huge),
                        child: const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Set up vehicle',
                            style: AppType.section,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : Semantics(
                  header: true,
                  child: Text(
                    vehicle.displayName,
                    style: AppType.section,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final report = _report;
    final vehicle = appState.primaryVehicle;
    final hasTrips = report.trips.isNotEmpty;
    final isLogbook = vehicle?.taxMethod == TaxMethod.logbook;

    final forensicReport = vehicle != null
        ? ForensicAuditAnalyzer().analyze(
            trips: report.trips,
            expenses: report.expenses,
          )
        : null;
    final homeSummary = HomeRecordSummary.fromReport(
      report,
      taxRule: appState.activeTaxRule,
      now: now,
    );
    final taxSummary = TaxCalculatorService.evaluateSummary(
      trips: report.trips,
      expenses: report.expenses,
      taxRule: appState.activeTaxRule,
    );
    final activeClaimAmount =
        isLogbook ? taxSummary.logbookClaim : taxSummary.centsPerKmClaim;

    final weekCutoff = now.subtract(const Duration(days: 7));
    double weeklyTaxBackDeltaAud = 0.0;
    for (final trip in report.trips) {
      if (trip.isDeleted || !trip.isBusiness) continue;
      if (trip.date.isBefore(weekCutoff)) continue;
      final estimate = TripTaxBackService.estimateTrip(
        trip: trip,
        useLogbookMethod: isLogbook,
        logbookBusinessPct: taxSummary.businessPercentage,
        annualRunningCostsAud: taxSummary.totalRunningExpenses,
        annualTotalKm: taxSummary.totalKm,
        marginalTaxRate: widget.marginalTaxRate,
      );
      weeklyTaxBackDeltaAud += estimate.estimatedTaxRefundAud;
    }

    final pendingPassive = widget.passiveCandidates
        .where((c) => c.status == PassiveCandidateStatus.pendingReview)
        .toList();

    final ghostTrips =
        (!appState.isDriving && report.hasRecords && vehicle != null)
            ? GhostTripDetector.detectGhostTrips(
                expenses: report.expenses,
                trips: report.trips,
                persona: appState.userProfile.tradePersona,
              )
            : const <GhostTripCandidate>[];
    final missedReceipts =
        (!appState.isDriving && report.hasRecords && vehicle != null)
            ? MissedReceiptDetector.detectMissedReceipts(
                trips: report.trips,
                expenses: report.expenses,
                persona: appState.userProfile.tradePersona,
              )
            : const <MissedReceiptCandidate>[];

    final actionStrip = _buildActionStrip(
      context: context,
      report: report,
      vehicle: vehicle,
      pendingPassive: pendingPassive,
      ghostTrips: ghostTrips,
      missedReceipts: missedReceipts,
    );

    return Material(
      type: MaterialType.transparency,
      child: RefreshIndicator(
        color: AppColor.brand,
        onRefresh: () async {
          await appState.restoreFromCloud();
          await appState.refreshLocationPermission();
          await appState.checkRealBluetoothConnection();
        },
        child: ListView(
          key: const PageStorageKey('task-home'),
          padding: EdgeInsets.fromLTRB(
            S.xl,
            S.lg,
            S.xl,
            ScaffoldBottomNavBar.clearanceFor(
              context,
              taxMethod: vehicle?.taxMethod,
            ),
          ),
          children: [
            Row(
              children: [
                Expanded(child: _buildHeaderTitle(context, vehicle)),
                IconButton(
                  tooltip: 'Notifications',
                  onPressed: () async {
                    final service = await NotificationService.getInstance();
                    if (context.mounted) {
                      await NotificationsDropdown.show(
                        context,
                        notificationService: service,
                      );
                    }
                  },
                  icon: const Icon(
                    AppIcons.notifications,
                    size: AppIconSize.control,
                  ),
                ),
                Builder(
                  builder: (context) {
                    final currentUser = appState.currentUser;
                    final isSignedIn =
                        appState.isAuthenticated && currentUser != null;
                    final accountLabel = isSignedIn
                        ? (currentUser.displayName?.trim().isNotEmpty == true
                            ? currentUser.displayName!.trim()
                            : currentUser.email)
                        : '';
                    return IconButton(
                      tooltip: isSignedIn
                          ? 'Account · $accountLabel'
                          : 'Account and settings',
                      onPressed: () =>
                          AccountSettingsSheet.show(context, appState),
                      icon: isSignedIn
                          ? AccountAvatar(user: currentUser, size: 28)
                          : const Icon(
                              AppIcons.account,
                              size: AppIconSize.control,
                            ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: S.lg),
            if (appState.isDriving)
              HomeTelemetryCapsule(appState: appState, compact: isLogbook),
            if (appState.syncStatus == SyncStatus.error)
              Padding(
                padding: const EdgeInsets.only(bottom: S.lg),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    LucideIcons.cloudOff,
                    size: AppIconSize.control,
                    color: AppColor.inkMuted,
                  ),
                  title: const Text(
                    'Couldn’t sync your records',
                    style: AppType.bodyStrong,
                  ),
                  subtitle: const Text(
                    'Your records on this device are still available.',
                    style: AppType.secondary,
                  ),
                  trailing: TextButton(
                    onPressed: () => appState.triggerSyncToCloud(),
                    child: const Text('Retry'),
                  ),
                ),
              ),
            if (!appState.isDriving) ...[
              if (isLogbook)
                LogbookHomeOverview(
                    state: appState,
                    summary: taxSummary,
                    findings: report.items
                        .where((i) => i is! SetupReviewItem)
                        .map((i) => (
                              label: i.description,
                              open: () {
                                if (i is TripReviewItem) {
                                  WorkflowTripEditor.show(context,
                                      trip: report.trips
                                          .firstWhere((t) => t.id == i.tripId),
                                      appState: appState);
                                } else if (i is ExpenseReviewItem) {
                                  ExpenseDetailScreen.show(context,
                                      appState: appState,
                                      expense: report.expenses.firstWhere(
                                          (e) => e.id == i.expenseId));
                                } else if (i is OdometerReviewItem) {
                                  Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                          builder: (_) =>
                                              ScopedOdometerReviewScreen(
                                                  appState: appState,
                                                  vehicleId: vehicle!.id,
                                                  financialYear:
                                                      report.financialYear)));
                                }
                              }
                            ))
                        .toList(),
                    reviewEvidence: () =>
                        EvidenceReviewScreen.show(context, appState: appState),
                    reviewStatus: !report.hasRecords
                        ? null
                        : _failed
                            ? 'Receipt check unavailable'
                            : _checking
                                ? 'Checking receipts…'
                                : null,
                    logTrip: () =>
                        QuickCaptureBottomSheet.showTripCaptureModeSheet(
                            context, appState),
                    addReceipt: () => ScanReceiptScreen.show(context, appState,
                        stayOnCancel: true))
              else
                HomeRecordHero(
                  summary: homeSummary,
                  totalClaimOverride:
                      activeClaimAmount > 0 ? activeClaimAmount : null,
                  weeklyTaxBackDeltaAud: weeklyTaxBackDeltaAud,
                  forensicReport: forensicReport,
                  onAuditShieldTap: forensicReport == null
                      ? null
                      : () => _openAuditShield(context, forensicReport),
                  onViewBasis: () => _openTax(context),
                  onViewSummary: () => _openTax(context),
                  onLogbook: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LogbookSetupScreen(appState: appState),
                    ),
                  ),
                  isCheckingReceipts: report.hasRecords && _checking,
                  receiptCheckFailed: report.hasRecords && _failed,
                  onRetryReceiptCheck: _inspect,
                  currentLogbookWeek: appState.currentLogbookWeek,
                  emptyAction: !report.hasRecords && vehicle == null
                      ? FilledButton.icon(
                          onPressed: () => _openVehicleSetup(context),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColor.brand,
                            foregroundColor: AppColor.onNavy,
                            minimumSize: const Size(S.huge, 52),
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.lg,
                              vertical: S.lg,
                            ),
                          ),
                          icon: const Icon(AppIcons.add,
                              size: AppIconSize.control),
                          label: const Text('Add your vehicle'),
                        )
                      : null,
                ),
              if (!report.hasRecords) ...[
                const SizedBox(height: S.lg),
                HomeTelemetryCapsule(appState: appState, compact: isLogbook),
                if (vehicle != null && !isLogbook)
                  Center(
                    child: TextButton(
                      key: const ValueKey('home-manual-trip-fallback'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(S.huge, S.huge),
                      ),
                      onPressed: () =>
                          QuickCaptureBottomSheet.showTripCaptureModeSheet(
                        context,
                        appState,
                      ),
                      child: const Text('Or log a past trip manually'),
                    ),
                  ),
              ] else ...[
                if (actionStrip != null) ...[
                  const SizedBox(height: S.lg),
                  actionStrip,
                ],
                const SizedBox(height: S.xxl),
                HomeRecentActivity(
                  appState: appState,
                  forensicReport: forensicReport,
                  marginalTaxRate: widget.marginalTaxRate,
                  onViewAll: onViewAll,
                ),
                _buildArbitrageCard(context, report),
                const SizedBox(height: S.lg),
                HomeTelemetryCapsule(appState: appState, compact: isLogbook),
                const SizedBox(height: S.sm),
                if (appState.pendingOdometerGaps.isNotEmpty) ...[
                  OdometerGapReviewCard(appState: appState),
                  const SizedBox(height: S.lg),
                ],
                if (hasTrips && !appState.isAuthenticated) ...[
                  const SizedBox(height: S.md),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Records on this device',
                      style: AppType.bodyStrong,
                    ),
                    subtitle: const Text(
                      'Account and backup options',
                      style: AppType.secondary,
                    ),
                    trailing: const Icon(
                      AppIcons.next,
                      size: AppIconSize.control,
                      color: AppColor.inkMuted,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (routeContext) => SignInScreen(
                          onAuthSuccess: () => Navigator.of(routeContext).pop(),
                          onContinueAsGuest: () =>
                              Navigator.of(routeContext).pop(),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget? _buildActionStrip({
    required BuildContext context,
    required EvidenceReviewReport report,
    required Vehicle? vehicle,
    required List<PassiveTripCandidate> pendingPassive,
    required List<GhostTripCandidate> ghostTrips,
    required List<MissedReceiptCandidate> missedReceipts,
  }) {
    if (pendingPassive.isNotEmpty) {
      final totalTaxBack = pendingPassive.fold<double>(
        0.0,
        (sum, c) => sum + c.estimatedTaxBackAud,
      );
      return _ActionStripCard(
        cardKey: const ValueKey('home-action-strip'),
        icon: LucideIcons.layers,
        iconColor: AppColor.brand,
        eyebrow: 'PASSIVE CAPTURE',
        title:
            '${pendingPassive.length} passive ${pendingPassive.length == 1 ? 'trip' : 'trips'} to swipe',
        subtitle:
            'Linkt & job invoices · +${Formatters.currency(totalTaxBack)} est. tax back',
        actionLabel: 'Swipe now',
        onAction: () => _openPassiveSwipeReview(context, pendingPassive),
      );
    }

    if (ghostTrips.isNotEmpty && vehicle != null) {
      final candidate = ghostTrips.first;
      return _ActionStripCard(
        cardKey: const ValueKey('home-ghost-trip-card'),
        icon: LucideIcons.route,
        iconColor: AppColor.attentionStrong,
        eyebrow: 'UNLOGGED DRIVE',
        title:
            '${candidate.merchantName} · ${Formatters.currency(candidate.amount)}',
        subtitle: candidate.promptText,
        actionLabel: 'Add trip',
        onAction: () {
          AppBottomSheet.show<void>(
            context,
            builder: (sheetContext) => BackCaptureTripSheet(
              vehicleId: vehicle.id,
              taxMethod: vehicle.taxMethod,
              userProfile: appState.userProfile,
              jobSites: appState.jobSites,
              initialStartOdometer:
                  appState.getVehicleCurrentOdometer(vehicle.id),
              initialPurpose: candidate.suggestedPurpose,
              initialDepartureTime: candidate.receiptTimestamp,
              onSave: (trip) {
                appState.recordTrip(trip);
                Navigator.of(sheetContext).pop();
              },
            ),
          );
        },
      );
    }

    if (vehicle?.taxMethod != TaxMethod.logbook && report.items.isNotEmpty) {
      final count = report.items.length;
      return _ActionStripCard(
        cardKey: const ValueKey('home-next-task'),
        icon: LucideIcons.clipboardCheck,
        iconColor: AppColor.brand,
        eyebrow: 'REVIEW NEEDED',
        title: 'Review pending items',
        subtitle:
            '$count ${count == 1 ? 'record needs' : 'records need'} attention for FY ${report.financialYear}',
        actionLabel: 'Review records',
        onAction: () {
          if (onReviewTrips != null) {
            onReviewTrips!();
          } else {
            EvidenceReviewScreen.show(context, appState: appState);
          }
        },
      );
    }

    if (missedReceipts.isNotEmpty && vehicle != null) {
      final candidate = missedReceipts.first;
      return _ActionStripCard(
        cardKey: const ValueKey('home-missed-receipt-card'),
        icon: LucideIcons.receipt,
        iconColor: AppColor.attentionStrong,
        eyebrow: 'MISSED RECEIPT',
        title:
            '${candidate.merchantName} · ${Formatters.date(candidate.tripTimestamp)}',
        subtitle: candidate.promptText,
        actionLabel: 'Scan receipt',
        onAction: () =>
            ScanReceiptScreen.show(context, appState, stayOnCancel: true),
      );
    }

    return null;
  }

  void _openAuditShield(
    BuildContext context,
    ForensicAuditReport forensicReport,
  ) {
    final snapshot = appState.buildAuditShieldSnapshot();
    AppBottomSheet.show<void>(
      context,
      builder: (_) => AtoAuditShieldSheet(
        slaReport: snapshot.slaReport,
        windowReport: snapshot.windowReport,
        calibrationResult: snapshot.calibrationResult,
        fuelPlausibility: snapshot.fuelPlausibility,
        ghostTrips: snapshot.ghostTrips,
        watchdogReport: snapshot.watchdogReport,
        forensicReport: forensicReport,
      ),
    );
  }

  void _openPassiveSwipeReview(
    BuildContext context,
    List<PassiveTripCandidate> pendingPassive,
  ) {
    final vehicleId = appState.primaryVehicle?.id ?? 'default_vehicle';
    const ingestionService = PassiveTripIngestionService();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WeeklySwipeReviewScreen(
          candidates: pendingPassive,
          onApprove: (candidate, classification) {
            if (widget.onApprovePassiveCandidate != null) {
              widget.onApprovePassiveCandidate!(candidate, classification);
            } else {
              final result = ingestionService.approveCandidate(
                candidate,
                classification: classification,
                vehicleId: vehicleId,
              );
              appState.recordTrip(result.trip);
            }
          },
          onDismiss: (candidate) {
            widget.onDismissPassiveCandidate?.call(candidate);
          },
        ),
      ),
    );
  }

  Widget _buildArbitrageCard(
    BuildContext context,
    EvidenceReviewReport report,
  ) {
    final vehicle = appState.primaryVehicle;
    if (vehicle == null ||
        vehicle.taxMethod != TaxMethod.centsPerKm ||
        report.trips.isEmpty) {
      return const SizedBox.shrink();
    }

    final rule = appState.activeTaxRule;
    final summary = TaxCalculatorService.evaluateSummary(
      trips: report.trips,
      expenses: report.expenses,
      taxRule: rule,
    );
    final earliestDate =
        report.trips.map((t) => t.date).reduce((a, b) => a.isBefore(b) ? a : b);
    final trackingDays =
        DateTime.now().difference(earliestDate).inDays.clamp(1, 365);
    final annualizedBusinessKm = (summary.businessKm / trackingDays) * 365.0;
    final annualizedTotalKm = (summary.totalKm / trackingDays) * 365.0;

    final useActual = summary.businessKm >= 4000.0;
    final projectedCpkClaim = useActual
        ? summary.centsPerKmClaim
        : (annualizedBusinessKm.clamp(0.0, rule.centsPerKmMaxKm)) *
            rule.centsPerKmRate;
    final isBenchmarkEstimate =
        summary.logbookClaim <= 0 && summary.businessPercentage > 0;
    final projectedLogbookClaim = isBenchmarkEstimate
        ? TaxCalculatorService.estimateAnnualUteRunningCost(annualizedTotalKm) *
            (summary.businessPercentage / 100.0)
        : (useActual
            ? summary.logbookClaim
            : (summary.logbookClaim / trackingDays) * 365.0);

    return Padding(
      padding: const EdgeInsets.only(top: S.lg),
      child: MethodArbitrageCard(
        businessKm: summary.businessKm,
        centsPerKmClaim: projectedCpkClaim,
        logbookClaim: projectedLogbookClaim,
        annualizedBusinessKm: annualizedBusinessKm,
        trackingDays: trackingDays,
        isBenchmarkEstimate: isBenchmarkEstimate,
        onExplore: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LogbookSetupScreen(appState: appState),
          ),
        ),
      ),
    );
  }

  void _openTax(BuildContext context) {
    if (onViewTax != null) {
      onViewTax!();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TaxSummaryScreen(
            initialVehicleId: appState.primaryVehicle?.id,
            initialFinancialYear: appState.activeTaxRule.financialYear,
          ),
        ),
      );
    }
  }
}

class _ActionStripCard extends StatelessWidget {
  final Key cardKey;
  final IconData icon;
  final Color iconColor;
  final String eyebrow;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  const _ActionStripCard({
    required this.cardKey,
    required this.icon,
    required this.iconColor,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      key: cardKey,
      color: AppColor.surface,
      shape: RoundedRectangleBorder(
        borderRadius: R.cardR,
        side: const BorderSide(color: AppColor.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: S.cardPad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: AppIconSize.inline, color: iconColor),
                const SizedBox(width: S.xs),
                Expanded(
                  child: Text(
                    eyebrow,
                    style: AppType.eyebrow.copyWith(color: iconColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.sm),
            Text(
              title,
              style: AppType.cardTitle.copyWith(fontFeatures: AppType.tabular),
            ),
            const SizedBox(height: S.xs),
            Text(
              subtitle,
              style: AppType.secondary.copyWith(fontFeatures: AppType.tabular),
            ),
            const SizedBox(height: S.lg),
            FilledButton(
              onPressed: () {
                AppHaptic.light();
                onAction();
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColor.brand,
                foregroundColor: AppColor.onNavy,
                minimumSize: const Size(S.huge, S.huge),
              ),
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
