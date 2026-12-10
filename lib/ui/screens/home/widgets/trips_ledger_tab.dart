import '../../../widgets/adaptive_row.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../../core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../state/app_state.dart';
import '../../cpk/cpk_trip_entry_screen.dart';
import '../../logbook/logbook_trip_entry_screen.dart';
import '../../trips/trip_detail_screen.dart';
import '../../trips/trip_live_tracking_screen.dart';
import '../../evidence/evidence_review_screen.dart';
import '../../audit/ato_audit_shield_sheet.dart';
import '../../trips/back_capture_trip_sheet.dart';
import '../../workflow/workflow_screen.dart';
import '../../workflow/workflow_trip_editor.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import 'scaffold_bottom_nav_bar.dart';
import '../../../../services/engine/evidence_review_service.dart';
import '../../../../services/tax/ato_tax_period_engine.dart';
import '../../../../services/tracking/location_permission_service.dart';
import '../../tracking/tracking_setup_screen.dart';

class TripsLedgerTab extends StatefulWidget {
  final AppState appState;

  final String? initialFilter;
  final String? initialVehicleId;
  final String? financialYear;

  const TripsLedgerTab({
    super.key,
    required this.appState,
    this.initialFilter,
    this.initialVehicleId,
    this.financialYear,
  });

  @override
  State<TripsLedgerTab> createState() => _TripsLedgerTabState();
}

class _TripsLedgerTabState extends State<TripsLedgerTab> {
  Set<String> _reviewTripIds = {};
  Map<String, String> _reviewReasons = {};

  @override
  void initState() {
    super.initState();
    _selectedVehicleId = widget.initialVehicleId;
    if (const ['All', 'Needs review', 'Business', 'Personal']
        .contains(widget.initialFilter)) {
      _selectedFilter = widget.initialFilter!;
    }
  }

  String _selectedFilter =
      'All'; // 'All', 'Needs review', 'Business', 'Personal'
  String?
      _selectedVehicleId; // null = follow active primary vehicle, or specific vehicle id

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.appState,
        builder: (context, _) => _buildLedger(context),
      );

  Widget _buildLedger(BuildContext context) {
    final appState = widget.appState;
    final primaryVeh = appState.primaryVehicle;
    final activeVehicleId = _selectedVehicleId ?? primaryVeh?.id;

    final activeVehicle =
        appState.vehicles.where((v) => v.id == activeVehicleId).firstOrNull ??
            primaryVeh;
    final report = const EvidenceReviewService().evaluate(
      vehicle: activeVehicle,
      financialYear:
          widget.financialYear ?? appState.activeTaxRule.financialYear,
      trips: appState.trips,
      expenses: appState.expenses,
    );
    final vehicleTrips = report.trips;
    _reviewTripIds = report.items
        .whereType<TripReviewItem>()
        .map((item) => item.tripId)
        .toSet();
    _reviewReasons = {
      for (final item in report.items.whereType<TripReviewItem>())
        item.tripId: item.description,
    };
    if (activeVehicle?.taxMethod == TaxMethod.logbook) {
      for (final trip in vehicleTrips.where(_missingLogbookFields)) {
        _reviewTripIds.add(trip.id);
        _reviewReasons.putIfAbsent(
            trip.id, () => 'Check journey dates and readings');
      }
    }
    final filteredTrips = vehicleTrips.where((t) {
      if (_selectedFilter == 'Needs review') {
        return _reviewTripIds.contains(t.id);
      }
      if (_selectedFilter == 'Business') {
        return t.classification == TripClassification.business;
      }
      if (_selectedFilter == 'Personal') {
        return t.classification == TripClassification.personal;
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        backgroundColor: AppColor.canvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Trips',
              style: AppType.title.copyWith(
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              activeVehicle?.displayName ?? 'Your vehicle',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.bodyStrong.copyWith(
                color: AppColor.inkSubtle,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Add trip',
            icon: const Icon(AppIcons.add),
            onPressed: () => _addTrip(context, appState),
          ),
          PopupMenuButton<String>(
            tooltip: 'Trip tools',
            onSelected: (value) {
              if (value == 'drive') {
                if (!appState.isDriving && activeVehicleId != null) {
                  appState.selectVehicle(activeVehicleId);
                }
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => TripLiveTrackingScreen(appState: appState),
                ));
              } else if (value == 'backCapture' && activeVehicle != null) {
                AppBottomSheet.show<void>(
                  context,
                  builder: (_) => BackCaptureTripSheet(
                    vehicleId: activeVehicle.id,
                    taxMethod: activeVehicle.taxMethod,
                    userProfile: appState.userProfile,
                    jobSites: appState.jobSites,
                    initialStartOdometer:
                        appState.getVehicleCurrentOdometer(activeVehicle.id),
                    onSave: (trip) {
                      appState.recordTrip(trip);
                    },
                  ),
                );
              } else if (value == 'evidence') {
                EvidenceReviewScreen.show(context,
                    appState: appState,
                    vehicleId: activeVehicleId,
                    financialYear: widget.financialYear);
              } else if (value == 'shield') {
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
                    onRecoverGhostTrip: activeVehicle == null
                        ? null
                        : (candidate) {
                            Navigator.of(context).pop();
                            AppBottomSheet.show<void>(
                              context,
                              builder: (_) => BackCaptureTripSheet(
                                vehicleId: activeVehicle.id,
                                taxMethod: activeVehicle.taxMethod,
                                userProfile: appState.userProfile,
                                jobSites: appState.jobSites,
                                initialStartOdometer: appState.currentOdometer,
                                initialDepartureTime:
                                    candidate.receiptTimestamp,
                                onSave: (trip) {
                                  appState.recordTrip(trip);
                                },
                              ),
                            );
                          },
                  ),
                );
              } else {
                if (activeVehicleId != null) {
                  appState.selectVehicle(activeVehicleId);
                }
                WorkflowScreen.show(context, appState);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'drive',
                child: Text(appState.isDriving
                    ? 'Open current drive'
                    : 'Start manually'),
              ),
              if (activeVehicle != null)
                const PopupMenuItem(
                    value: 'backCapture',
                    child: Text('Back-capture missed trip')),
              const PopupMenuItem(
                  value: 'evidence', child: Text('Review evidence')),
              const PopupMenuItem(
                  value: 'shield', child: Text('ATO Audit Shield')),
              const PopupMenuItem(
                  value: 'workflow', child: Text('Accountant workflow')),
            ],
          ),
          if (appState.vehicles.length > 1)
            PopupMenuButton<String>(
              icon: const Icon(AppIcons.vehicle,
                  color: AppColor.surfaceNavy, size: AppIconSize.control),
              tooltip: 'Switch Vehicle Ledger',
              onSelected: (vehId) {
                setState(() {
                  _selectedVehicleId = vehId;
                });
              },
              itemBuilder: (ctx) => [
                for (final v in appState.vehicles)
                  PopupMenuItem<String>(
                    value: v.id,
                    child: AdaptiveRow(
                      children: [
                        Icon(
                          v.id == activeVehicleId
                              ? AppIcons.selected
                              : AppIcons.unselected,
                          size: AppIconSize.inline,
                          color: v.id == activeVehicleId
                              ? AppColor.positive
                              : AppColor.inkMuted,
                        ),
                        const SizedBox(width: 8),
                        Text('${v.regoPlate} (${v.displayName})',
                            style: AppType.secondary.copyWith(color: AppColor.ink)),
                      ],
                    ),
                  ),
              ],
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: 12, children: [
                    Text('FY ${report.financialYear}',
                        style: AppType.bodyStrong),
                    if (vehicleTrips.isNotEmpty)
                      Text(
                          '${Formatters.distance(vehicleTrips.fold<double>(0, (km, trip) => km + trip.businessDistanceKm))} business',
                          style: AppType.secondary),
                  ]))),
          if (vehicleTrips.isNotEmpty)
            Container(
              color: AppColor.canvas,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: AdaptiveRow(
                  children: [
                    _buildFilterChip('All', vehicleTrips.length),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      'Needs review',
                      vehicleTrips
                          .where((t) => _reviewTripIds.contains(t.id))
                          .length,
                      isAlert: vehicleTrips
                          .any((t) => _reviewTripIds.contains(t.id)),
                    ),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      'Business',
                      vehicleTrips
                          .where((t) =>
                              t.classification == TripClassification.business)
                          .length,
                    ),
                    if (activeVehicle?.taxMethod == TaxMethod.logbook) ...[
                      const SizedBox(width: 8),
                      _buildFilterChip(
                        'Personal',
                        vehicleTrips
                            .where((t) =>
                                t.classification == TripClassification.personal)
                            .length,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (activeVehicle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(activeVehicle.taxMethod == TaxMethod.logbook
                    ? 'Logbook records'
                    : 'Cents per kilometre records'),
                children: [
                  Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                          activeVehicle.taxMethod == TaxMethod.logbook
                              ? 'Record the dates, opening and closing odometer readings, kilometres and reason for each journey. Include private travel during your representative logbook period of at least 12 continuous weeks. Record trips as soon as possible after driving.'
                              : 'Keep a record of how you worked out your work-related kilometres. Include the work purpose for each business journey. A 12-week logbook is not required for this method.',
                          style: AppType.secondary)),
                ],
              ),
            ),
          const Divider(height: 1, color: AppColor.line),
        ])),
        if (filteredTrips.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: vehicleTrips.isEmpty
                  ? _buildEmptyTripsCard(context, appState, activeVehicle)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('No trips in this filter',
                            style: AppType.section),
                        const SizedBox(height: 12),
                        Text(
                            'Choose another filter to see your recorded trips.',
                            style: AppType.secondary
                                .copyWith(fontWeight: FontWeight.w500)),
                        const SizedBox(height: 20),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () =>
                              setState(() => _selectedFilter = 'All'),
                          child: const Text('Show all trips'),
                        ),
                      ],
                    ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                (ModalRoute.of(context)?.canPop ?? false)
                    ? 20
                    : ScaffoldBottomNavBar.clearanceFor(context,
                        taxMethod: appState.primaryVehicle?.taxMethod)),
            sliver: SliverList.separated(
              itemCount: filteredTrips.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: AppColor.hairline),
              itemBuilder: (_, index) {
                final trip = filteredTrips[index];
                final previous =
                    index > 0 ? filteredTrips[index - 1].date : null;
                final startsDay = previous == null ||
                    DateUtils.dateOnly(previous) !=
                        DateUtils.dateOnly(trip.date);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (startsDay)
                      Padding(
                        padding:
                            EdgeInsets.fromLTRB(4, index == 0 ? 0 : 14, 4, 12),
                        child: Text(
                          Formatters.date(trip.date),
                          style: AppType.secondary,
                        ),
                      ),
                    _buildTripCard(trip, appState, activeVehicle),
                  ],
                );
              },
            ),
          ),
        const SliverPadding(
          padding: EdgeInsets.only(bottom: 88),
          sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
        ),
      ]),
    );
  }

  Widget _buildEmptyTripsCard(
    BuildContext context,
    AppState appState,
    Vehicle? activeVehicle,
  ) {
    final car = activeVehicle?.bluetoothDeviceName ??
        appState.primaryVehicle?.bluetoothDeviceName;
    final configured = car != null && car.isNotEmpty;
    final background = appState.locationPermissionStatus ==
        AppLocationPermissionStatus.grantedBackground;
    final isDriving = appState.isDriving;
    final connected = configured && appState.isBluetoothLinked;

    final (String gpsLabel, IconData gpsIcon, Color gpsBg, Color gpsFg) =
        isDriving
            ? (
                'Auto-tracking: Recording',
                LucideIcons.navigation,
                AppColor.positiveTint,
                AppColor.positiveStrong,
              )
            : (configured && background && connected)
                ? (
                    'Auto-tracking: Connected',
                    LucideIcons.radio,
                    AppColor.positiveTint,
                    AppColor.positiveStrong,
                  )
                : (configured && background)
                    ? (
                        'Auto-tracking: Ready',
                        LucideIcons.radio,
                        AppColor.surfaceMuted,
                        AppColor.inkMuted,
                      )
                    : (
                        'Auto-tracking: Off',
                        LucideIcons.bluetoothOff,
                        AppColor.surfaceMuted,
                        AppColor.inkMuted,
                      );

    final isLogbook = activeVehicle?.taxMethod == TaxMethod.logbook;
    final logbookStarted = activeVehicle?.logbookStartDate != null;
    final logbookProgress = logbookStarted
        ? (appState.currentLogbookWeek / 12.0).clamp(0.0, 1.0)
        : 0.0;
    final methodLabel = isLogbook
        ? (logbookStarted
            ? 'Logbook · Week ${appState.currentLogbookWeek} of 12'
            : '12-week logbook ready to start')
        : '0 / ${appState.activeTaxRule.centsPerKmMaxKm.toInt()} km annual cap';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: R.chipR,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const TrackingSetupScreen(),
                  ),
                ),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: gpsBg,
                        borderRadius: R.chipR,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(gpsIcon, size: 14, color: gpsFg),
                          const SizedBox(width: 6),
                          Text(
                            gpsLabel,
                            style: AppType.navLabel.copyWith(
                              color: gpsFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text('No trips yet', style: AppType.section),
          const SizedBox(height: 6),
          Text(
            methodLabel,
            style: AppType.secondary.copyWith(fontFeatures: AppType.tabular),
          ),
          if (isLogbook) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: logbookProgress,
                minHeight: 4,
                backgroundColor: AppColor.hairline,
                color: AppColor.brandBright,
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.brand,
              foregroundColor: AppColor.onNavy,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () => _addTrip(context, appState),
            icon: const Icon(AppIcons.add),
            label: const Text('Add a trip'),
          ),
        ],
      ),
    );
  }

  void _addTrip(BuildContext context, AppState appState) {
    final vehicle = appState.vehicles
            .where((vehicle) => vehicle.id == _selectedVehicleId)
            .firstOrNull ??
        appState.primaryVehicle;
    final currentYear = const AtoTaxPeriodEngine().forDate(DateTime.now());
    final scopedStartYear = widget.financialYear == null
        ? null
        : int.tryParse(widget.financialYear!.split(RegExp(r'[-–]')).first);
    final requiresDate =
        scopedStartYear != null && scopedStartYear != currentYear.startYear;
    final initialDate =
        requiresDate ? AtoFinancialYear(scopedStartYear).startDate : null;
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => vehicle?.taxMethod == TaxMethod.logbook
            ? LogbookTripEntryScreen(
                appState: appState,
                vehicleId: vehicle?.id,
                initialDate: initialDate,
                requireDateConfirmation: requiresDate,
              )
            : CpkTripEntryScreen(
                appState: appState,
                vehicleId: vehicle?.id,
                initialDate: initialDate,
                requireDateConfirmation: requiresDate,
              )));
  }

  String _cleanPlaceName(String? raw, {String fallback = 'Destination'}) {
    if (raw == null || raw.trim().isEmpty) return fallback;
    final parts = raw.split(',');
    final first = parts.first.trim();
    return first.isNotEmpty ? first : fallback;
  }

  bool _missingLogbookFields(Trip trip) =>
      trip.recordedEndDate == null || trip.endOdometer <= trip.startOdometer;

  Widget _buildTripCard(Trip trip, AppState appState,
      [Vehicle? vehicleOverride]) {
    final private = trip.classification == TripClassification.personal;
    final needsReview = _reviewTripIds.contains(trip.id);
    final purpose =
        EvidenceReviewService.hasMeaningfulBusinessPurpose(trip.purpose)
            ? trip.purpose.trim()
            : '';
    final route = [trip.originAddress, trip.destinationAddress]
        .whereType<String>()
        .map((p) => _cleanPlaceName(p, fallback: ''))
        .where((p) => p.isNotEmpty)
        .join(' → ');
    final end = trip.recordedEndDate;
    final logbook = vehicleOverride?.taxMethod == TaxMethod.logbook;
    final use = trip.isMixed
        ? 'Mixed use'
        : private
            ? 'Private'
            : trip.isBusiness
                ? 'Business'
                : 'Unclassified';
    return Material(
      key: ValueKey(trip.id),
      color: AppColor.surface,
      child: InkWell(
        onTap: () =>
            TripDetailScreen.show(context, trip: trip, appState: appState),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(use,
                      style: AppType.secondary.copyWith(
                          color: needsReview
                              ? AppColor.attentionStrong
                              : AppColor.inkMuted))),
              Text(Formatters.distance(trip.distanceKm),
                  style: AppType.bodyStrong),
              const Icon(Icons.chevron_right,
                  size: 18, color: AppColor.inkSubtle),
            ]),
            const SizedBox(height: 6),
            Text(
                private
                    ? 'Private journey'
                    : purpose.isNotEmpty
                        ? purpose
                        : trip.isBusiness
                            ? 'Add the business purpose'
                            : 'Confirm the reason for this trip',
                style: AppType.cardTitle),
            if (route.isNotEmpty && !private)
              Text(route, style: AppType.secondary),
            if (trip.isMixed)
              Text('${Formatters.distance(trip.businessDistanceKm)} for work',
                  style: AppType.secondary),
            if (logbook) ...[
              const SizedBox(height: 6),
              Text(
                  trip.endOdometer > trip.startOdometer
                      ? 'Odometer  ${trip.startOdometer.toStringAsFixed(1)} → ${trip.endOdometer.toStringAsFixed(1)} km'
                      : 'Odometer readings missing',
                  style: AppType.secondary),
              if (end != null && !DateUtils.isSameDay(trip.date, end))
                Text('Ended ${Formatters.date(end)}', style: AppType.secondary),
            ],
            if (needsReview) ...[
              const Divider(color: AppColor.hairline),
              Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(_reviewReasons[trip.id] ?? 'Check trip details',
                        style: AppType.secondary),
                    TextButton(
                        onPressed: () {
                          if (logbook && _missingLogbookFields(trip)) {
                            Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => LogbookTripEntryScreen(
                                    appState: appState,
                                    vehicleId: trip.vehicleId,
                                    detectedTrip: trip)));
                          } else {
                            WorkflowTripEditor.show(context,
                                appState: appState, trip: trip);
                          }
                        },
                        child: const Text('Review')),
                  ]),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, int count, {bool isAlert = false}) {
    final isSelected = _selectedFilter == label;
    return ChoiceChip(
      label: Text('${label == 'Personal' ? 'Private' : label}  $count'),
      selected: isSelected,
      backgroundColor: isAlert ? AppColor.attentionTint : AppColor.surface,
      onSelected: (_) {
        HapticFeedback.selectionClick();
        setState(() => _selectedFilter = label);
      },
    );
  }
}
