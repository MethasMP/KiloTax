import '../../../../services/vehicle/vehicle_classification_engine.dart';
import '../../../../core/layout/viewport_budget.dart';
import '../../../widgets/ledger_header.dart';
import 'package:provider/provider.dart';
import '../../trips/trip_save.dart';
import 'trip_landscape.dart';
import '../../../widgets/vertical_timeline_entry.dart';
import '../../../widgets/ledger_week_strip.dart';
import '../../../widgets/adaptive_row.dart';
import '../../../../core/theme/app_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../data/models/vehicle_expense.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../state/app_state.dart';
import '../../cpk/cpk_trip_entry_screen.dart';
import '../../logbook/logbook_trip_entry_screen.dart';
import '../../trips/trip_detail_screen.dart';
import '../../trips/trip_live_tracking_screen.dart';
import '../../trips/trip_sort_screen.dart';
import '../../workflow/workflow_trip_editor.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/engine/evidence_review_service.dart';
import '../../../../services/tax/ato_tax_period_engine.dart';

class TripsLedgerTab extends StatefulWidget {
  final AppState appState;

  final String? initialFilter;
  final String? initialVehicleId;
  final String? financialYear;

  final DateTime? selectedDay;
  final ValueChanged<DateTime?>? onDayChanged;
  const TripsLedgerTab({
    super.key,
    this.selectedDay,
    this.onDayChanged,
    required this.appState,
    this.initialFilter,
    this.initialVehicleId,
    this.financialYear,
  });

  @override
  State<TripsLedgerTab> createState() => _TripsLedgerTabState();
}

class _TripsLedgerTabState extends State<TripsLedgerTab> {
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

  Set<String> _reviewTripIds = {};
  Map<String, String> _reviewReasons = {};

  EvidenceReviewReport? _cachedReport;
  Vehicle? _memoVehicle;
  String? _memoFy;
  List<Trip> _memoTrips = const [];
  List<VehicleExpense> _memoExpenses = const [];

  EvidenceReviewReport _evaluateLedgerReport(
      AppState appState, Vehicle? activeVehicle) {
    final fy = widget.financialYear ?? appState.activeTaxRule.financialYear;
    final trips = appState.trips;
    final expenses = appState.expenses;
    if (_cachedReport != null &&
        identical(_memoVehicle, activeVehicle) &&
        _memoFy == fy &&
        listEquals(_memoTrips, trips) &&
        listEquals(_memoExpenses, expenses)) {
      return _cachedReport!;
    }
    final evaluated = const EvidenceReviewService().evaluate(
      vehicle: activeVehicle,
      financialYear: fy,
      trips: trips,
      expenses: expenses,
    );
    _cachedReport = evaluated;
    _memoVehicle = activeVehicle;
    _memoFy = fy;
    _memoTrips = trips;
    _memoExpenses = expenses;
    return evaluated;
  }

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

  // Keep GPS ticks and unrelated saves out of the scrolling ledger.
  @override
  Widget build(BuildContext context) => ChangeNotifierProvider<AppState>.value(
      value: widget.appState,
      child: Selector<AppState, List<Object?>>(
        selector: (_, state) {
          final vehicles = state.vehicles;
          final active =
              vehicles.where((v) => v.id == _selectedVehicleId).firstOrNull ??
                  state.primaryVehicle;
          final report = _evaluateLedgerReport(state, active);
          return [
            report,
            vehicles,
            state.primaryVehicle,
            state.isDriving,
            state.tripConflicts,
            state.syncErrorMessage,
            state.locationPermissionStatus,
            state.isPreciseLocationEnabled,
            state.isLowPowerModeActive,
            state.isBluetoothLinked,
            state.activeTaxRule.centsPerKmRate,
            state.activeTaxRule.centsPerKmMaxKm,
            if (report.trips.isEmpty) state.currentLogbookWeek
          ];
        },
        builder: (context, data, _) =>
            _buildLedger(context, data.first! as EvidenceReviewReport),
      ));

  String _versionLabel(Trip trip) => trip.isDeleted
      ? 'Deleted'
      : '${trip.useLabel} · ${Formatters.distance(trip.businessDistanceKm)} work / ${Formatters.distance(trip.distanceKm)} total · ${trip.purpose}';

  Future<void> _resolveConflict(Trip local, Trip cloud) async {
    final useCloud = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Choose which trip to keep'),
              scrollable: true,
              content: Text(
                  'Device\n${_versionLabel(local)}\n\nCloud\n${_versionLabel(cloud)}\n\nThe selected version replaces the other one.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                if (!cloud.isDeleted)
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(local.isDeleted
                          ? 'Confirm deletion'
                          : 'Keep device')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(
                        cloud.isDeleted ? 'Accept deletion' : 'Keep cloud')),
              ],
            ));
    if (!mounted || useCloud == null) return;
    final saved = await widget.appState
        .resolveTripConflict(local, cloud, useCloud: useCloud);
    if (!saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Could not apply that version. Review the trip again.')));
    }
  }

  EvidenceReviewReport? _summaryReport;
  late List<Trip> _unclassified;
  late double _workKm, _totalKm;
  void _refreshSummary(EvidenceReviewReport report) {
    final vehicleTrips = report.trips;
    final activeVehicle = report.vehicle;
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
            trip.id,
            () => trip.recordedEndDate == null
                ? 'Add the journey end time'
                : 'Add opening and closing odometer readings');
      }
    }
    if (activeVehicle?.taxMethod == TaxMethod.logbook) {
      for (final trip in vehicleTrips.where((t) => t.isBusiness || t.isMixed)) {
        final gaps = [
          if (trip.recordedEndDate == null) 'end date',
          if (trip.destinationAddress?.trim().isNotEmpty != true) 'destination',
          if (!EvidenceReviewService.hasMeaningfulBusinessPurpose(trip.purpose))
            'work purpose',
          if (trip.endOdometer <= trip.startOdometer ||
              (trip.endOdometer - trip.startOdometer - trip.distanceKm).abs() >
                  0.1)
            'odometer readings',
        ];
        if (gaps.isNotEmpty) {
          _reviewTripIds.add(trip.id);
          _reviewReasons[trip.id] = 'Check ${gaps.join(" · ")}';
        }
      }
    }
    _unclassified = vehicleTrips
        .where((t) => t.classification == TripClassification.unclassified)
        .toList();

    _workKm =
        vehicleTrips.fold<double>(0, (km, t) => km + t.businessDistanceKm);
    _totalKm = vehicleTrips.fold<double>(0, (km, t) => km + t.distanceKm);
    _summaryReport = report;
  }

  Widget _buildLedger(BuildContext context, EvidenceReviewReport report) {
    final appState = widget.appState;
    final primaryVeh = appState.primaryVehicle;
    final activeVehicleId = _selectedVehicleId ?? primaryVeh?.id;

    final activeVehicle = report.vehicle;
    final vehicleTrips = report.trips;
    if (!identical(_summaryReport, report)) {
      _refreshSummary(report);
    }
    final unclassifiedTrips = _unclassified;
    final workKm = _workKm;
    final totalKm = _totalKm;
    // EvidenceReviewService already orders the scoped trips newest first.
    final dayTrips = _day == null
        ? vehicleTrips
        : vehicleTrips.where((t) => DateUtils.isSameDay(t.date, _day)).toList();
    final filteredTrips = _selectedFilter == "All"
        ? dayTrips
        : dayTrips.where((t) {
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
      bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                if (!appState.isDriving &&
                    primaryVeh != null &&
                    activeVehicleId == primaryVeh.id) ...[
                  Expanded(
                      child: Tooltip(
                          message: 'Start GPS trip',
                          child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppColor.brandTint,
                                  foregroundColor: AppColor.brand,
                                  minimumSize: const Size(48, 54),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  shape: const StadiumBorder()),
                              onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                      builder: (_) => TripLiveTrackingScreen(
                                          appState: appState))),
                              icon: const Icon(Icons.navigation_rounded,
                                  size: 18),
                              label: const Text('Start GPS')))),
                  const SizedBox(width: 10)
                ],
                Expanded(
                    child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: AppColor.brand,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shadowColor: Colors.black38,
                            minimumSize: const Size(48, 54),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            shape: const StadiumBorder()),
                        onPressed: () => _addTrip(context, appState),
                        icon: const Icon(AppIcons.add),
                        label: Text(
                            vehicleTrips.isEmpty ? 'Add a trip' : 'Add trip')))
              ]))),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
            child: SafeArea(
                bottom: false,
                child: Column(children: [
                  for (final conflict in appState.tripConflicts)
                    ListTile(
                      title: Text(
                          'Choose a version · ${conflict.local.date.toLocal().toIso8601String().split('T').first}'),
                      subtitle: Text(
                          'Device · ${_versionLabel(conflict.local)}\nCloud · ${_versionLabel(conflict.cloud)}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          _resolveConflict(conflict.local, conflict.cloud),
                    ),
                  if (appState.syncErrorMessage != null &&
                      appState.tripConflicts.isEmpty)
                    ListTile(
                      leading: const Icon(Icons.cloud_off_outlined),
                      title: const Text('Backup incomplete'),
                      subtitle: Text(appState.syncErrorMessage!),
                      trailing: TextButton(
                          onPressed: appState.triggerBackgroundSync,
                          child: const Text('Retry')),
                    ),
                  LayoutBuilder(builder: (context, constraints) {
                    final pad =
                        ViewportBudget.fromConstraints(context, constraints)
                                .isNarrow
                            ? S.lg
                            : S.xl;
                    return Padding(
                        padding: EdgeInsets.fromLTRB(pad, S.xs, pad, S.sm),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              LedgerHeader(
                                title: 'Trips',
                                calendarVisible: _calendarOpen || _day != null,
                                onToggleCalendar: () => setState(() {
                                  _calendarOpen =
                                      !(_calendarOpen || _day != null);
                                  if (!_calendarOpen) _day = null;
                                }),
                              ),
                              if (_calendarOpen || _day != null)
                                LedgerWeekStrip(
                                    day: _day,
                                    recordDays: {
                                      for (final trip in vehicleTrips)
                                        DateUtils.dateOnly(trip.date)
                                    },
                                    anchor: dayTrips.isEmpty
                                        ? DateTime.now()
                                        : dayTrips.first.date,
                                    onChanged: (value) =>
                                        setState(() => _day = value)),
                              const SizedBox(height: S.md),
                              ClipRRect(
                                  borderRadius: BorderRadius.circular(28),
                                  child: ColoredBox(
                                      color: AppColor.brandTint,
                                      child: CustomPaint(
                                          painter: const TripLandscape(),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                      20, 18, 16, 84),
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  children: [
                                                    Wrap(
                                                        spacing: 10,
                                                        runSpacing: 4,
                                                        children: [
                                                          Text(
                                                              'FY ${report.financialYear}',
                                                              style: AppType
                                                                  .bodyStrong),
                                                          if (activeVehicle
                                                                  ?.taxMethod ==
                                                              TaxMethod.logbook)
                                                            const Text(
                                                                'Logbook',
                                                                style: AppType
                                                                    .secondary)
                                                        ]),
                                                    const SizedBox(height: 12),
                                                    const Text(
                                                        'Business distance',
                                                        style:
                                                            AppType.secondary),
                                                    TweenAnimationBuilder<
                                                            double>(
                                                        duration:
                                                            const Duration(
                                                                milliseconds:
                                                                    420),
                                                        curve:
                                                            Curves.easeOutCubic,
                                                        tween:
                                                            Tween(end: workKm),
                                                        builder: (_, value,
                                                                __) =>
                                                            Text.rich(
                                                                TextSpan(
                                                                    text: value
                                                                        .toStringAsFixed(
                                                                            1),
                                                                    children: [
                                                                      TextSpan(
                                                                          text:
                                                                              '\u202fkm',
                                                                          style: AppType
                                                                              .metricSmall
                                                                              .copyWith(color: AppColor.brand))
                                                                    ]),
                                                                style: AppType
                                                                    .metricHero
                                                                    .copyWith(
                                                                        color: AppColor
                                                                            .ink))),
                                                    const SizedBox(height: 6),
                                                    Text(
                                                        '${vehicleTrips.length} ${vehicleTrips.length == 1 ? 'trip' : 'trips'}  ·  ${Formatters.distance(totalKm)} total',
                                                        style:
                                                            AppType.secondary),
                                                  ]))))),
                              if (appState.vehicles.length > 1 ||
                                  appState.isDriving) ...[
                                const SizedBox(height: S.sm),
                                AdaptiveRow(children: [
                                  if (appState.vehicles.length > 1) ...[
                                    const Icon(
                                        Icons.directions_car_filled_rounded,
                                        size: 20,
                                        color: AppColor.brand),
                                    const SizedBox(width: 8),
                                    Expanded(
                                        child: DefaultTextStyle.merge(
                                            style: AppType.bodyStrong,
                                            child: PopupMenuButton<String>(
                                              tooltip: 'Switch vehicle',
                                              onSelected: (vehId) {
                                                setState(() {
                                                  _selectedVehicleId = vehId;
                                                  _day = null;
                                                });
                                              },
                                              itemBuilder: (ctx) => [
                                                for (final v
                                                    in appState.vehicles)
                                                  PopupMenuItem<String>(
                                                    value: v.id,
                                                    child: AdaptiveRow(
                                                      children: [
                                                        Icon(
                                                          v.id == activeVehicleId
                                                              ? AppIcons
                                                                  .selected
                                                              : AppIcons
                                                                  .unselected,
                                                          size: AppIconSize
                                                              .inline,
                                                          color: v.id ==
                                                                  activeVehicleId
                                                              ? AppColor
                                                                  .positive
                                                              : AppColor
                                                                  .inkMuted,
                                                        ),
                                                        const SizedBox(
                                                            width: 8),
                                                        Text(
                                                          '${v.regoPlate} (${v.displayName})',
                                                          style: AppType
                                                              .secondary
                                                              .copyWith(
                                                                  color:
                                                                      AppColor
                                                                          .ink),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                              ],
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 6),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        activeVehicle
                                                                ?.displayName ??
                                                            'Your vehicle',
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    const Icon(
                                                      Icons.expand_more_rounded,
                                                      size: 18,
                                                      color: AppColor.ink,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ))),
                                  ] else
                                    const Spacer(),
                                  if (appState.isDriving) ...[
                                    if (appState.vehicles.length > 1)
                                      const SizedBox(width: S.sm),
                                    Semantics(
                                      button: true,
                                      label: 'View current trip',
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor:
                                              AppColor.positiveTint,
                                          foregroundColor: AppColor.positive,
                                          side: const BorderSide(
                                              color:
                                                  AppColor.positiveTintStrong),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                          minimumSize: const Size(48, 48),
                                          tapTargetSize:
                                              MaterialTapTargetSize.padded,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20)),
                                        ),
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  TripLiveTrackingScreen(
                                                      appState: appState),
                                            ),
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.fiber_manual_record_rounded,
                                          size: 12,
                                          color: AppColor.positive,
                                        ),
                                        label: Text(
                                          'Live trip',
                                          style: AppType.secondary.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: AppColor.positive,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ]),
                              ],
                            ]));
                  }),
                  if (vehicleTrips.isNotEmpty)
                    Container(
                      color: Colors.transparent,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        child: Row(
                          children: [
                            _buildFilterChip('All', dayTrips.length),
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              'Needs review',
                              dayTrips
                                  .where((t) => _reviewTripIds.contains(t.id))
                                  .length,
                              isAlert: dayTrips
                                  .any((t) => _reviewTripIds.contains(t.id)),
                            ),
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              'Business',
                              dayTrips
                                  .where((t) =>
                                      t.classification ==
                                      TripClassification.business)
                                  .length,
                            ),
                            if (activeVehicle?.taxMethod ==
                                TaxMethod.logbook) ...[
                              const SizedBox(width: 8),
                              _buildFilterChip(
                                'Personal',
                                dayTrips
                                    .where((t) =>
                                        t.classification ==
                                        TripClassification.personal)
                                    .length,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (unclassifiedTrips.length >= 2)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(S.lg, S.md, S.lg, 0),
                      child: Material(
                        color: AppColor.attentionTintSoft,
                        shape: RoundedRectangleBorder(
                          borderRadius: R.controlR,
                          side: BorderSide(
                            color: AppColor.attention.withValues(alpha: 0.28),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => TripSortScreen.show(
                            context,
                            appState: appState,
                            trips: unclassifiedTrips,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.md,
                              vertical: S.sm + S.xxs,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${unclassifiedTrips.length} auto-trips ready to sort',
                                    style: AppType.bodyStrong.copyWith(
                                      color: AppColor.attentionInk,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: S.sm),
                                Text(
                                  'Sort all',
                                  style: AppType.bodyStrong.copyWith(
                                    color: AppColor.brand,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ]))),
        if (filteredTrips.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: vehicleTrips.isEmpty
                  ? _buildEmptyTrips(context, appState, activeVehicle)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('No trips match your filters',
                            style: AppType.section),
                        const SizedBox(height: 12),
                        Text(
                            'Choose another date or trip type, or show all trips.',
                            style: AppType.secondary
                                .copyWith(fontWeight: FontWeight.w500)),
                        const SizedBox(height: 20),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () => setState(() {
                            _selectedFilter = 'All';
                            _day = null;
                          }),
                          child: const Text('Show all trips'),
                        ),
                      ],
                    ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.builder(
              itemCount: filteredTrips.length,
              itemBuilder: (_, index) {
                final trip = filteredTrips[index];
                final previous =
                    index > 0 ? filteredTrips[index - 1].date : null;
                final startsDay = previous == null ||
                    DateUtils.dateOnly(previous) !=
                        DateUtils.dateOnly(trip.date);
                final endsDay = index == filteredTrips.length - 1 ||
                    !DateUtils.isSameDay(
                        trip.date, filteredTrips[index + 1].date);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (startsDay)
                      Padding(
                        padding:
                            EdgeInsets.fromLTRB(4, index == 0 ? 0 : 14, 4, 12),
                        child: Text(
                          Formatters.date(trip.date),
                          style: AppType.bodyStrong,
                        ),
                      ),
                    VerticalTimelineEntry(
                      key: ValueKey('trip-timeline-${trip.id}'),
                      connectAbove: !startsDay,
                      connectBelow: !endsDay,
                      markerColor: _reviewTripIds.contains(trip.id)
                          ? AppColor.attentionStrong
                          : AppColor.brand,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: S.sm),
                        child: _buildTripCard(trip, appState, activeVehicle),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        if (_day != null && filteredTrips.isNotEmpty)
          SliverToBoxAdapter(
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                      'Total distance · ${Formatters.distance(filteredTrips.fold<double>(0, (km, trip) => km + trip.distanceKm))}',
                      style: AppType.bodyStrong))),
        const SliverPadding(
          padding: EdgeInsets.only(bottom: 20),
          sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
        ),
      ]),
    );
  }

  Widget _buildEmptyTrips(
    BuildContext context,
    AppState appState,
    Vehicle? activeVehicle,
  ) {
    final isLogbook = activeVehicle?.taxMethod == TaxMethod.logbook;
    final logbookStarted = activeVehicle?.logbookStartDate != null;
    final logbookProgress = logbookStarted
        ? (appState.currentLogbookWeek / 12.0).clamp(0.0, 1.0)
        : 0.0;
    final methodLabel = !VehicleClassificationEngine.canIllustrateCarMethods(
            activeVehicle)
        ? 'Trip records'
        : isLogbook
            ? (logbookStarted
                ? 'Logbook · Week ${appState.currentLogbookWeek} of 12'
                : 'Logbook has not started')
            : 'Annual limit · ${appState.activeTaxRule.centsPerKmMaxKm.toInt()} km';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('No trips yet', style: AppType.section),
        const SizedBox(height: S.xs),
        const Text(
            'Start GPS before you drive, or tap Add a trip to log a past journey.',
            style: AppType.secondary),
        const SizedBox(height: S.md),
        if (activeVehicle != null) const SizedBox(height: S.xs),
        if (activeVehicle != null)
          Text(
            methodLabel,
            style: AppType.secondary.copyWith(fontFeatures: AppType.tabular),
          ),
        if (isLogbook && logbookStarted) ...[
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
      ],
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
    final logbook = vehicleOverride?.taxMethod == TaxMethod.logbook;
    final canShowCpk =
        VehicleClassificationEngine.canIllustrateCarMethods(vehicleOverride) &&
            vehicleOverride?.taxMethod == TaxMethod.centsPerKm;
    final needsLogbookDetails = logbook && _missingLogbookFields(trip);
    final unclassified = trip.classification == TripClassification.unclassified;
    final use = trip.isMixed
        ? 'Mixed use'
        : private
            ? 'Private'
            : trip.isBusiness
                ? 'Business'
                : 'Unclassified';
    return Dismissible(
      key: ValueKey('swipe-${trip.id}'),
      confirmDismiss: (direction) async {
        final target = direction == DismissDirection.startToEnd
            ? TripClassification.business
            : TripClassification.personal;
        HapticFeedback.selectionClick();
        await classifyTrip(context, appState, trip, target);
        return false;
      },
      background: Container(
        decoration: BoxDecoration(
          color: AppColor.positiveTint,
          borderRadius: BorderRadius.circular(R.card),
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: S.lg),
        child: Text(
          'Business',
          style: AppType.bodyStrong.copyWith(color: AppColor.positive),
        ),
      ),
      secondaryBackground: Container(
        decoration: BoxDecoration(
          color: AppColor.surfaceMuted,
          borderRadius: BorderRadius.circular(R.card),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: S.lg),
        child: Text(
          'Private',
          style: AppType.bodyStrong.copyWith(color: AppColor.inkMuted),
        ),
      ),
      child: Material(
        key: ValueKey(trip.id),
        color: AppColor.surface,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: AppColor.hairline),
          borderRadius: BorderRadius.all(Radius.circular(R.card)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              TripDetailScreen.show(context, trip: trip, appState: appState),
          child: Padding(
            padding: const EdgeInsets.all(S.lg),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: needsReview
                            ? AppColor.attentionTint
                            : private
                                ? AppColor.surfaceMuted
                                : AppColor.positiveTint,
                        borderRadius: BorderRadius.circular(14)),
                    child: Icon(
                        needsReview
                            ? Icons.pending_actions_rounded
                            : private
                                ? Icons.home_rounded
                                : Icons.work_outline_rounded,
                        color: needsReview
                            ? AppColor.attentionInk
                            : private
                                ? AppColor.inkMuted
                                : AppColor.positive,
                        size: 21)),
                const SizedBox(width: 10),
                Expanded(
                    child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(use, style: AppType.bodyStrong),
                            Text(
                                TimeOfDay.fromDateTime(trip.date)
                                    .format(context),
                                style: AppType.secondary)
                          ]),
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(Formatters.distance(trip.distanceKm),
                                style: AppType.metricSmall),
                            if (canShowCpk &&
                                (trip.isBusiness || trip.isMixed) &&
                                trip.businessDistanceKm > 0)
                              Text(
                                '~${Formatters.currency(trip.businessDistanceKm * appState.activeTaxRule.centsPerKmRate)}',
                                style: AppType.bodyStrong.copyWith(
                                  color: AppColor.positive,
                                  fontFeatures: AppType.tabular,
                                ),
                              ),
                          ]),
                    ])),
              ]),
              const SizedBox(height: 14),
              Text(
                  private
                      ? 'Private journey'
                      : purpose.isNotEmpty
                          ? purpose
                          : trip.isBusiness
                              ? 'Add the business purpose'
                              : 'Add a trip purpose',
                  style: AppType.cardTitle),
              if (logbook && trip.endOdometer > trip.startOdometer)
                Text(
                  '${Formatters.odometer(trip.startOdometer)}–${Formatters.odometer(trip.endOdometer)} km',
                  style: AppType.secondary.copyWith(
                    fontFeatures: AppType.tabular,
                  ),
                ),
              if (route.isNotEmpty && !private)
                Text(route, style: AppType.secondary),
              if (trip.isMixed)
                Text('${Formatters.distance(trip.businessDistanceKm)} for work',
                    style: AppType.secondary),
              if (needsReview) ...[
                const Divider(color: AppColor.hairline),
                Text(_reviewReasons[trip.id] ?? 'Check trip details',
                    style: AppType.secondary
                        .copyWith(color: AppColor.attentionInk)),
              ],
              if (needsReview)
                TextButton(
                    onPressed: () {
                      if (needsLogbookDetails) {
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
                    child: Text(needsLogbookDetails
                        ? 'Complete logbook entry'
                        : 'Review trip')),
              if (unclassified) ...[
                const SizedBox(height: S.sm),
                Wrap(
                  spacing: S.sm,
                  runSpacing: S.xs,
                  children: [
                    ActionChip(
                      label: Text('Business',
                          style: AppType.secondary.copyWith(
                              color: AppColor.positive,
                              fontWeight: FontWeight.w600)),
                      backgroundColor: AppColor.positiveTint,
                      side:
                          const BorderSide(color: AppColor.positiveTintStrong),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        classifyTrip(context, appState, trip,
                            TripClassification.business);
                      },
                    ),
                    ActionChip(
                      label: Text('Private',
                          style: AppType.secondary.copyWith(
                              color: AppColor.inkMuted,
                              fontWeight: FontWeight.w600)),
                      backgroundColor: AppColor.surfaceMuted,
                      side: const BorderSide(color: AppColor.line),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        classifyTrip(context, appState, trip,
                            TripClassification.personal);
                      },
                    ),
                  ],
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, int count, {bool isAlert = false}) {
    final isSelected = _selectedFilter == label;
    final displayLabel = '${label == 'Personal' ? 'Private' : label}  $count';
    return ChoiceChip(
      label: Text(
        displayLabel,
        style: AppType.secondary.copyWith(
          color: isSelected
              ? AppColor.onNavy
              : (isAlert ? AppColor.attentionStrong : AppColor.inkMuted),
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      selected: isSelected,
      showCheckmark: false,
      selectedColor: AppColor.ink,
      backgroundColor: isAlert ? AppColor.attentionTint : AppColor.surface,
      shape: const StadiumBorder(),
      side: BorderSide(
        color: Colors.transparent,
      ),
      onSelected: (_) {
        HapticFeedback.selectionClick();
        setState(() => _selectedFilter = label);
      },
    );
  }
}
