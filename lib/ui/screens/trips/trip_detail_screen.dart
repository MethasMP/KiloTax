import '../../widgets/vertical_timeline_entry.dart';
import '../../widgets/adaptive_row.dart';
import '../../widgets/app_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/trip_commute_helper.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../state/app_state.dart';
import '../../../services/engine/bulky_tools_suggestion_engine.dart';
import '../../../services/engine/evidence_review_service.dart';
import 'trip_quick_resolve_sheet.dart';
import '../workflow/workflow_trip_editor.dart';
import 'widgets/bulky_tools_badge.dart';
import 'widgets/bulky_tools_toggle_chip.dart';
import 'widgets/trade_gear_registration_sheet.dart';
import 'widgets/trip_evidence_graph_capsule.dart';
import 'widgets/trip_route_preview_widget.dart';
import 'widgets/trip_route_razor_sheet.dart';
import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';

/// Screen: Trip Detail
/// High-signal, minimalist audit card designed for Australian sole traders & tradies.
/// Eliminates cognitive clutter, verbose addresses, and repetitive "Verified" status lists.
class TripDetailScreen extends StatefulWidget {
  final Trip trip;
  final AppState appState;

  const TripDetailScreen({
    super.key,
    required this.trip,
    required this.appState,
  });

  static Future<void> show(BuildContext context,
      {required Trip trip, required AppState appState}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TripDetailScreen(trip: trip, appState: appState),
      ),
    );
  }

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  late Trip _localTrip;
  late final bool _isOriginHome;
  late final bool _isDestinationHome;

  @override
  void initState() {
    super.initState();
    _localTrip = widget.trip;
    final profile = widget.appState.userProfile;
    _isOriginHome = isHomeCommute(
      profile,
      widget.trip.startLat,
      widget.trip.startLng,
      address: widget.trip.originAddress,
    );
    _isDestinationHome = isHomeCommute(
      profile,
      widget.trip.endLat,
      widget.trip.endLng,
      address: widget.trip.destinationAddress,
    );
  }

  bool get _isHomeCommute => _isOriginHome || _isDestinationHome;

  Trip get _currentTrip {
    try {
      return widget.appState.trips.firstWhere(
        (t) => t.id == _localTrip.id,
        orElse: () => _localTrip,
      );
    } catch (_) {
      return _localTrip;
    }
  }

  Future<void> _toggleBulkyTools(bool enabled) async {
    if (enabled && _isHomeCommute) {
      final primary = widget.appState.primaryVehicle;
      if (primary?.tradeToolsRegisteredAt == null) {
        final registered = await TradeGearRegistrationSheet.show(
          context,
          appState: widget.appState,
        );
        if (registered != true) {
          return;
        }
      }
    }

    if (!mounted) return;
    if (enabled &&
        (!_currentTrip.isBusiness ||
            !EvidenceReviewService.hasMeaningfulBusinessPurpose(
                _currentTrip.purpose))) {
      await WorkflowTripEditor.show(context,
          appState: widget.appState,
          trip: _currentTrip,
          initialClassification:
              _currentTrip.isMixed ? null : TripClassification.business);
      if (mounted) setState(() {});
      return;
    }
    _applyBulkyToolsUpdate(enabled);
  }

  void _updateClassification(TripClassification classification) {
    HapticFeedback.selectionClick();
    final current = _currentTrip;
    if (current.review.isNotEmpty ||
        (classification == TripClassification.business &&
            !EvidenceReviewService.hasMeaningfulBusinessPurpose(
                current.purpose))) {
      WorkflowTripEditor.show(context,
              appState: widget.appState,
              trip: current,
              initialClassification: classification)
          .then((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    if (current.classification == classification) return;

    String newPurpose = current.purpose;
    if (classification == TripClassification.personal) {
      if (newPurpose.contains('Bulky Tools')) {
        newPurpose = newPurpose
            .replaceAll(' (Bulky Tools Carried)', '')
            .replaceAll('Bulky Tools Carried', '')
            .replaceAll('Bulky Tools', '')
            .trim();
      }
      if (newPurpose.isEmpty ||
          newPurpose == '?' ||
          newPurpose == 'Work Site' ||
          newPurpose == 'Client / Job') {
        newPurpose = 'Personal Drive';
      }
    }

    final updated = current.copyWith(
      classification: classification,
      purpose: newPurpose,
    );
    setState(() {
      _localTrip = updated;
    });
    widget.appState.updateTrip(updated);
  }

  void _applyBulkyToolsUpdate(bool qualifies) {
    HapticFeedback.mediumImpact();
    final current = _currentTrip;
    String newPurpose;
    if (qualifies) {
      if (!current.purpose.contains('Bulky Tools')) {
        newPurpose = (current.purpose.isEmpty || current.purpose == '?')
            ? 'Work Site (Bulky Tools Carried)'
            : '${current.purpose} (Bulky Tools Carried)';
      } else {
        newPurpose = current.purpose;
      }
    } else {
      newPurpose = current.purpose
          .replaceAll(' (Bulky Tools Carried)', '')
          .replaceAll('Bulky Tools Carried', '')
          .replaceAll('Bulky Tools', '')
          .trim();
      if (newPurpose.isEmpty) newPurpose = 'Work Site';
    }

    final updated = current.copyWith(
      purpose: newPurpose,
      classification: qualifies
          ? TripClassification.business
          : (_isHomeCommute
              ? TripClassification.personal
              : current.classification),
    );
    setState(() {
      _localTrip = updated;
    });
    widget.appState.updateTrip(updated);

    AppToast.show(
      context,
      qualifies ? 'Bulky Tools claimed' : 'Bulky Tools removed',
      isError: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) => _buildTripDetail(context),
    );
  }

  Widget _buildTripDetail(BuildContext context) {
    final trip = _currentTrip;
    final appState = widget.appState;
    final bulkySuggestion = BulkyToolsSuggestionEngine.evaluate(trip);
    final isBulkyToolsActive = trip.purpose.contains('Bulky Tools');
    final isBusiness = trip.classification == TripClassification.business;
    final isPersonal = trip.classification == TripClassification.personal;

    final vehicle =
        appState.vehicles.where((v) => v.id == trip.vehicleId).firstOrNull;
    final vehicleName = vehicle?.displayName.trim().isNotEmpty == true
        ? vehicle!.displayName
        : 'Vehicle not set';

    final origin = (trip.originAddress?.trim().isNotEmpty ?? false)
        ? trip.originAddress!
        : 'Start not recorded';
    final destination = (trip.destinationAddress?.trim().isNotEmpty ?? false)
        ? trip.destinationAddress!
        : 'Destination not recorded';
    final hasPurpose =
        trip.purpose.trim().isNotEmpty && trip.purpose.trim() != '?';

    final originParts = origin.split(',');
    final originTitle = originParts.first.trim();
    final originSub =
        originParts.length > 1 ? originParts.sublist(1).join(',').trim() : null;

    final destParts = destination.split(',');
    final destTitle = destParts.first.trim();
    final destSub =
        destParts.length > 1 ? destParts.sublist(1).join(',').trim() : null;

    final rate = appState.taxRuleService.getRateForDate(trip.date);
    final method = vehicle?.taxMethod ?? trip.taxMethod;

    final claimAmount = trip.businessDistanceKm * rate;
    return Scaffold(
      bottomNavigationBar: Material(
        color: AppColor.surface,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColor.hairline)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            child: LayoutBuilder(builder: (context, constraints) {
              final budget =
                  ViewportBudget.fromConstraints(context, constraints);
              final edit = FilledButton.icon(
                onPressed: () => _openQuickResolve(trip, appState),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.brand,
                  foregroundColor: AppColor.onNavy,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(LucideIcons.pencil, size: 16),
                label: const Text('Edit'),
              );
              final choices = Row(children: [
                Expanded(
                    child: _classificationButton(TripClassification.business,
                        'Business', isBusiness && !trip.isMixed)),
                const SizedBox(width: S.sm),
                Expanded(
                    child: _classificationButton(
                        TripClassification.personal, 'Personal', isPersonal)),
              ]);
              if (budget.maxWidth / budget.bodyScale < 336) {
                return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [choices, const SizedBox(height: S.sm), edit]);
              }
              return Row(children: [
                Expanded(flex: 5, child: choices),
                const SizedBox(width: S.sm),
                Expanded(flex: 2, child: edit)
              ]);
            }),
          ),
        ),
      ),
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        backgroundColor: AppColor.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: AppColor.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Trip detail',
          style: AppType.section.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeroMetricStrip(
              vehicleName: vehicleName,
              method: method,
              trip: trip,
              claimAmount: claimAmount,
            ),
            const SizedBox(height: 14),
            _buildRouteCard(
              trip: trip,
              originTitle: originTitle,
              originSub: originSub,
              destTitle: destTitle,
              destSub: destSub,
            ),
            const SizedBox(height: 12),
            if (!isPersonal) ...[
              _buildPurposeAndEvidenceCard(
                context: context,
                trip: trip,
                appState: appState,
                hasPurpose: hasPurpose,
                isBulkyToolsActive: isBulkyToolsActive,
                bulkySuggestion: bulkySuggestion,
              ),
            ],
            if (trip.linkedExpenseIds.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildEvidenceGraphCapsule(trip, appState),
            ],
            const SizedBox(height: 12),
            ExpansionTile(
              leading: const Icon(LucideIcons.clipboardList, size: 20),
              title: const Text('Trip record', style: AppType.cardTitle),
              children: [
                _buildRecord(
                  method: method,
                  trip: trip,
                  appState: appState,
                  vehicleName: vehicleName,
                ),
              ],
            ),
            ExpansionTile(
              leading: const Icon(LucideIcons.sliders, size: 20),
              title: const Text('More trip actions', style: AppType.cardTitle),
              childrenPadding: const EdgeInsets.only(bottom: S.sm),
              children: [_buildSecondaryActions(context, trip, appState)],
            ),
            Center(
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openQuickResolve(Trip trip, AppState appState) {
    TripQuickResolveSheet.show(
      context,
      trip: trip,
      appState: appState,
      onTripResolved: (resolved) {
        setState(() {
          _localTrip = resolved;
        });
      },
    );
  }

  Widget _buildHeroMetricStrip({
    required String vehicleName,
    required Trip trip,
    required TaxMethod method,
    required double claimAmount,
  }) {
    Widget metric(String label, String value, {bool accent = false}) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: AppType.secondary.copyWith(color: AppColor.onNavyMuted)),
          const SizedBox(height: S.xs),
          Text(value,
              style: AppType.title.copyWith(
                  color: accent ? AppColor.positiveTintStrong : AppColor.onNavy,
                  fontFeatures: AppType.tabular)),
        ]);
    final estimate =
        method == TaxMethod.centsPerKm && trip.businessDistanceKm > 0;
    return Container(
        decoration:
            BoxDecoration(color: AppColor.surfaceNavy, borderRadius: R.cardR),
        padding: const EdgeInsets.all(S.lg),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(LucideIcons.car,
                size: 18, color: AppColor.brandTintStrong),
            const SizedBox(width: S.sm),
            Expanded(
                child: Text(vehicleName,
                    style: AppType.secondary.copyWith(color: AppColor.onNavy)))
          ]),
          const Divider(height: S.xxl, color: AppColor.navyLine),
          Wrap(
              spacing: S.lg,
              runSpacing: S.md,
              alignment: WrapAlignment.spaceBetween,
              children: [
                metric('Distance', Formatters.distance(trip.distanceKm)),
                if (estimate)
                  metric('Est. deduction', Formatters.currency(claimAmount),
                      accent: true)
                else if (trip.isBusiness)
                  metric(
                      'Method',
                      method == TaxMethod.logbook
                          ? 'Logbook'
                          : 'Actual expenses')
                else
                  metric(
                      'Trip use',
                      trip.classification == TripClassification.personal
                          ? 'Private'
                          : 'Unclassified'),
              ]),
          if (trip.isMixed) ...[
            const SizedBox(height: S.md),
            Text(
                'Mixed use · ${Formatters.distance(trip.businessDistanceKm)} work · ${Formatters.distance(trip.distanceKm - trip.businessDistanceKm)} private',
                style: AppType.secondary.copyWith(color: AppColor.onNavyMuted))
          ],
        ]));
  }

  String _duration(Duration duration) {
    if (duration.inMinutes == 0) return '<1 min';
    if (duration.inHours == 0) return '${duration.inMinutes} min';
    return '${duration.inHours} h ${duration.inMinutes.remainder(60)} min';
  }

  Widget _buildRouteCard({
    required Trip trip,
    required String originTitle,
    required String? originSub,
    required String destTitle,
    required String? destSub,
  }) {
    return Material(
      color: AppColor.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(R.card)),
        side: BorderSide(color: AppColor.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(S.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: S.sm,
                runSpacing: S.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Route timeline', style: AppType.cardTitle),
                  if (trip.recordedEndDate case final end?
                      when end.isAfter(trip.date))
                    Text(_duration(end.difference(trip.date)),
                        style: AppType.secondary),
                ]),
            const SizedBox(height: S.md),
            VerticalTimelineEntry(
              key: const ValueKey('trip-route-start'),
              connectAbove: false,
              connectBelow: true,
              markerColor: AppColor.positiveStrong,
              markerOffset: 8,
              child: Padding(
                padding: const EdgeInsets.only(bottom: S.lg),
                child: _tripStop(
                  'From',
                  originTitle,
                  originSub,
                  Formatters.dateTime(trip.date),
                ),
              ),
            ),
            VerticalTimelineEntry(
              key: const ValueKey('trip-route-end'),
              connectAbove: true,
              connectBelow: false,
              markerColor: AppColor.brand,
              markerOffset: 8,
              child: _tripStop(
                'To',
                destTitle,
                destSub,
                switch (trip.recordedEndDate) {
                  final end? => Formatters.dateTime(end),
                  null => null,
                },
              ),
            ),
            const SizedBox(height: S.sm),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading:
                  const Icon(LucideIcons.map, size: 18, color: AppColor.brand),
              title: const Text('Show route map', style: AppType.bodyStrong),
              children: [
                TripRoutePreviewWidget(
                  trip: trip,
                  routePolyline: trip.routePolyline,
                  isEstimated:
                      trip.evidenceSource == 'manual_route_reconstructed',
                  origin: originTitle,
                  destination: destTitle,
                  distanceKm: trip.distanceKm,
                  detectedPoi: trip.detectedPoi,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecord(
      {required Trip trip,
      required AppState appState,
      required String vehicleName,
      required TaxMethod method}) {
    final rate = appState.taxRuleService.getRateCentsForDate(trip.date);
    final methodName = switch (method) {
      TaxMethod.centsPerKm => '$rate¢/km',
      TaxMethod.logbook => 'Logbook',
      TaxMethod.actualExpenses => 'Actual expenses',
    };
    final hasOdo = trip.startOdometer != 0 || trip.endOdometer != 0;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.lg),
        child: Column(children: [
          _recordRow('Vehicle', vehicleName),
          _recordRow('Tax Method', methodName),
          if (hasOdo || method == TaxMethod.logbook)
            _recordRow(
                'Odometer',
                hasOdo
                    ? '${trip.startOdometer.toStringAsFixed(1)} → ${trip.endOdometer.toStringAsFixed(1)} km'
                    : 'Not recorded'),
          _recordRow(
              'Notes / Job',
              trip.jobReference?.trim().isNotEmpty == true
                  ? trip.jobReference!
                  : 'No note added'),
          if (_matchesVerifiedPoi(trip, appState)) _buildVerifiedPoiBadge(),
        ]));
  }

  Widget _recordRow(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: S.sm),
      child: AdaptiveRow(children: [
        Expanded(flex: 2, child: Text(label, style: AppType.secondary)),
        Expanded(flex: 3, child: Text(value, style: AppType.bodyStrong)),
      ]));

  bool _matchesVerifiedPoi(Trip trip, AppState appState) {
    if (trip.jobReference?.isNotEmpty != true) return false;
    final ref = trip.jobReference!.trim().toLowerCase();
    return appState.jobSites.any((site) =>
        site.name.toLowerCase() == ref ||
        site.clientName.toLowerCase() == ref ||
        (site.projectCode != null && site.projectCode!.toLowerCase() == ref) ||
        site.address.toLowerCase().contains(ref));
  }

  Widget _buildVerifiedPoiBadge() {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColor.positiveTint,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColor.positiveTintStrong, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(LucideIcons.mapPinCheck,
              size: 10, color: AppColor.positiveStrong),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              'Verified POI',
              style: AppType.navLabel.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColor.positiveStrong,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPurposeAndEvidenceCard({
    required BuildContext context,
    required Trip trip,
    required AppState appState,
    required bool hasPurpose,
    required bool isBulkyToolsActive,
    required BulkyToolsSuggestion bulkySuggestion,
  }) {
    final showBulkySection =
        _isHomeCommute || isBulkyToolsActive || bulkySuggestion.isSuggested;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
              onTap: () => _openQuickResolve(trip, appState),
              borderRadius: R.controlR,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(children: [
                    const Icon(LucideIcons.briefcase,
                        size: 20, color: AppColor.brand),
                    const SizedBox(width: S.md),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          const Text('Purpose', style: AppType.secondary),
                          const SizedBox(height: S.xs),
                          Text(hasPurpose ? trip.purpose : 'Add purpose',
                              style: AppType.cardTitle.copyWith(
                                  color: hasPurpose
                                      ? AppColor.ink
                                      : AppColor.attentionStrong)),
                        ])),
                    const Icon(Icons.chevron_right, color: AppColor.inkSubtle),
                  ]))),
          if (showBulkySection) ...[
            const Divider(height: 22, color: AppColor.hairline),
            AdaptiveRow(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Heavy Tools & Gear (>20kg)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColor.ink,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      BulkyToolsBadge.showAtoExplanationSheet(context),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  child: const Text('ATO guidance'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (bulkySuggestion.isSuggested && !isBulkyToolsActive) ...[
              Text(bulkySuggestion.badgeText, style: AppType.secondary),
              const SizedBox(height: S.sm)
            ],
            BulkyToolsToggleChip(
              badgeLabel: null,
              isSelected: isBulkyToolsActive,
              onChanged: _toggleBulkyTools,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSecondaryActions(
      BuildContext context, Trip trip, AppState appState) {
    final canTrim = !trip.isDeleted && trip.distanceKm > 0.25;
    final reviewButton = OutlinedButton(
      onPressed: () async {
        await WorkflowTripEditor.show(context, appState: appState, trip: trip);
        if (mounted) setState(() {});
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        backgroundColor: AppColor.surface,
        foregroundColor: AppColor.ink,
        side: const BorderSide(color: AppColor.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: const Text(
        'Review job and mixed use',
        textAlign: TextAlign.center,
      ),
    );

    if (!canTrim) return reviewButton;

    final trimButton = OutlinedButton.icon(
      onPressed: () {
        AppBottomSheet.show<void>(
          context,
          builder: (_) => TripRouteRazorSheet(
            trip: trip,
            onApply: (result) {
              appState.applyRouteRazorResult(result);
              if (mounted) {
                setState(() {
                  _localTrip = result.primaryTrip;
                });
              }
            },
          ),
        );
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        backgroundColor: AppColor.surface,
        foregroundColor: AppColor.ink,
        side: const BorderSide(color: AppColor.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(LucideIcons.scissors, size: 16),
      label: const Text(
        'Trim or split trip',
        textAlign: TextAlign.center,
      ),
    );

    return AdaptiveRow(
      children: [
        Expanded(child: reviewButton),
        const SizedBox(width: 10),
        Expanded(child: trimButton),
      ],
    );
  }

  Widget _classificationButton(
    TripClassification classification,
    String label,
    bool selected,
  ) {
    final isBusinessBtn = classification == TripClassification.business;
    final bgColor = selected
        ? (isBusinessBtn ? AppColor.brandTint : AppColor.surfaceMuted)
        : AppColor.surface;
    final fgColor = selected
        ? (isBusinessBtn ? AppColor.brand : AppColor.ink)
        : AppColor.inkMuted;
    final borderColor = selected
        ? (isBusinessBtn ? AppColor.brand : AppColor.line)
        : AppColor.hairline;

    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: () => _updateClassification(classification),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          foregroundColor: fgColor,
          backgroundColor: bgColor,
          side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: AppType.bodyStrong.copyWith(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _tripStop(String label, String title, String? subtitle, String? time) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: AppType.navLabel.copyWith(color: AppColor.inkSubtle)),
        const SizedBox(height: S.xxs),
        Text(title, style: AppType.bodyStrong),
        if (subtitle != null) Text(subtitle, style: AppType.secondary),
        if (time != null) Text(time, style: AppType.secondary),
      ],
    );
  }

  Widget _buildEvidenceGraphCapsule(Trip trip, AppState appState) {
    return TripEvidenceGraphCapsule(trip: trip, appState: appState);
  }
}
