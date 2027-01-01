import '../../../services/vehicle/vehicle_classification_engine.dart';
import '../trips/trip_save.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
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
import '../../../services/tracking/location_permission_service.dart';
import '../../../state/app_state.dart';
import '../../widgets/account_avatar.dart';
import '../../widgets/kiloclaim_brand_lockup.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../audit/ato_audit_shield_sheet.dart';
import '../auth/sign_in_screen.dart';
import '../evidence/evidence_review_screen.dart';
import '../expenses/receipt_capture_coordinator.dart';
import '../home/widgets/quick_capture_bottom_sheet.dart';
import '../home/widgets/scaffold_bottom_nav_bar.dart';
import '../logbook/logbook_progress_screen.dart';
import '../logbook/logbook_setup_screen.dart';
import '../logbook/widgets/odometer_gap_review_card.dart';
import '../notifications/notifications_dropdown.dart';
import '../tax/tax_summary_screen.dart';
import '../tracking/tracking_setup_screen.dart';
import '../trips/back_capture_trip_sheet.dart';
import '../trips/weekly_swipe_review_screen.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'models/home_record_summary.dart';
import 'models/logbook_habit_state.dart';
import 'widgets/account_settings_sheet.dart';
import 'widgets/auto_tracking_status_pill.dart';
import 'widgets/home_recent_activity.dart';
import 'widgets/home_record_hero.dart';
import 'widgets/home_telemetry_capsule.dart';
import 'widgets/logbook_habit_vault_card.dart';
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
  late final Future<NotificationService> _notificationServiceFuture =
      NotificationService.getInstance();

  EvidenceReviewReport? _cachedReport;
  String? _memoVehicleId;
  TaxMethod? _memoTaxMethod;
  String? _memoFy;
  bool? _memoHasGaps;
  List<Trip> _memoTrips = const [];
  List<VehicleExpense> _memoExpenses = const [];
  Map<String, ReceiptFileInspection> _memoFiles = const {};

  EvidenceReviewReport get _report {
    final vehicle = appState.primaryVehicle;
    final fy = appState.activeTaxRule.financialYear;
    final hasGaps = appState.pendingOdometerGaps.isNotEmpty;
    if (_cachedReport != null &&
        _memoVehicleId == vehicle?.id &&
        _memoTaxMethod == vehicle?.taxMethod &&
        _memoFy == fy &&
        _memoHasGaps == hasGaps &&
        identical(_memoFiles, _files) &&
        listEquals(_memoTrips, appState.trips) &&
        listEquals(_memoExpenses, appState.expenses)) {
      return _cachedReport!;
    }
    final evaluated = widget.evidenceService.evaluate(
      vehicle: vehicle,
      financialYear: fy,
      trips: appState.trips,
      expenses: appState.expenses,
      receiptFiles: _files,
      hasOdometerGaps: hasGaps,
    );
    _cachedReport = evaluated;
    _memoVehicleId = vehicle?.id;
    _memoTaxMethod = vehicle?.taxMethod;
    _memoFy = fy;
    _memoHasGaps = hasGaps;
    _memoFiles = _files;
    _memoTrips = List.of(appState.trips);
    _memoExpenses = List.of(appState.expenses);
    return evaluated;
  }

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
            allowDeferredTaxMethod: true,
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

  bool get _isAutoTrackingHealthy =>
      appState.locationPermissionStatus ==
          AppLocationPermissionStatus.grantedBackground &&
      appState.isPreciseLocationEnabled &&
      !appState.isLowPowerModeActive;

  Widget _buildHeaderTitle(BuildContext context, Vehicle? vehicle) {
    if (vehicle == null) {
      return Semantics(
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
              child: const Center(
                widthFactor: 1,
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
      );
    }

    return Semantics(
      header: true,
      child: Text.rich(
        TextSpan(text: '${vehicle.make} ${vehicle.model}', children: [
          if (vehicle.hasRegoPlate)
            TextSpan(
                text: ' (${vehicle.regoPlate})',
                style: AppType.secondary.copyWith(color: AppColor.inkSubtle)),
        ]),
        style: AppType.cardTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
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
      vehicle: vehicle,
    );
    final canIllustrate = appState.activeTaxRule.isVerified &&
        VehicleClassificationEngine.canIllustrateCarMethods(vehicle);
    final activeClaimAmount =
        isLogbook ? taxSummary.logbookClaim : taxSummary.centsPerKmClaim;

    final weekCutoff = now.subtract(const Duration(days: 7));
    double weeklyTaxBackDeltaAud = 0.0;
    for (final trip in report.trips) {
      if (!canIllustrate) break;
      if (trip.isDeleted || !trip.isBusiness) continue;
      if (trip.date.isBefore(weekCutoff) || trip.date.isAfter(now)) continue;
      final estimate = TripTaxBackService.estimateTrip(
        trip: trip,
        centsPerKmRate: appState.taxRuleService.getRateForDate(trip.date),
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

    final habitState = LogbookHabitState.compute(
      vehicle: vehicle,
      trips: report.trips,
      now: now,
      isAutoTrackingHealthy: _isAutoTrackingHealthy,
      pendingPassiveCount: pendingPassive.length,
      reviewItemsCount: homeSummary.pendingItems.length,
      ghostTripsCount: ghostTrips.length,
      missedReceiptsCount: missedReceipts.length,
    );

    return Scaffold(
      backgroundColor: AppColor.canvas,
      body: SafeArea(
        bottom: false,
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
              S.sm,
              S.xl,
              ScaffoldBottomNavBar.clearanceFor(
                context,
                taxMethod: vehicle?.taxMethod,
              ),
            ),
            children: [
              Row(
                children: [
                  const KiloClaimBrandMark(size: 36, tile: true),
                  const SizedBox(width: S.md),
                  Expanded(child: _buildHeaderTitle(context, vehicle)),
                  FutureBuilder<NotificationService>(
                    future: _notificationServiceFuture,
                    builder: (context, snapshot) {
                      final unread = snapshot.data?.unreadCount ?? 0;
                      return IconButton(
                        tooltip: 'Notifications',
                        onPressed: () async {
                          final service =
                              await NotificationService.getInstance();
                          if (context.mounted) {
                            await NotificationsDropdown.show(
                              context,
                              notificationService: service,
                            );
                            if (mounted) setState(() {});
                          }
                        },
                        icon: Badge.count(
                          count: unread,
                          isLabelVisible: unread > 0,
                          backgroundColor: AppColor.attention,
                          textColor: AppColor.onNavy,
                          child: const Icon(
                            AppIcons.notifications,
                            size: AppIconSize.control,
                          ),
                        ),
                      );
                    },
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
              if (appState.isDriving) HomeTelemetryCapsule(appState: appState),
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
                      'You can still view your records on this device.',
                      style: AppType.secondary,
                    ),
                    trailing: TextButton(
                      onPressed: () => appState.triggerSyncToCloud(),
                      child: const Text('Retry'),
                    ),
                  ),
                ),
              if (!appState.isDriving) ...[
                HomeRecordHero(
                  trackingStatus: vehicle == null
                      ? null
                      : AutoTrackingStatusPill(
                          appState: appState, dashboard: true),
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
                  onLogbook: () => _openLogbookScreen(context, habitState),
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
                if (vehicle != null &&
                    (pendingPassive.isNotEmpty ||
                        appState
                                .buildAuditShieldSnapshot()
                                .slaReport
                                .pendingWithin7DaysCount >
                            0 ||
                        appState
                                .buildAuditShieldSnapshot()
                                .slaReport
                                .breachedCount >
                            0)) ...[
                  const SizedBox(height: S.lg),
                  _buildSlaAndPassiveActionCard(
                    context: context,
                    pendingPassive: pendingPassive,
                    slaPending: appState
                        .buildAuditShieldSnapshot()
                        .slaReport
                        .pendingWithin7DaysCount,
                    breachedCount: appState
                        .buildAuditShieldSnapshot()
                        .slaReport
                        .breachedCount,
                    forensicReport: forensicReport,
                  ),
                ],
                if (vehicle != null &&
                    (isLogbook ||
                        (report.hasRecords &&
                            habitState.nextStep.kind !=
                                HabitActionKind.fixTracking &&
                            habitState.nextStep.kind !=
                                HabitActionKind.allClear))) ...[
                  const SizedBox(height: S.lg),
                  LogbookHabitVaultCard(
                    habitState: habitState,
                    onOpenProgress: () =>
                        _openLogbookScreen(context, habitState),
                    onActionTap: () => _handleHabitAction(
                      context: context,
                      habitState: habitState,
                      vehicle: vehicle,
                      pendingPassive: pendingPassive,
                      ghostTrips: ghostTrips,
                    ),
                  ),
                ],
                if (!report.hasRecords) ...[
                  const SizedBox(height: S.lg),
                  if (vehicle != null)
                    Center(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.route, size: 18),
                        key: const ValueKey('home-manual-trip-fallback'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, S.huge),
                        ),
                        onPressed: () =>
                            QuickCaptureBottomSheet.showTripCaptureModeSheet(
                          context,
                          appState,
                        ),
                        label: const Text('Add a past trip'),
                      ),
                    ),
                ] else ...[
                  const SizedBox(height: S.md),
                  HomeRecentActivity(
                    appState: appState,
                    forensicReport: forensicReport,
                    marginalTaxRate: widget.marginalTaxRate,
                    onViewAll: onViewAll,
                  ),
                  _buildArbitrageCard(context, report),
                  if (appState.orphanedInFlightTrip != null) ...[
                    const SizedBox(height: S.lg),
                    HomeTelemetryCapsule(appState: appState),
                  ],
                  if (appState.pendingOdometerGaps.isNotEmpty) ...[
                    const SizedBox(height: S.lg),
                    OdometerGapReviewCard(appState: appState),
                  ],
                  if (hasTrips && !appState.isAuthenticated) ...[
                    const SizedBox(height: S.lg),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Records on this device',
                        style: AppType.bodyStrong,
                      ),
                      subtitle: const Text(
                        'Back up or restore your records',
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
                            onAuthSuccess: () =>
                                Navigator.of(routeContext).pop(),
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
      ),
    );
  }

  void _openLogbookScreen(BuildContext context, LogbookHabitState habitState) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => habitState.hasStarted
            ? const LogbookProgressScreen()
            : LogbookSetupScreen(appState: appState),
      ),
    );
  }

  void _handleHabitAction({
    required BuildContext context,
    required LogbookHabitState habitState,
    required Vehicle vehicle,
    required List<PassiveTripCandidate> pendingPassive,
    required List<GhostTripCandidate> ghostTrips,
  }) {
    switch (habitState.nextStep.kind) {
      case HabitActionKind.fixTracking:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const TrackingSetupScreen(),
          ),
        );
      case HabitActionKind.startLogbook:
      case HabitActionKind.closeLogbook:
        _openLogbookScreen(context, habitState);
      case HabitActionKind.reviewPassive:
        if (pendingPassive.isNotEmpty) {
          _openPassiveSwipeReview(context, pendingPassive);
        }
      case HabitActionKind.recoverMissed:
      case HabitActionKind.reviewRecords:
        if (onReviewTrips != null) {
          onReviewTrips!();
        } else {
          EvidenceReviewScreen.show(context, appState: appState);
        }
      case HabitActionKind.ghostTrip:
        if (ghostTrips.isNotEmpty) {
          final candidate = ghostTrips.first;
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
              onSave: (trip) async {
                if (!await saveTripFromUi(sheetContext, appState, trip) ||
                    !sheetContext.mounted) {
                  return;
                }
                Navigator.of(sheetContext).pop();
              },
            ),
          );
        }
      case HabitActionKind.missedReceipt:
        ReceiptCaptureCoordinator.openCamera(context, appState);
      case HabitActionKind.allClear:
        break;
    }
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

  Widget _buildSlaAndPassiveActionCard({
    required BuildContext context,
    required List<PassiveTripCandidate> pendingPassive,
    required int slaPending,
    required int breachedCount,
    required ForensicAuditReport? forensicReport,
  }) {
    final hasPassive = pendingPassive.isNotEmpty;
    final hasBreached = breachedCount > 0;

    final String title;
    final String subtitle;
    if (hasPassive) {
      title =
          '${pendingPassive.length} trip${pendingPassive.length == 1 ? '' : 's'} ready to confirm';
      subtitle = slaPending > 0 || hasBreached
          ? 'Confirm before the 7-day ATO contemporaneous window closes.'
          : '1-tap swipe to lock in your deduction.';
    } else if (hasBreached) {
      title =
          '$breachedCount trip${breachedCount == 1 ? '' : 's'} past 7-day ATO SLA';
      subtitle = 'Review driving record checks to protect your audit shield.';
    } else {
      title =
          '$slaPending trip${slaPending == 1 ? '' : 's'} approaching 7-day ATO SLA';
      subtitle = 'Confirm within 7 days to keep your logbook contemporaneous.';
    }

    return Container(
      key: const ValueKey('home-sla-passive-action-card'),
      padding: const EdgeInsets.all(S.lg),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(
          color: hasBreached ? AppColor.brand : AppColor.line,
        ),
      ),
      child: Row(
        children: [
          Icon(
            hasBreached ? LucideIcons.triangleAlert : LucideIcons.clock,
            color: AppColor.brand,
            size: 20,
          ),
          const SizedBox(width: S.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.titleSmall),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppType.body.copyWith(color: AppColor.inkSubtle),
                ),
              ],
            ),
          ),
          const SizedBox(width: S.md),
          FilledButton.tonal(
            onPressed: () {
              if (hasPassive) {
                _openPassiveSwipeReview(context, pendingPassive);
              } else if (forensicReport != null) {
                _openAuditShield(context, forensicReport);
              }
            },
            child: Text(hasPassive ? 'Review' : 'Check'),
          ),
        ],
      ),
    );
  }

  void _openPassiveSwipeReview(
    BuildContext context,
    List<PassiveTripCandidate> pendingPassive,
  ) {
    final selectedVehicle = appState.primaryVehicle;
    final vehicleId = selectedVehicle?.id ?? 'default_vehicle';
    const ingestionService = PassiveTripIngestionService();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WeeklySwipeReviewScreen(
          candidates: pendingPassive,
          showCarEstimate: appState.activeTaxRule.isVerified &&
              VehicleClassificationEngine.canIllustrateCarMethods(
                  appState.primaryVehicle),
          onApprove: (candidate, classification) async {
            if (widget.onApprovePassiveCandidate != null) {
              widget.onApprovePassiveCandidate!(candidate, classification);
            } else {
              final result = ingestionService.approveCandidate(
                candidate,
                classification: classification,
                vehicleId: vehicleId,
                taxMethod: selectedVehicle?.taxMethod ?? TaxMethod.centsPerKm,
              );
              if (!await saveTripFromUi(context, appState, result.trip)) {
                throw StateError("Trip was not saved");
              }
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
        !appState.activeTaxRule.isVerified ||
        !VehicleClassificationEngine.canIllustrateCarMethods(vehicle) ||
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
