import '../../../services/vehicle/vehicle_classification_engine.dart';
import 'trip_save.dart';
import '../../../services/engine/evidence_review_service.dart';
import 'package:flutter/material.dart';
import '../../widgets/layout/keyboard_inset_padding.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/trip_commute_helper.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../services/engine/trip_confidence_classifier.dart';
import '../../../state/app_state.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../workflow/workflow_trip_editor.dart';
import 'widgets/trade_gear_registration_sheet.dart';
import 'widgets/trip_route_preview_widget.dart';

/// Spec #7 & #8: Fast, Frictionless Trip Purpose Classification
/// Ultra-clean thumb-first ergonomics for tradies & sole traders.
/// Seamless 1-tap presets (Auto) + direct free-text editing (Manual).
class TripQuickResolveSheet extends StatefulWidget {
  final Trip trip;
  final AppState appState;

  final void Function(Trip resolvedTrip)? onTripResolved;

  const TripQuickResolveSheet({
    super.key,
    required this.trip,
    required this.appState,
    this.onTripResolved,
  });

  static Future<void> show(
    BuildContext context, {
    required Trip trip,
    required AppState appState,
    void Function(Trip resolvedTrip)? onTripResolved,
  }) {
    if (trip.review.isNotEmpty) {
      return WorkflowTripEditor.show(context, appState: appState, trip: trip)
          .then((_) {
        final updated =
            appState.trips.where((t) => t.id == trip.id).firstOrNull;
        if (updated != null) onTripResolved?.call(updated);
      });
    }
    return AppBottomSheet.show(
      context,
      builder: (ctx) => TripQuickResolveSheet(
        trip: trip,
        appState: appState,
        onTripResolved: onTripResolved,
      ),
    );
  }

  @override
  State<TripQuickResolveSheet> createState() => _TripQuickResolveSheetState();
}

class _TripQuickResolveSheetState extends State<TripQuickResolveSheet> {
  late bool _bulkyToolsCarried;
  late final bool _isOriginHome;
  late final bool _isDestinationHome;
  late final TextEditingController _purposeController;
  late TripClassification _classification;
  late final ClassifiedTripAssessment _assessment;

  bool get _isHomeCommute => _isOriginHome || _isDestinationHome;

  @override
  void initState() {
    super.initState();
    final vehicle = widget.appState.vehicles
            .where((v) => v.id == widget.trip.vehicleId)
            .firstOrNull ??
        widget.appState.primaryVehicle;
    _assessment = TripConfidenceClassifier.assess(
      widget.trip,
      context: TripClassificationContext(
        userProfile: widget.appState.userProfile,
        vehicle: vehicle,
        jobSites: widget.appState.jobSites,
        expenses: widget.appState.expenses,
        isVehicleBluetoothMatched:
            widget.trip.review['vehicleBluetoothMatched'] == true ||
                widget.trip.evidenceSource == 'native_bluetooth_auto',
      ),
    );
    _bulkyToolsCarried = widget.trip.purpose.contains('Bulky Tools');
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

    _classification = widget.trip.classification == TripClassification.personal
        ? TripClassification.personal
        : TripClassification.business;

    final rawInitialPurpose = widget.trip.purpose
        .replaceAll(' (Bulky Tools Carried)', '')
        .replaceAll('Bulky Tools Carried', '')
        .trim();
    final hasMeaningfulInitial =
        EvidenceReviewService.hasMeaningfulBusinessPurpose(rawInitialPurpose);
    final suggested = _assessment.suggestedPurpose.trim();
    final initialPurpose = hasMeaningfulInitial
        ? rawInitialPurpose
        : (suggested.isNotEmpty
            ? suggested
            : (rawInitialPurpose == '?' ? '' : rawInitialPurpose));

    _purposeController = TextEditingController(text: initialPurpose);
  }

  String _signalLabel(ClassificationSignal signal) {
    switch (signal) {
      case ClassificationSignal.receiptBacked:
        return 'Receipt Backed';
      case ClassificationSignal.jobSiteToJobSite:
        return 'Saved Job Site';
      case ClassificationSignal.jobSiteToTradeSupplier:
        return 'Trade Supplier';
      case ClassificationSignal.bulkyToolsHomeException:
        return 'Bulky Tools';
      case ClassificationSignal.vehicleBluetoothMatched:
        return 'Bluetooth Paired';
      case ClassificationSignal.homeCommuteGate:
        return 'Home Commute';
      case ClassificationSignal.personalPoiDetected:
        return 'Personal Stop';
      case ClassificationSignal.withinWorkHours:
        return 'Work Hours';
      case ClassificationSignal.namedPlaceRuleMatched:
        return 'Saved Place Rule';
    }
  }

  @override
  void dispose() {
    _purposeController.dispose();
    super.dispose();
  }

  Future<void> _handleBulkyToolsToggle(bool val) async {
    if (val && _isHomeCommute) {
      final primary = widget.appState.primaryVehicle;
      if (primary?.tradeToolsRegisteredAt == null) {
        final registered = await TradeGearRegistrationSheet.show(
          context,
          appState: widget.appState,
        );
        if (!mounted || registered != true) {
          return;
        }
      }
    }
    setState(() {
      _bulkyToolsCarried = val;
    });
  }

  void _selectPreset(String purpose, TripClassification classification) {
    setState(() {
      _classification = classification;
      _purposeController.text = purpose;
    });
  }

  Future<void> _saveAndClose() async {
    HapticFeedback.mediumImpact();
    var enteredPurpose = _purposeController.text.trim();
    final bool qualifiesForBulkyTools = _isHomeCommute && _bulkyToolsCarried;

    final effectiveClassification = _classification;

    if (effectiveClassification == TripClassification.business &&
        !EvidenceReviewService.hasMeaningfulBusinessPurpose(enteredPurpose)) {
      AppToast.show(context, 'Describe the work you travelled for',
          isError: true);
      return;
    }
    if (enteredPurpose.isEmpty &&
        effectiveClassification == TripClassification.personal) {
      enteredPurpose = 'Personal Drive';
    }

    final effectivePurpose = qualifiesForBulkyTools &&
            effectiveClassification == TripClassification.business &&
            enteredPurpose.isNotEmpty
        ? (enteredPurpose.contains('Bulky Tools')
            ? enteredPurpose
            : '$enteredPurpose (Bulky Tools Carried)')
        : (effectiveClassification == TripClassification.personal &&
                _isHomeCommute &&
                !qualifiesForBulkyTools
            ? 'Personal Drive'
            : enteredPurpose);

    final updatedTrip = widget.trip.copyWith(
      purpose: effectivePurpose,
      classification: effectiveClassification,
    );

    if (!await saveTripFromUi(context, widget.appState, updatedTrip) ||
        !mounted) {
      return;
    }
    final navigator = Navigator.of(context);
    navigator.pop();

    if (widget.onTripResolved != null) {
      widget.onTripResolved!(updatedTrip);
    } else {
      final isBiz = effectiveClassification == TripClassification.business;
      AppToast.show(
        context,
        isBiz ? 'Saved: $effectivePurpose' : 'Marked as personal trip',
        isError: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawDestination = widget.trip.destinationAddress ?? 'Trip Destination';
    final destinationParts = rawDestination.split(',');
    final destTitle = destinationParts.first.trim();

    final tripVehicle = widget.appState.vehicles
        .where((v) => v.id == widget.trip.vehicleId)
        .firstOrNull;
    final claimEst =
        VehicleClassificationEngine.canIllustrateCarMethods(tripVehicle) &&
                tripVehicle?.taxMethod == TaxMethod.centsPerKm
            ? widget.trip.distanceKm *
                widget.appState.activeTaxRule.centsPerKmRate
            : 0.0;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final recentPurposes = widget.appState.recentPurposes;

    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: KeyboardInsetPadding(
          basePadding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomPadding),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                const SizedBox(height: 14),
                TripRoutePreviewWidget(
                  trip: widget.trip,
                  routePolyline: widget.trip.routePolyline,
                  isEstimated: widget.trip.evidenceSource ==
                      'manual_route_reconstructed',
                  origin: widget.trip.originAddress?.isNotEmpty == true
                      ? widget.trip.originAddress!
                      : 'Origin',
                  destination: destTitle,
                  distanceKm: widget.trip.distanceKm,
                  detectedPoi: widget.trip.detectedPoi,
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceSunken,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColor.line),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColor.line),
                        ),
                        child: const Icon(
                          LucideIcons.mapPin,
                          color: AppColor.surfaceNavy,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              destTitle,
                              style: AppType.cardTitle.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                _EvidenceTag(
                                  label: widget.trip.evidenceSource ==
                                          'auto_telemetry'
                                      ? 'Captured • Auto-GPS'
                                      : 'Manual Entry',
                                  color: AppColor.surfaceNavy,
                                ),
                                if (widget.trip.linkedExpenseIds.isNotEmpty)
                                  _EvidenceTag(
                                    label:
                                        'Linked: ${widget.trip.linkedExpenseIds.length} receipt(s)',
                                    color: AppColor.positive,
                                  ),
                                if ((widget.trip.jobReference ?? '')
                                    .trim()
                                    .isNotEmpty)
                                  _EvidenceTag(
                                    label: 'Job: ${widget.trip.jobReference}',
                                    color: AppColor.inkMuted,
                                  ),
                                for (final signal
                                    in _assessment.evidenceSignals)
                                  _EvidenceTag(
                                    label: _signalLabel(signal),
                                    color: signal ==
                                                ClassificationSignal
                                                    .personalPoiDetected ||
                                            signal ==
                                                ClassificationSignal
                                                    .homeCommuteGate
                                        ? AppColor.attentionStrong
                                        : AppColor.positive,
                                  ),
                              ],
                            ),
                            if (_assessment.evidenceSignals.isNotEmpty ||
                                _assessment.isHighConfidence) ...[
                              const SizedBox(height: 6),
                              Text(
                                _assessment.decisionReason,
                                style: AppType.navLabel.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 2),
                            Text(
                              '${Formatters.dateTime(widget.trip.date)} • ${widget.trip.originAddress?.isNotEmpty == true ? widget.trip.originAddress! : "Origin"} → $destTitle',
                              style: AppType.navLabel.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            Formatters.distance(widget.trip.distanceKm),
                            style: AppType.secondary.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColor.ink,
                            ),
                          ),
                          if (claimEst > 0)
                            Text(
                              '~\$${claimEst.toStringAsFixed(0)} claim',
                              style: AppType.navLabel.copyWith(
                                color: AppColor.positive,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_assessment.isHighConfidence &&
                    _purposeController.text.trim().isNotEmpty) ...[
                  FilledButton.icon(
                    key: const ValueKey('btn-quick-resolve-1tap-confirm'),
                    onPressed: _saveAndClose,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColor.positive,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(LucideIcons.checkCheck, size: 17),
                    label: Text(
                      '1-Tap Confirm: ${_purposeController.text.trim()}',
                      style: AppType.secondary.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_isHomeCommute) ...[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _handleBulkyToolsToggle(!_bulkyToolsCarried),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: _bulkyToolsCarried
                            ? AppColor.positiveTint.withValues(alpha: 0.15)
                            : AppColor.surfaceSunken,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _bulkyToolsCarried
                              ? AppColor.positive.withValues(alpha: 0.4)
                              : AppColor.line,
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: Checkbox(
                              value: _bulkyToolsCarried,
                              activeColor: AppColor.positive,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              onChanged: (val) =>
                                  _handleBulkyToolsToggle(val ?? false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Tools on board (>20kg)',
                                  style: AppType.secondary.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: AppColor.ink,
                                  ),
                                ),
                                Text(
                                  _bulkyToolsCarried
                                      ? 'Claimable travel from home (no secure site locker).'
                                      : 'Commute from home is private unless transporting heavy gear.',
                                  style: AppType.navLabel.copyWith(
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Trip purpose',
                      style: AppType.bodyStrong.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      onPressed: _saveAndClose,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.md,
                          vertical: S.sm,
                        ),
                      ),
                      child: Text(
                        'Save',
                        style: AppType.bodyStrong.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColor.surfaceNavy,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColor.surfaceSunken,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColor.line),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.pencil,
                          size: 15, color: AppColor.inkMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _purposeController,
                          style: AppType.bodyStrong,
                          decoration: const InputDecoration(
                            hintText:
                                'e.g. Collect fittings for the Wilson repair',
                            hintStyle: AppType.secondary,
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          onSubmitted: (_) => _saveAndClose(),
                        ),
                      ),
                      if (_purposeController.text.isNotEmpty)
                        IconButton(
                          tooltip: 'Clear purpose',
                          icon: const Icon(
                            Icons.cancel,
                            size: 18,
                            color: AppColor.inkMuted,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            setState(() {
                              _purposeController.clear();
                            });
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (recentPurposes.isNotEmpty) ...[
                  const Text(
                    'Recent',
                    style: AppType.navLabel,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: recentPurposes.map((p) {
                      return ActionChip(
                        label: Text(
                          p,
                          style: AppType.navLabel.copyWith(
                            color: AppColor.surfaceNavy,
                          ),
                        ),
                        backgroundColor: AppColor.surfaceSunken,
                        side: const BorderSide(color: AppColor.line),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        onPressed: () =>
                            _selectPreset(p, TripClassification.business),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(spacing: 8, children: [
                  for (final use in [
                    TripClassification.business,
                    TripClassification.personal
                  ])
                    ChoiceChip(
                        label: Text(use == TripClassification.business
                            ? 'Business'
                            : 'Private'),
                        selected: _classification == use,
                        onSelected: (_) =>
                            setState(() => _classification = use)),
                ]),
                Center(
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.clock,
                        size: 14, color: AppColor.inkMuted),
                    label: Text(
                      'Review later',
                      style: AppType.secondary.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EvidenceTag extends StatelessWidget {
  final String label;
  final Color color;

  const _EvidenceTag({
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: AppType.navLabel.copyWith(
          color: color,
        ),
      ),
    );
  }
}
