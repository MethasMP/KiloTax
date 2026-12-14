import '../../widgets/ledger_summary.dart';
import '../../../services/tax/ato_tax_period_engine.dart';
import '../../widgets/adaptive_row.dart';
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
import '../logbook/widgets/logbook_design.dart';

/// Dedicated Trip Entry Screen for Cents-per-Kilometre (CPK) Method
/// 100% Lean: Net Distance + 1-Tap Bulky Tools Exception. No Odometer. No Personal Trip.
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

  void _saveTrip() {
    if (_isSaving) return;
    if (!_dateConfirmed) {
      AppToast.show(context, 'Choose the trip date', isError: true);
      return;
    }
    setState(() => _isSaving = true);
    HapticFeedback.heavyImpact();
    final parsedDist =
        double.tryParse(_distanceController.text.trim()) ?? _currentDistance;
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
    final base = widget.detectedTrip ??
        Trip(
            id: 'cpk_trip_${DateTime.now().microsecondsSinceEpoch}',
            vehicleId: vehicleId,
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

    widget.appState.recordTrip(trip);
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
    final hasEstimateScope = (widget.vehicleId ??
                widget.detectedTrip?.vehicleId ??
                widget.appState.primaryVehicle?.id) ==
            widget.appState.primaryVehicle?.id &&
        const AtoTaxPeriodEngine()
                .forDate(_tripDate)
                .shortLabel
                .replaceAll('–', '-') ==
            activeYear;
    final rate = widget.appState.activeTaxRule.centsPerKmRate;
    final rateCents = (rate * 100).toInt();

    return Scaffold(
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
            color: AppColor.ink,
          ),
          onPressed: () {
            HapticFeedback.lightImpact();
            Navigator.of(context).pop();
          },
        ),
        title: Text(
          widget.detectedTrip == null ? 'Add trip' : 'Review trip',
          style: AppType.section.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColor.surfaceNavy,
            letterSpacing: -0.3,
          ),
        ),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: AppColor.line, height: 1),
        ),
      ),
      bottomNavigationBar: LogbookFooter(
          label: 'Save trip', onPressed: _isSaving ? null : _saveTrip),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LedgerSummary(
                icon: Icons.route_rounded,
                title: 'Trip details',
                heading: Text(hasEstimateScope
                    ? 'Record the distance and work purpose for this trip. Estimate uses $rateCents¢/km.'
                    : 'Record the distance and work purpose. View the estimate in the accountant pack for this vehicle and year.')),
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
            TextField(
              controller: _distanceController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: AppType.cardNumeric,
              decoration: InputDecoration(
                  labelText: 'Trip distance',
                  hintText: '0',
                  hintStyle: AppType.numericHint(AppType.cardNumeric),
                  suffixText: 'km',
                  border: const OutlineInputBorder()),
              onChanged: (value) {
                final parsed = double.tryParse(value.trim()) ?? 0;
                _currentDistance = parsed;
                _distanceNotifier.value = parsed;
              },
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColor.line),
                boxShadow: [
                  BoxShadow(
                    color: AppColor.surfaceNavy.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AdaptiveRow(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Route',
                        style: AppType.eyebrow.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColor.inkMuted,
                          letterSpacing: 0.5,
                        ),
                      ),
                      Text(
                        'Trip locations',
                        style: AppType.navLabel.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColor.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AdaptiveRow(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Column(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: AppColor.line,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.1),
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 2,
                            height: 32,
                            color: AppColor.line,
                          ),
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: AppColor.positive,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      AppColor.positive.withValues(alpha: 0.3),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          children: [
                            TextField(
                              controller: _originController,
                              style: AppType.secondary.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppColor.ink,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: 'From',
                                hintStyle: AppType.secondary
                                    .copyWith(color: AppColor.inkSubtle),
                                border: InputBorder.none,
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 4),
                              ),
                            ),
                            const Divider(
                                height: 12, color: AppColor.surfaceMuted),
                            TextField(
                              controller: _destinationController,
                              style: AppType.secondary.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColor.surfaceNavy,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: 'To',
                                hintStyle: AppType.secondary
                                    .copyWith(color: AppColor.inkSubtle),
                                border: InputBorder.none,
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: AppColor.surfaceMuted),
                  const SizedBox(height: 10),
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
                        ],
                      )),
                ],
              ),
            ),
            const SizedBox(height: 18),
            TextField(
                controller: _purpose,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'Business purpose',
                    hintText: 'e.g. Collect copper pipe for the Carlton repair',
                    border: OutlineInputBorder())),
            const SizedBox(height: 24),
            if (hasEstimateScope)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Deduction estimate',
                    style: AppType.secondary
                        .copyWith(fontWeight: FontWeight.w500)),
                children: [
                  ValueListenableBuilder<double>(
                    valueListenable: _distanceNotifier,
                    builder: (context, distance, _) {
                      final claimAmount = distance * rate;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 12),
                          const Text('Estimated deduction',
                              style: AppType.secondary),
                          Text('+${Formatters.currency(claimAmount)}',
                              style: AppType.section),
                          const SizedBox(height: 8),
                          Text(
                              '${(widget.appState.activeTaxRule.centsPerKmMaxKm - (widget.appState.taxSummary.businessKm + distance)).clamp(0.0, 5000.0).toStringAsFixed(0)} km remaining of 5,000 km annual ATO quota',
                              style: AppType.secondary),
                          const SizedBox(height: 20),
                        ],
                      );
                    },
                  ),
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
