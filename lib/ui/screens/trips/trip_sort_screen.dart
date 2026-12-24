import '../../../services/vehicle/vehicle_classification_engine.dart';
import '../../../services/engine/evidence_review_service.dart';
import 'trip_save.dart';
import 'package:flutter/material.dart';
import '../../widgets/layout/keyboard_inset_padding.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../services/engine/trip_confidence_classifier.dart';
import '../../../services/tracking/road_snap_routing_service.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import 'trip_detail_screen.dart';
import 'widgets/native_route_map_view.dart';

/// Progress snapshot for a [TripSortSession].
class TripSortProgress {
  final int total;
  final int currentIndex;
  final int classifiedCount;
  final int skippedCount;

  const TripSortProgress({
    required this.total,
    required this.currentIndex,
    required this.classifiedCount,
    required this.skippedCount,
  });

  int get processedCount => currentIndex.clamp(0, total);
  int get remainingCount => (total - processedCount).clamp(0, total);
  bool get isComplete => remainingCount == 0;
  double get fraction =>
      total == 0 ? 1.0 : (processedCount / total).clamp(0.0, 1.0);
}

/// Immutable-style domain model tracking the active 1-tap sort queue.
class TripSortSession {
  final List<Trip> queue;
  final int currentIndex;
  final int classifiedCount;
  final int skippedCount;

  const TripSortSession({
    required this.queue,
    this.currentIndex = 0,
    this.classifiedCount = 0,
    this.skippedCount = 0,
  });

  factory TripSortSession.fromTrips(List<Trip> trips) {
    return TripSortSession(queue: List<Trip>.from(trips));
  }

  Trip? get currentTrip => currentIndex >= 0 && currentIndex < queue.length
      ? queue[currentIndex]
      : null;

  TripSortProgress get progress => TripSortProgress(
        total: queue.length,
        currentIndex: currentIndex,
        classifiedCount: classifiedCount,
        skippedCount: skippedCount,
      );

  bool get isComplete => currentTrip == null;

  TripSortSession replaceCurrentTrip(Trip updated) {
    if (currentTrip == null) return this;
    final nextQueue = List<Trip>.from(queue);
    nextQueue[currentIndex] = updated;
    return TripSortSession(
      queue: nextQueue,
      currentIndex: currentIndex,
      classifiedCount: classifiedCount,
      skippedCount: skippedCount,
    );
  }

  TripSortSession advanceClassified(Trip updated) {
    if (currentTrip == null) return this;
    final nextQueue = List<Trip>.from(queue);
    nextQueue[currentIndex] = updated;
    return TripSortSession(
      queue: nextQueue,
      currentIndex: currentIndex + 1,
      classifiedCount: classifiedCount + 1,
      skippedCount: skippedCount,
    );
  }

  TripSortSession advanceSkipped() {
    if (currentTrip == null) return this;
    return TripSortSession(
      queue: queue,
      currentIndex: currentIndex + 1,
      classifiedCount: classifiedCount,
      skippedCount: skippedCount + 1,
    );
  }
}

/// Pattern 2: Dedicated 1-tap "Sort drives" screen for Australian Tradies & ATO compliance.
class TripSortScreen extends StatefulWidget {
  final AppState appState;
  final List<Trip> trips;
  final String title;

  const TripSortScreen({
    super.key,
    required this.appState,
    required this.trips,
    this.title = 'Sort drives',
  });

  static Future<void> show(
    BuildContext context, {
    required AppState appState,
    required List<Trip> trips,
    String title = 'Sort drives',
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TripSortScreen(
          appState: appState,
          trips: trips,
          title: title,
        ),
      ),
    );
  }

  @override
  State<TripSortScreen> createState() => _TripSortScreenState();
}

class _TripSortScreenState extends State<TripSortScreen> {
  static const List<String> _businessPurposePresets = [
    'Client Visit',
    'Trade Supplies (Bunnings)',
    'Site-to-Site',
    'Bulky Tools',
  ];

  static const List<String> _personalPurposePresets = [
    'Personal Drive',
    'Home Commute',
    'Errands / Family',
  ];

  late TripSortSession _session;

  @override
  void initState() {
    super.initState();
    _session = TripSortSession.fromTrips(widget.trips);
  }

  Vehicle? _vehicleFor(Trip trip) {
    for (final v in widget.appState.vehicles) {
      if (v.id == trip.vehicleId) return v;
    }
    return widget.appState.primaryVehicle;
  }

  ClassifiedTripAssessment _assess(Trip trip, Vehicle? vehicle) {
    return TripConfidenceClassifier.assess(
      trip,
      context: TripClassificationContext(
        userProfile: widget.appState.userProfile,
        vehicle: vehicle,
        jobSites: widget.appState.jobSites,
        expenses: widget.appState.expenses,
        isVehicleBluetoothMatched:
            trip.review['vehicleBluetoothMatched'] == true ||
                trip.evidenceSource == 'native_bluetooth_auto',
      ),
    );
  }

  int _linkedReceiptCount(Trip trip) {
    final ids = <String>{...trip.linkedExpenseIds};
    for (final expense in widget.appState.expenses) {
      if (!expense.isDeleted && expense.linkedTripId == trip.id) {
        ids.add(expense.id);
      }
    }
    return ids.length;
  }

  Future<void> _classifyAndAdvance(
    Trip trip, {
    required TripClassification classification,
    String? purposeOverride,
  }) async {
    HapticFeedback.lightImpact();
    final existingPurpose = trip.purpose.trim();
    final resolvedPurpose = (purposeOverride ?? existingPurpose).trim();
    if (classification == TripClassification.business &&
        !EvidenceReviewService.hasMeaningfulBusinessPurpose(resolvedPurpose)) {
      if (purposeOverride == null) {
        await _openPurposeSheet(trip,
            classification: classification, classifyOnPick: true);
      }
      return;
    }
    final finalPurpose =
        resolvedPurpose.isEmpty ? 'Personal Drive' : resolvedPurpose;
    final updated = trip.copyWith(
      classification: classification,
      purpose: finalPurpose,
    );
    if (!await saveTripFromUi(context, widget.appState, updated) || !mounted) {
      return;
    }
    setState(() {
      _session = _session.advanceClassified(updated);
    });
  }

  void _skipCurrent() {
    HapticFeedback.selectionClick();
    setState(() {
      _session = _session.advanceSkipped();
    });
  }

  Future<void> _openPurposeSheet(
    Trip trip, {
    required TripClassification classification,
    required bool classifyOnPick,
  }) async {
    final isBusiness = classification == TripClassification.business;
    final presets =
        isBusiness ? _businessPurposePresets : _personalPurposePresets;
    final selected = await AppBottomSheet.show<String>(
      context,
      builder: (ctx) => _PurposePickerSheet(
        title: isBusiness ? 'Business purpose' : 'Personal note',
        subtitle: isBusiness
            ? 'Choose a work purpose or describe why you drove.'
            : 'Add an optional note for this private drive.',
        presets: presets,
        initialValue: trip.purpose,
      ),
    );
    if (!mounted || selected == null) return;

    if (classifyOnPick) {
      _classifyAndAdvance(
        trip,
        classification: classification,
        purposeOverride: selected,
      );
    } else {
      final updated = trip.copyWith(purpose: selected);
      if (!await saveTripFromUi(context, widget.appState, updated) ||
          !mounted) {
        return;
      }
      setState(() {
        _session = _session.replaceCurrentTrip(updated);
      });
    }
  }

  Future<void> _openDetails(Trip trip) async {
    await TripDetailScreen.show(
      context,
      trip: trip,
      appState: widget.appState,
    );
    if (!mounted) return;
    final refreshed =
        widget.appState.trips.where((t) => t.id == trip.id).firstOrNull;
    if (refreshed == null) return;

    setState(() {
      if (refreshed.isDeleted ||
          (trip.classification == TripClassification.unclassified &&
              refreshed.classification != TripClassification.unclassified)) {
        _session = _session.advanceClassified(refreshed);
      } else {
        _session = _session.replaceCurrentTrip(refreshed);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress = _session.progress;
    final trip = _session.currentTrip;

    return Scaffold(
      backgroundColor: AppColor.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _TopSortBar(
              title: widget.title,
              remainingCount: progress.remainingCount,
              fraction: progress.fraction,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: trip == null
                  ? _SortCompleteState(
                      classifiedCount: progress.classifiedCount,
                      skippedCount: progress.skippedCount,
                      totalCount: progress.total,
                      onDone: () => Navigator.of(context).pop(),
                    )
                  : _buildTripCardBody(context, trip),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripCardBody(BuildContext context, Trip trip) {
    final vehicle = _vehicleFor(trip);
    final assessment = _assess(trip, vehicle);
    final receiptCount = _linkedReceiptCount(trip);
    final taxMethod = vehicle?.taxMethod ?? trip.taxMethod;

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(S.lg, S.md, S.lg, S.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HeroMetricStrip(
                  trip: trip,
                  taxMethod: taxMethod,
                  centsPerKmRate: widget.appState.activeTaxRule.centsPerKmRate,
                  canIllustrate:
                      VehicleClassificationEngine.canIllustrateCarMethods(
                          vehicle),
                ),
                const SizedBox(height: S.md),
                Expanded(
                  child: _SortMapCard(
                    trip: trip,
                    assessment: assessment,
                    onApplySuggestion: () {
                      final isPersonal = assessment.suggestedPurpose ==
                              'Personal' ||
                          assessment.suggestedPurpose.startsWith('Personal (');
                      _classifyAndAdvance(
                        trip,
                        classification: isPersonal
                            ? TripClassification.personal
                            : TripClassification.business,
                        purposeOverride: assessment.suggestedPurpose.isNotEmpty
                            ? assessment.suggestedPurpose
                            : null,
                      );
                    },
                  ),
                ),
                const SizedBox(height: S.md),
                _EndpointsCard(trip: trip),
                const SizedBox(height: S.sm),
                _ContextChipsRow(
                  vehicleName: vehicle?.displayName ?? 'Vehicle',
                  receiptCount: receiptCount,
                  purpose: trip.purpose,
                  onTapNote: () => _openPurposeSheet(
                    trip,
                    classification:
                        trip.classification == TripClassification.personal
                            ? TripClassification.personal
                            : TripClassification.business,
                    classifyOnPick: false,
                  ),
                ),
              ],
            ),
          ),
        ),
        _BottomDecisionBar(
          onTapPersonal: () => _classifyAndAdvance(
            trip,
            classification: TripClassification.personal,
          ),
          onLongPressPersonal: () => _openPurposeSheet(
            trip,
            classification: TripClassification.personal,
            classifyOnPick: true,
          ),
          onTapBusiness: () => _classifyAndAdvance(
            trip,
            classification: TripClassification.business,
          ),
          onLongPressBusiness: () => _openPurposeSheet(
            trip,
            classification: TripClassification.business,
            classifyOnPick: true,
          ),
          onSkip: _skipCurrent,
          onOpenDetails: () => _openDetails(trip),
        ),
      ],
    );
  }
}

class _TopSortBar extends StatelessWidget {
  final String title;
  final int remainingCount;
  final double fraction;
  final VoidCallback onBack;

  const _TopSortBar({
    required this.title,
    required this.remainingCount,
    required this.fraction,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final counterText =
        remainingCount == 1 ? '1 drive left' : '$remainingCount drives left';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.sm, vertical: S.sm),
          child: Row(
            children: [
              IconButton(
                onPressed: onBack,
                tooltip: 'Back',
                icon: const Icon(
                  LucideIcons.chevronLeft,
                  color: AppColor.ink,
                  size: 22,
                ),
              ),
              Expanded(
                child: Text(
                  title,
                  style: AppType.cardTitle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: S.md,
                  vertical: S.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: AppColor.surfaceNavy,
                  borderRadius: R.cardR,
                ),
                child: Text(
                  counterText,
                  style: AppType.eyebrow.copyWith(
                    color: AppColor.onNavy,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const SizedBox(width: S.sm),
            ],
          ),
        ),
        LinearProgressIndicator(
          value: fraction,
          semanticsLabel: counterText,
          minHeight: 5,
          backgroundColor: AppColor.surfaceSunken,
          valueColor: const AlwaysStoppedAnimation<Color>(AppColor.brand),
        ),
      ],
    );
  }
}

class _HeroMetricStrip extends StatelessWidget {
  final Trip trip;
  final TaxMethod taxMethod;
  final double centsPerKmRate;
  final bool canIllustrate;

  const _HeroMetricStrip({
    required this.trip,
    required this.taxMethod,
    required this.centsPerKmRate,
    required this.canIllustrate,
  });

  String _datePillLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(target).inDays;

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final shortDate = '${months[dt.month - 1]} ${dt.day}';

    if (diffDays == 0) return 'TODAY · $shortDate';
    if (diffDays == 1) return 'YESTERDAY · $shortDate';
    return 'DATE · $shortDate';
  }

  @override
  Widget build(BuildContext context) {
    final isCpk = canIllustrate && taxMethod == TaxMethod.centsPerKm;
    final potentialAud = trip.distanceKm * centsPerKmRate;
    final rightPrimary = isCpk
        ? Formatters.currency(potentialAud)
        : (!canIllustrate
            ? 'RECORDS'
            : (taxMethod == TaxMethod.logbook ? 'LOGBOOK' : 'ACTUALS'));
    final rightLabel = !canIllustrate
        ? 'TRIP'
        : isCpk
            ? 'POTENTIAL'
            : 'EST. SHARE';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.lg, vertical: S.md),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Formatters.distance(trip.distanceKm),
                  style: AppType.metricSmall,
                ),
                Text(
                  'DISTANCE',
                  style: AppType.eyebrow.copyWith(
                    color: AppColor.inkSubtle,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: S.md,
              vertical: S.xs + 2,
            ),
            decoration: BoxDecoration(
              color: AppColor.surfaceMuted,
              borderRadius: R.chipR,
              border: Border.all(color: AppColor.hairline),
            ),
            child: Text(
              _datePillLabel(trip.date),
              style: AppType.eyebrow.copyWith(
                color: AppColor.ink,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  rightPrimary,
                  style: AppType.metricSmall.copyWith(
                    color: isCpk ? AppColor.positiveStrong : AppColor.ink,
                  ),
                ),
                Text(
                  rightLabel,
                  style: AppType.eyebrow.copyWith(
                    color: isCpk ? AppColor.positive : AppColor.inkSubtle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SortMapCard extends StatelessWidget {
  final Trip trip;
  final ClassifiedTripAssessment assessment;
  final VoidCallback onApplySuggestion;

  const _SortMapCard({
    required this.trip,
    required this.assessment,
    required this.onApplySuggestion,
  });

  List<LatLng> _decodeLine() {
    final encoded = trip.routePolyline ?? '';
    final points = <LatLng>[];
    for (final pt in RoadSnapRoutingService.decodePolyline(encoded)) {
      final loc = _validPoint(pt.lat, pt.lng);
      if (loc != null) points.add(loc);
    }
    return points.length >= 2 && points.any((p) => p != points.first)
        ? points
        : const [];
  }

  static LatLng? _validPoint(double? lat, double? lng) {
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 85 ||
        lng.abs() > 180 ||
        (lat == 0 && lng == 0)) {
      return null;
    }
    return LatLng(lat, lng);
  }

  @override
  Widget build(BuildContext context) {
    final line = _decodeLine();
    final origin = _validPoint(trip.startLat, trip.startLng);
    final destination = _validPoint(trip.endLat, trip.endLng);
    final points = line.length >= 2
        ? line
        : [
            if (origin != null) origin,
            if (destination != null) destination,
          ];
    final first = line.length >= 2 ? points.first : origin;
    final last = line.length >= 2 ? points.last : destination;

    final isPersonalSuggestion = assessment.suggestedPurpose == 'Personal' ||
        assessment.suggestedPurpose.startsWith('Personal (');
    final hasSuggestion =
        assessment.isHighConfidence || assessment.suggestedPurpose.isNotEmpty;
    final pillLabel = isPersonalSuggestion
        ? 'Looks personal'
        : assessment.suggestedPurpose.isNotEmpty
            ? 'Looks like ${assessment.suggestedPurpose}'
            : 'Looks like business';

    return ClipRRect(
      borderRadius: R.cardR,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColor.surfaceMuted,
          borderRadius: R.cardR,
          border: Border.all(color: AppColor.hairline),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (points.isNotEmpty)
              NativeRouteMapView(
                points: line,
                start: first,
                end: last,
                compact: false,
                cameraPadding: const EdgeInsets.fromLTRB(44, 36, 44, 68),
              )
            else
              Stack(
                fit: StackFit.expand,
                children: [
                  const CustomPaint(painter: MapGridPainter()),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.md,
                        vertical: S.sm,
                      ),
                      decoration: BoxDecoration(
                        color: AppColor.surface.withValues(alpha: 0.92),
                        borderRadius: R.chipR,
                        border: Border.all(color: AppColor.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.mapPin,
                            size: 14,
                            color: AppColor.inkSubtle,
                          ),
                          const SizedBox(width: S.xs + 2),
                          Text(
                            'No GPS route recorded',
                            style: AppType.navLabel.copyWith(
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            if (hasSuggestion)
              Positioned(
                left: S.md,
                bottom: S.md,
                right: S.md,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Material(
                    color: AppColor.surface,
                    elevation: 2,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: onApplySuggestion,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.md,
                          vertical: S.sm,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isPersonalSuggestion
                                ? AppColor.line
                                : AppColor.brandTintStrong,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.sparkles,
                              size: 14,
                              color: isPersonalSuggestion
                                  ? AppColor.inkSubtle
                                  : AppColor.brand,
                            ),
                            const SizedBox(width: S.xs + 2),
                            Flexible(
                              child: Text(
                                pillLabel,
                                style: AppType.eyebrow.copyWith(
                                  color: AppColor.ink,
                                  letterSpacing: 0.1,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: S.sm),
                            Text(
                              '· Apply',
                              style: AppType.eyebrow.copyWith(
                                color: isPersonalSuggestion
                                    ? AppColor.inkSubtle
                                    : AppColor.brand,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EndpointsCard extends StatelessWidget {
  final Trip trip;

  const _EndpointsCard({required this.trip});

  String _formatTime(DateTime? dt) {
    if (dt == null) return '—';
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    return '$hour:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final origin = (trip.originAddress?.trim().isNotEmpty ?? false)
        ? trip.originAddress!.trim()
        : 'Start location';
    final destination = (trip.destinationAddress?.trim().isNotEmpty ?? false)
        ? trip.destinationAddress!.trim()
        : 'Destination';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.lg, vertical: S.md),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        children: [
          _EndpointRow(
            dotColor: AppColor.positiveStrong,
            time: _formatTime(trip.date),
            address: origin,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 2, bottom: 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 1.5,
                height: 12,
                color: AppColor.line,
              ),
            ),
          ),
          _EndpointRow(
            dotColor: AppColor.brand,
            time: _formatTime(trip.stoppedAt),
            address: destination,
          ),
        ],
      ),
    );
  }
}

class _EndpointRow extends StatelessWidget {
  final Color dotColor;
  final String time;
  final String address;

  const _EndpointRow({
    required this.dotColor,
    required this.time,
    required this.address,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: S.md),
        SizedBox(
          width: 64,
          child: Text(
            time,
            style: AppType.eyebrow.copyWith(
              color: AppColor.inkSubtle,
              fontFeatures: AppType.tabular,
            ),
          ),
        ),
        Expanded(
          child: Text(
            address,
            style: AppType.secondary.copyWith(
              color: AppColor.ink,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _ContextChipsRow extends StatelessWidget {
  final String vehicleName;
  final int receiptCount;
  final String purpose;
  final VoidCallback onTapNote;

  const _ContextChipsRow({
    required this.vehicleName,
    required this.receiptCount,
    required this.purpose,
    required this.onTapNote,
  });

  @override
  Widget build(BuildContext context) {
    final costsLabel = receiptCount > 0 ? '$receiptCount linked' : 'None';
    final noteLabel = purpose.trim().isNotEmpty ? purpose.trim() : 'Add';

    return Row(
      children: [
        Expanded(
          child: _ContextChip(
            icon: LucideIcons.car,
            label: 'Vehicle',
            value: vehicleName,
          ),
        ),
        const SizedBox(width: S.sm),
        Expanded(
          child: _ContextChip(
            icon: LucideIcons.receipt,
            label: 'Costs',
            value: costsLabel,
          ),
        ),
        const SizedBox(width: S.sm),
        Expanded(
          child: _ContextChip(
            icon: LucideIcons.stickyNote,
            label: 'Note',
            value: noteLabel,
            onTap: onTapNote,
          ),
        ),
      ],
    );
  }
}

class _ContextChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  const _ContextChip({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.sm),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.controlR,
        border: Border.all(
          color: onTap != null ? AppColor.line : AppColor.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: AppColor.inkSubtle),
              const SizedBox(width: S.xs),
              Text(
                label,
                style: AppType.eyebrow.copyWith(
                  color: AppColor.inkSubtle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppType.navLabel.copyWith(
              color: onTap != null && value == 'Add'
                  ? AppColor.brand
                  : AppColor.ink,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: R.controlR,
      child: child,
    );
  }
}

class _BottomDecisionBar extends StatelessWidget {
  final VoidCallback onTapPersonal;
  final VoidCallback onLongPressPersonal;
  final VoidCallback onTapBusiness;
  final VoidCallback onLongPressBusiness;
  final VoidCallback onSkip;
  final VoidCallback onOpenDetails;

  const _BottomDecisionBar({
    required this.onTapPersonal,
    required this.onLongPressPersonal,
    required this.onTapBusiness,
    required this.onLongPressBusiness,
    required this.onSkip,
    required this.onOpenDetails,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(S.lg, S.sm, S.lg, S.md),
      decoration: const BoxDecoration(
        color: AppColor.surface,
        border: Border(top: BorderSide(color: AppColor.hairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _DecisionTile(
                  title: 'Personal',
                  subtitle: 'Tap · Hold for purpose',
                  backgroundColor: AppColor.surfaceMuted,
                  borderColor: AppColor.line,
                  titleColor: AppColor.inkSubtle,
                  subtitleColor: AppColor.inkSubtle,
                  onTap: onTapPersonal,
                  onLongPress: onLongPressPersonal,
                ),
              ),
              const SizedBox(width: S.md),
              Expanded(
                child: _DecisionTile(
                  title: 'Business',
                  subtitle: 'Tap · Hold for purpose',
                  backgroundColor: AppColor.brandTint,
                  borderColor: AppColor.brandTintStrong,
                  titleColor: AppColor.brand,
                  subtitleColor: AppColor.brand,
                  onTap: onTapBusiness,
                  onLongPress: onLongPressBusiness,
                ),
              ),
            ],
          ),
          const SizedBox(height: S.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: onSkip,
                child: Text(
                  'Skip for now',
                  style: AppType.secondary.copyWith(
                    color: AppColor.inkSubtle,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: onOpenDetails,
                child: Text(
                  'Other / Details',
                  style: AppType.secondary.copyWith(
                    color: AppColor.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DecisionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color backgroundColor;
  final Color borderColor;
  final Color titleColor;
  final Color subtitleColor;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _DecisionTile({
    required this.title,
    required this.subtitle,
    required this.backgroundColor,
    required this.borderColor,
    required this.titleColor,
    required this.subtitleColor,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Material(
        color: backgroundColor,
        borderRadius: R.cardR,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: R.cardR,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: S.md,
              vertical: S.md,
            ),
            decoration: BoxDecoration(
              borderRadius: R.cardR,
              border: Border.all(color: borderColor),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppType.bodyStrong.copyWith(color: titleColor),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppType.eyebrow.copyWith(
                    color: subtitleColor.withValues(alpha: 0.85),
                    letterSpacing: 0.1,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PurposePickerSheet extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<String> presets;
  final String initialValue;

  const _PurposePickerSheet({
    required this.title,
    required this.subtitle,
    required this.presets,
    required this.initialValue,
  });

  @override
  State<_PurposePickerSheet> createState() => _PurposePickerSheetState();
}

class _PurposePickerSheetState extends State<_PurposePickerSheet> {
  late final TextEditingController _controller;
  bool _showCustomField = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColor.surface,
      borderRadius: R.sheetTopR,
      clipBehavior: Clip.antiAlias,
      child: KeyboardInsetPadding(
        basePadding: const EdgeInsets.fromLTRB(S.xl, S.lg, S.xl, S.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColor.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: S.lg),
            Text(widget.title, style: AppType.section),
            const SizedBox(height: S.xs),
            Text(widget.subtitle, style: AppType.secondary),
            const SizedBox(height: S.lg),
            for (final preset in widget.presets) ...[
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: S.md),
                shape: RoundedRectangleBorder(
                  borderRadius: R.controlR,
                  side: const BorderSide(color: AppColor.hairline),
                ),
                title: Text(preset, style: AppType.bodyStrong),
                trailing: const Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: AppColor.inkSubtle,
                ),
                onTap: () => Navigator.of(context).pop(preset),
              ),
              const SizedBox(height: S.sm),
            ],
            if (!_showCustomField)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: S.md),
                shape: RoundedRectangleBorder(
                  borderRadius: R.controlR,
                  side: const BorderSide(color: AppColor.brandTintStrong),
                ),
                tileColor: AppColor.brandTint,
                title: Text(
                  'Custom...',
                  style: AppType.bodyStrong.copyWith(color: AppColor.brand),
                ),
                trailing: const Icon(
                  LucideIcons.pencil,
                  size: 16,
                  color: AppColor.brand,
                ),
                onTap: () => setState(() => _showCustomField = true),
              )
            else ...[
              TextField(
                controller: _controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Enter trip purpose...',
                  border: OutlineInputBorder(borderRadius: R.controlR),
                ),
                onSubmitted: (value) {
                  final trimmed = value.trim();
                  if (trimmed.isNotEmpty) Navigator.of(context).pop(trimmed);
                },
              ),
              const SizedBox(height: S.md),
              FilledButton(
                onPressed: () {
                  final trimmed = _controller.text.trim();
                  if (trimmed.isNotEmpty) Navigator.of(context).pop(trimmed);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.brand,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: R.controlR),
                ),
                child: const Text('Save purpose'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SortCompleteState extends StatelessWidget {
  final int classifiedCount;
  final int skippedCount;
  final int totalCount;
  final VoidCallback onDone;

  const _SortCompleteState({
    required this.classifiedCount,
    required this.skippedCount,
    required this.totalCount,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final summary = totalCount == 0
        ? 'No drives waiting to be sorted.'
        : '$classifiedCount classified · $skippedCount skipped';

    return Padding(
      padding: const EdgeInsets.all(S.xxl),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: AppColor.positiveTint,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.check,
                color: AppColor.positiveStrong,
                size: 30,
              ),
            ),
            const SizedBox(height: S.lg),
            const Text('All caught up', style: AppType.titleSmall),
            const SizedBox(height: S.sm),
            Text(
              summary,
              style: AppType.secondary,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: S.xxl),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onDone,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.brand,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: R.controlR),
                ),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
