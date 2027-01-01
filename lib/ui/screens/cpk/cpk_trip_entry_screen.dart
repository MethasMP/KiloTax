import '../../../data/models/vehicle.dart';
import '../../../services/vehicle/vehicle_classification_engine.dart';
import '../workflow/workflow_trip_editor.dart';
import '../../widgets/trip_banner.dart';
import '../../../services/tax/ato_tax_period_engine.dart';

import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/trip.dart';
import '../../../services/engine/evidence_review_service.dart';

import '../../../state/app_state.dart';

/// Dedicated Trip Entry Screen for Cents-per-Kilometre (CPK) Method
/// Manual work entry with a separate review path for recorded journeys.
class CpkTripEntryScreen extends StatefulWidget {
  final AppState appState;
  final String? vehicleId;
  final DateTime? initialDate;
  final bool requireDateConfirmation;
  final Trip? detectedTrip;

  const CpkTripEntryScreen({
    super.key,
    required this.appState,
    this.vehicleId,
    this.initialDate,
    this.requireDateConfirmation = false,
    this.detectedTrip,
  });

  @override
  State<CpkTripEntryScreen> createState() => _CpkTripEntryScreenState();
}

class _CpkTripEntryScreenState extends State<CpkTripEntryScreen> {
  late final TextEditingController _purpose;
  late TextEditingController _distanceController;
  late TextEditingController _originController;
  late TextEditingController _destinationController;
  late TextEditingController _jobRefController;
  double _currentDistance = 0.0;
  late final ValueNotifier<double> _distanceNotifier;
  bool _isSaving = false;
  late DateTime _tripDate =
      widget.detectedTrip?.date ?? widget.initialDate ?? DateTime.now();
  late bool _dateConfirmed = !widget.requireDateConfirmation;

  @override
  void initState() {
    super.initState();
    _currentDistance = widget.detectedTrip?.distanceKm ?? 0.0;
    _distanceNotifier = ValueNotifier<double>(_currentDistance);
    final detected = widget.detectedTrip;
    _purpose = TextEditingController(
        text: detected != null &&
                detected.isBusiness &&
                EvidenceReviewService.hasMeaningfulBusinessPurpose(
                    detected.purpose)
            ? detected.purpose
            : '');
    final origAddress = detected?.originAddress ?? '';
    final destAddress = detected?.destinationAddress ?? '';
    _distanceController = TextEditingController(
      text: _currentDistance > 0 ? _currentDistance.toStringAsFixed(1) : '',
    );
    _originController = TextEditingController(
      text: origAddress,
    );
    _destinationController = TextEditingController(
      text: destAddress,
    );
    _jobRefController = TextEditingController(
      text: widget.detectedTrip?.jobReference ?? '',
    );
  }

  @override
  void dispose() {
    _purpose.dispose();
    _distanceController.dispose();
    _distanceNotifier.dispose();
    _originController.dispose();
    _destinationController.dispose();
    _jobRefController.dispose();
    super.dispose();
  }

  Future<void> _saveTrip() async {
    if (_isSaving) return;
    if (!_dateConfirmed) {
      AppToast.show(context, 'Choose the trip date', isError: true);
      return;
    }
    setState(() => _isSaving = true);
    HapticFeedback.heavyImpact();
    final parsedDist = double.tryParse(_distanceController.text.trim()) ?? 0;
    if (!parsedDist.isFinite || parsedDist <= 0) {
      setState(() => _isSaving = false);
      AppToast.show(context, 'Enter a valid distance', isError: true);
      return;
    }

    final origin = _originController.text.trim();
    final dest = _destinationController.text.trim();
    if (origin.isEmpty || dest.isEmpty) {
      setState(() => _isSaving = false);
      AppToast.show(context, 'Enter the start and destination', isError: true);
      return;
    }
    final jobRef = _jobRefController.text.trim().isNotEmpty
        ? _jobRefController.text.trim()
        : null;

    final effectivePurpose = _purpose.text.trim();
    if (!EvidenceReviewService.hasMeaningfulBusinessPurpose(effectivePurpose)) {
      setState(() => _isSaving = false);
      AppToast.show(context, 'Describe the work you travelled for',
          isError: true);
      return;
    }

    final vehicleId = widget.detectedTrip?.vehicleId ??
        widget.vehicleId ??
        widget.appState.primaryVehicle?.id;
    if (vehicleId == null) {
      setState(() => _isSaving = false);
      AppToast.show(context, 'Choose a vehicle first', isError: true);
      return;
    }
    final selectedVehicle =
        widget.appState.vehicles.where((v) => v.id == vehicleId).firstOrNull;
    if (widget.detectedTrip == null && selectedVehicle == null) {
      setState(() => _isSaving = false);
      AppToast.show(context, 'Choose a valid vehicle first', isError: true);
      return;
    }
    final base = widget.detectedTrip ??
        Trip(
            id: 'cpk_trip_${DateTime.now().microsecondsSinceEpoch}',
            vehicleId: vehicleId,
            taxMethod: selectedVehicle!.taxMethod,
            date: _tripDate,
            purpose: effectivePurpose,
            evidenceSource: 'manual_retroactive');
    final trip = base.copyWith(
      distanceKm: parsedDist,
      date: _tripDate,
      purpose: effectivePurpose,
      classification:
          TripClassification.business, // CPK captures claimable business drives
      originAddress: origin,
      destinationAddress: dest,
      jobReference: jobRef,
    );

    final saved = await widget.appState.saveTripChecked(trip);
    if (!mounted) return;
    if (!saved) {
      setState(() => _isSaving = false);
      AppToast.show(context, 'Trip not saved. Check the details and try again.',
          isError: true);
      return;
    }
    final navigator = Navigator.of(context);
    navigator.pop();
    AppToast.show(
      context,
      'Trip saved · ${parsedDist.toStringAsFixed(1)} km',
      isError: false,
    );
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
        context: context,
        initialDate: _tripDate,
        firstDate: DateTime(2000),
        lastDate: _tripDate.isAfter(now) ? _tripDate : now);
    if (!mounted || date == null) return;
    setState(() => _tripDate = DateTime(
        date.year, date.month, date.day, _tripDate.hour, _tripDate.minute));
    _dateConfirmed = true;
  }

  @override
  Widget build(BuildContext context) {
    final activeYear =
        widget.appState.activeTaxRule.financialYear.replaceAll('–', '-');
    final selectedId = widget.detectedTrip?.vehicleId ??
        widget.vehicleId ??
        widget.appState.primaryVehicle?.id;
    final vehicle =
        widget.appState.vehicles.where((v) => v.id == selectedId).firstOrNull;
    final isEligibleCpk =
        VehicleClassificationEngine.canIllustrateCarMethods(vehicle) &&
            vehicle?.taxMethod == TaxMethod.centsPerKm;
    final hasEstimateScope = isEligibleCpk &&
        widget.appState.activeTaxRule.isVerified &&
        selectedId == widget.appState.primaryVehicle?.id &&
        const AtoTaxPeriodEngine()
                .forDate(_tripDate)
                .shortLabel
                .replaceAll('–', '-') ==
            activeYear;
    final rate = widget.appState.activeTaxRule.centsPerKmRate;
    final rateCents = (rate * 100).round();

    return Scaffold(
      backgroundColor: tripCanvas,
      appBar: tripBar(widget.detectedTrip == null ? 'Add trip' : 'Review trip'),
      bottomNavigationBar: TripSaveBar(onSave: _isSaving ? null : _saveTrip),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.detectedTrip != null &&
                widget.appState.trips
                    .any((t) => t.id == widget.detectedTrip!.id))
              OutlinedButton.icon(
                icon: const Icon(Icons.call_split),
                onPressed: _isSaving
                    ? null
                    : () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                            builder: (_) => WorkflowTripEditor(
                                appState: widget.appState,
                                trip: widget.detectedTrip!))),
                label: const Text('Private, mixed or not sure?'),
              ),
            TripDraftBanner(
                distance: _distanceController,
                method: hasEstimateScope
                    ? 'Cents per kilometre · $rateCents¢/km'
                    : isEligibleCpk
                        ? 'Cents per kilometre'
                        : 'Trip records',
                onChanged: (value) {
                  final km = double.tryParse(value.trim()) ?? 0;
                  _currentDistance = km.isFinite && km > 0 ? km : 0;
                  _distanceNotifier.value = _currentDistance;
                }),
            const SizedBox(height: 12),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 20),
                    label: Text(_dateConfirmed
                        ? Formatters.date(_tripDate)
                        : 'Choose the date you drove'))),
            const SizedBox(height: 12),
            TripRouteFields(
                origin: _originController, destination: _destinationController),
            const SizedBox(height: 12),
            TripPanel(children: [
              TextField(
                  controller: _purpose,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Business purpose',
                      hintText: 'Collect copper pipe for the Carlton repair',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none)),
              Material(
                  color: AppColor.surface,
                  child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('Job reference (optional)',
                          style: AppType.secondary
                              .copyWith(fontWeight: FontWeight.w500)),
                      children: [
                        TextField(
                            controller: _jobRefController,
                            decoration: const InputDecoration(
                                labelText: 'Job or client reference',
                                border: OutlineInputBorder()))
                      ])),
            ]),
            const SizedBox(height: 12),
            DraftChecks(
                distance: _distanceController,
                origin: _originController,
                destination: _destinationController,
                purpose: _purpose,
                dateConfirmed: _dateConfirmed),
            if (hasEstimateScope)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Deduction estimate',
                    style: AppType.secondary
                        .copyWith(fontWeight: FontWeight.w500)),
                children: [
                  ListenableBuilder(
                      listenable: widget.appState,
                      builder: (context, _) {
                        // Year totals change with saved entries, not each digit typed.
                        final state = widget.appState;
                        final rule = state.activeTaxRule;
                        final cap = rule.centsPerKmMaxKm;
                        final original = widget.detectedTrip == null
                            ? null
                            : state.trips
                                .where((t) =>
                                    t.id == widget.detectedTrip!.id &&
                                    !t.isDeleted &&
                                    t.vehicleId == state.primaryVehicle?.id &&
                                    const AtoTaxPeriodEngine()
                                            .forDate(t.date)
                                            .shortLabel
                                            .replaceAll('–', '-') ==
                                        activeYear)
                                .firstOrNull;
                        final otherKm = state.taxSummary.businessKm -
                            (original?.businessDistanceKm ?? 0);
                        final available =
                            (cap - otherKm).clamp(0.0, cap).toDouble();
                        return ValueListenableBuilder<double>(
                            valueListenable: _distanceNotifier,
                            builder: (context, distance, _) {
                              final eligible =
                                  distance.clamp(0.0, available).toDouble();
                              return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 12),
                                    const Text('Estimated deduction',
                                        style: AppType.secondary),
                                    Text(
                                        '+${Formatters.currency(eligible * rule.centsPerKmRate)}',
                                        style: AppType.section),
                                    const SizedBox(height: 8),
                                    Text(
                                        '${(available - eligible).toStringAsFixed(1)} km remaining of ${Formatters.odometer(cap)} km annual limit',
                                        style: AppType.secondary),
                                    const SizedBox(height: 20),
                                  ]);
                            });
                      }),
                ],
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.inkMuted,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(LucideIcons.trash2, size: 15),
                label: Text(
                  'Discard changes',
                  style: AppType.secondary.copyWith(
                    color: AppColor.inkMuted,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                  ),
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(context).pop();
                  AppToast.show(context, 'No trip saved', isError: false);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
