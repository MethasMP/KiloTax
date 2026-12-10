import '../../widgets/adaptive_row.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/tactile_primary_button.dart';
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
import '../../../core/layout/app_text_scale.dart';
import '../../../core/theme/app_color.dart';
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
          appState: widget.appState, trip: _currentTrip, chooseBusiness: true);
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
              chooseBusiness: classification == TripClassification.business)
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

    final vehicle = appState.vehicles.firstWhere(
      (v) => v.id == trip.vehicleId,
      orElse: () =>
          appState.primaryVehicle ??
          Vehicle(
            id: trip.vehicleId,
            make: 'Vehicle',
            model: 'not set',
            regoPlate: '',
            initialOdometer: 0.0,
          ),
    );
    final vehicleName = vehicle.displayName.isNotEmpty
        ? vehicle.displayName
        : 'Vehicle not set';

    final origin = (trip.originAddress?.trim().isNotEmpty ?? false)
        ? trip.originAddress!
        : 'Start not recorded';
    final destination = (trip.destinationAddress?.trim().isNotEmpty ?? false)
        ? trip.destinationAddress!
        : 'Destination not recorded';
    final hasPurpose = trip.purpose.isNotEmpty && !trip.purpose.contains('?');

    final originParts = origin.split(',');
    final originTitle = originParts.first.trim();
    final originSub =
        originParts.length > 1 ? originParts.sublist(1).join(',').trim() : null;

    final destParts = destination.split(',');
    final destTitle = destParts.first.trim();
    final destSub =
        destParts.length > 1 ? destParts.sublist(1).join(',').trim() : null;

    final claimAmount =
        trip.businessDistanceKm * appState.activeTaxRule.centsPerKmRate;
    final isLogbook = vehicle.taxMethod == TaxMethod.logbook;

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
            child: AdaptiveRow(
              children: [
                Expanded(
                  child: _classificationButton(
                    TripClassification.business,
                    'Business',
                    isBusiness,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _classificationButton(
                    TripClassification.personal,
                    'Personal',
                    isPersonal,
                  ),
                ),
              ],
            ),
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
        actions: [
          TextButton.icon(
            onPressed: () => _openQuickResolve(trip, appState),
            icon: const Icon(LucideIcons.pencil, size: 14, color: AppColor.ink),
            label: const Text(
              'Edit',
              style: AppType.bodyStrong,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeroMetricStrip(
              context: context,
              trip: trip,
              isLogbook: isLogbook,
              claimAmount: claimAmount,
            ),
            const SizedBox(height: 14),
            TripRoutePreviewWidget(
              trip: trip,
              routePolyline: trip.routePolyline,
              isEstimated: trip.evidenceSource == 'manual_route_reconstructed',
              origin: originTitle,
              destination: destTitle,
              distanceKm: trip.distanceKm,
              detectedPoi: trip.detectedPoi,
            ),
            const SizedBox(height: 14),
            _buildRouteCard(
              originTitle: originTitle,
              originSub: originSub,
              destTitle: destTitle,
              destSub: destSub,
            ),
            const SizedBox(height: 12),
            _buildContextChipGrid(
              context: context,
              trip: trip,
              appState: appState,
              vehicleName: vehicleName,
              isLogbook: isLogbook,
            ),
            if (!isPersonal) ...[
              const SizedBox(height: 12),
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
            const SizedBox(height: 16),
            _buildSecondaryActions(context, trip, appState),
            const SizedBox(height: 16),
            TactilePrimaryButton(
              label: 'Done',
              height: 50,
              baseColor: AppColor.surfaceNavy,
              onPressed: () => Navigator.of(context).pop(),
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
    required BuildContext context,
    required Trip trip,
    required bool isLogbook,
    required double claimAmount,
  }) {
    final distanceMetric = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          Formatters.distance(trip.distanceKm),
          style: AppType.metricSmall.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'DISTANCE',
          style: AppType.eyebrow.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: AppColor.inkSubtle,
          ),
        ),
      ],
    );

    final datePill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColor.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColor.hairline),
      ),
      child: Text(
        Formatters.dateTime(trip.date),
        style: AppType.navLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    final rightMetric = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isLogbook ? 'LOGBOOK' : Formatters.currency(claimAmount),
          style: (isLogbook ? AppType.cardNumeric : AppType.metricSmall)
              .copyWith(
            fontWeight: FontWeight.w800,
            color: isLogbook
                ? AppColor.ink
                : (claimAmount > 0 ? AppColor.positive : AppColor.inkSubtle),
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          isLogbook ? 'ACTUALS' : 'POTENTIAL',
          style: AppType.eyebrow.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: AppColor.inkSubtle,
          ),
        ),
      ],
    );

    final largeText = AppTextScale.isAccessibility(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (largeText && constraints.maxWidth < 600) {
          return Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              distanceMetric,
              rightMetric,
              datePill,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            distanceMetric,
            const SizedBox(width: 8),
            Expanded(
              child: Center(child: datePill),
            ),
            const SizedBox(width: 8),
            rightMetric,
          ],
        );
      },
    );
  }

  Widget _buildRouteCard({
    required String originTitle,
    required String? originSub,
    required String destTitle,
    required String? destSub,
  }) {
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
          _tripStop('From', originTitle, originSub, AppColor.positiveStrong),
          Container(
            margin: const EdgeInsets.only(left: 4.5, top: 4, bottom: 4),
            width: 1.5,
            height: 16,
            color: AppColor.line,
          ),
          _tripStop('To', destTitle, destSub, AppColor.brand),
        ],
      ),
    );
  }

  Widget _buildContextChipGrid({
    required BuildContext context,
    required Trip trip,
    required AppState appState,
    required String vehicleName,
    required bool isLogbook,
  }) {
    final secondLabel = isLogbook ? 'Odometer' : 'Tax Method';
    final secondIcon =
        isLogbook ? LucideIcons.fileSpreadsheet : LucideIcons.receipt;
    final secondValue = isLogbook
        ? ((trip.startOdometer == 0 && trip.endOdometer == 0)
            ? 'Not recorded'
            : '${trip.startOdometer.toStringAsFixed(0)} → ${trip.endOdometer.toStringAsFixed(0)} km')
        : '${(appState.activeTaxRule.centsPerKmRate * 100).toInt()}¢/km';

    final noteValue = trip.jobReference?.isNotEmpty == true
        ? trip.jobReference!
        : 'No note added';
    final matchesPoi = _matchesVerifiedPoi(trip, appState);

    final cards = [
      _buildContextChipCard(
        icon: LucideIcons.car,
        label: 'Vehicle',
        value: vehicleName,
      ),
      _buildContextChipCard(
        icon: secondIcon,
        label: secondLabel,
        value: secondValue,
      ),
      _buildContextChipCard(
        icon: LucideIcons.clipboardList,
        label: 'Notes / Job',
        value: noteValue,
        badge: matchesPoi ? _buildVerifiedPoiBadge() : null,
      ),
    ];

    final largeText = AppTextScale.isAccessibility(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (largeText && constraints.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cards[0],
              const SizedBox(height: 8),
              cards[1],
              const SizedBox(height: 8),
              cards[2],
            ],
          );
        }

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 8),
              Expanded(child: cards[1]),
              const SizedBox(width: 8),
              Expanded(child: cards[2]),
            ],
          ),
        );
      },
    );
  }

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

  Widget _buildContextChipCard({
    required IconData icon,
    required String label,
    required String value,
    Widget? badge,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColor.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColor.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: AppColor.inkSubtle),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  style: AppType.navLabel.copyWith(
                    color: AppColor.inkSubtle,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: AppType.secondary.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColor.ink,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (badge != null) badge,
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
          _buildDetailRow(
            icon: LucideIcons.briefcase,
            label: 'Purpose',
            value: hasPurpose ? trip.purpose : 'Add purpose',
            isInteractive: true,
            maxLines: 2,
            valueColor: hasPurpose ? AppColor.ink : AppColor.attentionStrong,
            onTap: () => _openQuickResolve(trip, appState),
          ),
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
            BulkyToolsToggleChip(
              isSelected: isBulkyToolsActive,
              isSuggested: bulkySuggestion.isSuggested,
              suggestionLabel: bulkySuggestion.badgeText,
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
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _tripStop(String label, String title, String? subtitle, Color color) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Icon(Icons.circle, size: 10, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppType.navLabel.copyWith(
                  color: AppColor.inkSubtle,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                title,
                style: AppType.bodyStrong.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle,
                  style: AppType.navLabel.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColor.inkSubtle,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEvidenceGraphCapsule(Trip trip, AppState appState) {
    return TripEvidenceGraphCapsule(trip: trip, appState: appState);
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    bool isInteractive = false,
    Color? valueColor,
    VoidCallback? onTap,
    Widget? trailingBadge,
    int maxLines = 1,
  }) {
    final row = AdaptiveRow(
      crossAxisAlignment:
          maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.only(top: maxLines > 1 ? 2.0 : 0),
          child: Icon(icon, size: 16, color: AppColor.inkSubtle),
        ),
        const SizedBox(width: 10),
        Padding(
          padding: EdgeInsets.only(top: maxLines > 1 ? 1.0 : 0),
          child: Text(
            label,
            style: AppType.body.copyWith(
              fontWeight: FontWeight.w500,
              color: AppColor.inkSubtle,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: AdaptiveRow(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: maxLines > 1
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: AppType.bodyStrong.copyWith(
                    color: valueColor ?? AppColor.ink,
                  ),
                  maxLines: maxLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trailingBadge != null) trailingBadge,
              if (isInteractive) ...[
                const SizedBox(width: 6),
                Padding(
                  padding: EdgeInsets.only(top: maxLines > 1 ? 2.0 : 0),
                  child: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 12,
                    color: AppColor.inkSubtle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: row,
        ),
      );
    }

    return row;
  }
}
