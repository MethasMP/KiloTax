import '../../widgets/trip_banner.dart';
import '../../../services/tracking/odometer_gap_reconciler.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/vehicle.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/app_space.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../data/models/trip.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_toast.dart';
import '../trips/widgets/logbook_odometer_card.dart';
import '../../../services/engine/evidence_review_service.dart';

/// Dedicated Trip Entry Screen for Logbook Method (TR 97/11)
/// 100% Focused on Gapless Continuous Odometer & Statutory Business/Personal Ratio.
class LogbookTripEntryScreen extends StatefulWidget {
  final AppState appState;
  final String? vehicleId;
  final DateTime? initialDate;
  final bool requireDateConfirmation;
  final Trip? detectedTrip;
  final OdometerGap? odometerGap;

  const LogbookTripEntryScreen({
    super.key,
    required this.appState,
    this.vehicleId,
    this.initialDate,
    this.requireDateConfirmation = false,
    this.detectedTrip,
    this.odometerGap,
  });

  @override
  State<LogbookTripEntryScreen> createState() => _LogbookTripEntryScreenState();
}

class _LogbookTripEntryScreenState extends State<LogbookTripEntryScreen> {
  bool? _privateUse;
  late final TextEditingController _reason;
  DateTime? _endDate;
  late DateTime _tripDate;
  bool _dateConfirmed = true;
  late TextEditingController _distanceController;
  late TextEditingController _originController;
  late TextEditingController _destinationController;
  double _currentDistance = 0.0;
  late final ValueNotifier<double> _distanceNotifier;
  double _customStartOdo = 0.0;

  @override
  void initState() {
    super.initState();
    final detected = widget.detectedTrip;
    final gap = widget.odometerGap;
    _dateConfirmed = gap == null && !widget.requireDateConfirmation;
    _tripDate = detected?.date ?? widget.initialDate ?? DateTime.now();
    _privateUse = gap != null ||
            detected == null ||
            detected.classification == TripClassification.unclassified
        ? null
        : detected.classification == TripClassification.personal;
    _reason = TextEditingController(
        text: detected != null &&
                _privateUse != true &&
                EvidenceReviewService.hasMeaningfulBusinessPurpose(
                    detected.purpose)
            ? detected.purpose
            : '');
    _endDate = detected?.recordedEndDate;
    _currentDistance = gap?.distance ?? widget.detectedTrip?.distanceKm ?? 0.0;
    _distanceNotifier = ValueNotifier<double>(_currentDistance);
    _distanceController = TextEditingController(
      text: _currentDistance > 0 ? _currentDistance.toStringAsFixed(1) : '',
    );
    _originController = TextEditingController(
      text: widget.detectedTrip?.originAddress ?? '',
    );
    _destinationController = TextEditingController(
      text: widget.detectedTrip?.destinationAddress ?? '',
    );
    _customStartOdo = gap?.startOdo ??
        widget.detectedTrip?.startOdometer ??
        (widget.vehicleId == null
            ? widget.appState.currentOdometer
            : widget.appState.trips
                .where((t) => t.vehicleId == widget.vehicleId && !t.isDeleted)
                .fold<double>(
                    widget.appState.vehicles
                        .where((v) => v.id == widget.vehicleId)
                        .first
                        .initialOdometer,
                    (reading, t) =>
                        t.endOdometer > reading ? t.endOdometer : reading));
  }

  @override
  void dispose() {
    _reason.dispose();
    _distanceController.dispose();
    _distanceNotifier.dispose();
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _saveTrip() async {
    if (widget.vehicleId == null &&
        widget.appState.primaryVehicle == null &&
        widget.detectedTrip == null) {
      AppToast.show(context, 'Choose a vehicle first', isError: true);
      return;
    }
    var purpose = _privateUse == true ? 'Personal' : _reason.text.trim();
    if (_privateUse == null ||
        (_privateUse == false &&
            !EvidenceReviewService.hasMeaningfulBusinessPurpose(purpose))) {
      AppToast.show(
          context,
          _privateUse == null
              ? 'Choose business or private use'
              : 'Describe the work you travelled for',
          isError: true);
      return;
    }
    if (!_dateConfirmed) {
      AppToast.show(context, 'Select the trip date', isError: true);
      return;
    }
    HapticFeedback.heavyImpact();
    final parsedDist = double.tryParse(_distanceController.text.trim()) ?? 0;
    if (!parsedDist.isFinite || parsedDist <= 0) {
      AppToast.show(context, 'Enter a valid distance', isError: true);
      return;
    }

    final startOdo = _customStartOdo;
    final endOdo = startOdo + parsedDist;
    final gap = widget.odometerGap;
    if (gap != null &&
        ((widget.vehicleId ?? widget.appState.primaryVehicle?.id) !=
                gap.vehicleId ||
            !widget.appState.isUnrecordedOdometerSpan(
                vehicleId: gap.vehicleId,
                startOdo: startOdo,
                endOdo: endOdo,
                legacyTripId: gap.legacyTripId) ||
            (gap.legacyTripId != null &&
                ((startOdo - gap.startOdo).abs() > 0.01 ||
                    (endOdo - gap.endOdo).abs() > 0.01)))) {
      AppToast.show(context, 'Enter a distance within the odometer gap',
          isError: true);
      return;
    }
    bool isPersonal = _privateUse == true;
    final origin = _originController.text.trim();
    final dest = _destinationController.text.trim();
    if (!isPersonal && dest.isEmpty) {
      AppToast.show(context, 'Enter the destination for this work trip',
          isError: true);
      return;
    }
    final isBulkyTools = purpose == 'Heavy Tools & Equipment' ||
        purpose == 'Carrying Heavy Tools' ||
        purpose == 'Work Site (Bulky Tools Carried)';
    if (!isPersonal) {
      final (isCompliant, warning) =
          widget.appState.validateHomeToWorkCompliance(
        origin: origin,
        destination: dest,
        purpose: purpose,
        isBulkyToolsCarried: isBulkyTools,
      );
      if (!isCompliant && warning != null) {
        final confirmPersonal = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('Review travel type'),
                  content: const Text(
                      'This route may be a commute. Check the route and purpose, or save it as personal travel.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('Review details')),
                    FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('Save as personal')),
                  ],
                ));
        if (!mounted || confirmPersonal != true) return;
        isPersonal = true;
        purpose = 'Personal';
      }
    }

    if (gap != null &&
        !widget.appState.isUnrecordedOdometerSpan(
            vehicleId: gap.vehicleId,
            startOdo: startOdo,
            endOdo: endOdo,
            legacyTripId: gap.legacyTripId)) {
      AppToast.show(
          context, 'The odometer gap changed. Check the readings again.',
          isError: true);
      return;
    }
    final baseTrip = widget.detectedTrip ??
        Trip(
          id: 'logbook_trip_${DateTime.now().microsecondsSinceEpoch}',
          vehicleId: widget.vehicleId ?? widget.appState.primaryVehicle!.id,
          date: _tripDate,
          purpose: purpose,
          taxMethod: TaxMethod.logbook,
          evidenceSource:
              gap == null ? 'manual_retroactive' : 'manual_gap_resolution',
        );
    final trip = baseTrip.copyWith(
      evidenceSource: gap?.legacyTripId != null
          ? 'user_confirmed_auto_gap'
          : baseTrip.evidenceSource,
      enteredEndDate: DateUtils.dateOnly(_endDate ?? _tripDate),
      distanceKm: parsedDist,
      date: _tripDate,
      purpose: purpose,
      startOdometer: startOdo,
      endOdometer: endOdo,
      classification: isPersonal
          ? TripClassification.personal
          : TripClassification.business,
      originAddress: origin,
      destinationAddress: dest,
    );

    if (widget.detectedTrip?.isMixed == true &&
        (trip.classification != widget.detectedTrip!.classification ||
            trip.distanceKm != widget.detectedTrip!.distanceKm)) {
      AppToast.show(context,
          'Keep the recorded mixed-use distance and use. Change the split in trip review.',
          isError: true);
      return;
    }
    final saved = await widget.appState.saveTripChecked(trip);
    if (!mounted) return;
    if (!saved) {
      AppToast.show(context, 'Trip not saved. Check the details and try again.',
          isError: true);
      return;
    }
    AppToast.show(
      context,
      '${isPersonal ? 'Personal' : 'Business'} trip saved',
    );
    Navigator.of(context).pop();
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final chosen = await showDatePicker(
        context: context,
        initialDate: _tripDate,
        firstDate: DateTime(2000),
        lastDate: _tripDate.isAfter(now) ? _tripDate : now);
    if (!mounted || chosen == null) return;
    setState(() {
      _tripDate = DateTime(chosen.year, chosen.month, chosen.day,
          _tripDate.hour, _tripDate.minute);
      if (_endDate != null &&
          DateUtils.dateOnly(_endDate!)
              .isBefore(DateUtils.dateOnly(_tripDate))) {
        _endDate = null;
      }
      _dateConfirmed = true;
    });
  }

  Future<void> _chooseTime() async {
    final chosen = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_tripDate));
    if (!mounted || chosen == null) return;
    setState(() => _tripDate = DateTime(_tripDate.year, _tripDate.month,
        _tripDate.day, chosen.hour, chosen.minute));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tripCanvas,
      appBar: tripBar(widget.detectedTrip == null ? 'Add trip' : 'Review trip'),
      bottomNavigationBar: TripSaveBar(onSave: _saveTrip),
      body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TripDraftBanner(
                      distance: _distanceController,
                      method: widget.odometerGap == null
                          ? 'Logbook'
                          : 'Record a past trip',
                      onChanged: (value) {
                        final km = double.tryParse(value.trim()) ?? 0;
                        _currentDistance = km.isFinite && km > 0 ? km : 0;
                        _distanceNotifier.value = _currentDistance;
                      }),
                  const SizedBox(height: S.lg),
                  if (widget.odometerGap != null) ...[
                    Text(
                        'Unrecorded span: ${Formatters.odometer(widget.odometerGap!.startOdo)}–${Formatters.odometer(widget.odometerGap!.endOdo)} km. Only save travel you can confirm.',
                        style: AppType.secondary),
                    const SizedBox(height: S.lg),
                  ],
                  TripPanel(children: [
                    Wrap(spacing: S.sm, runSpacing: S.sm, children: [
                      TextButton.icon(
                          key: const ValueKey('trip-date'),
                          onPressed: _chooseDate,
                          style: TextButton.styleFrom(
                              foregroundColor: AppColor.ink,
                              minimumSize: const Size(48, 48)),
                          icon: const Icon(AppIcons.calendar,
                              size: AppIconSize.control),
                          label: Text(_dateConfirmed
                              ? Formatters.date(_tripDate)
                              : 'Choose the date you drove')),
                      TextButton.icon(
                          icon: const Icon(Icons.schedule_rounded,
                              size: 18, color: tripInk),
                          key: const ValueKey('trip-time'),
                          onPressed: _chooseTime,
                          style: TextButton.styleFrom(
                              foregroundColor: AppColor.ink,
                              minimumSize: const Size(48, 48)),
                          label: Text(TimeOfDay.fromDateTime(_tripDate)
                              .format(context))),
                    ]),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          foregroundColor: tripInk),
                      icon: const Icon(Icons.flag_outlined, size: 20),
                      onPressed: () async {
                        final start = DateUtils.dateOnly(_tripDate);
                        final end = await showDatePicker(
                            context: context,
                            initialDate: _endDate ?? start,
                            firstDate: start,
                            lastDate: DateTime.now().isBefore(_endDate ?? start)
                                ? (_endDate ?? start)
                                : DateTime.now());
                        if (mounted && end != null) {
                          setState(() => _endDate = end);
                        }
                      },
                      label: Text(
                          'End date · ${Formatters.date(_endDate ?? _tripDate)}'),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  TripRouteFields(
                      origin: _originController,
                      destination: _destinationController,
                      logbook: true,
                      personal: _privateUse == true),
                  const SizedBox(height: 12),
                  TripPanel(children: [
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      for (final private in [false, true])
                        ChoiceChip(
                            avatar: Icon(
                                private
                                    ? Icons.home_outlined
                                    : Icons.work_outline_rounded,
                                size: 18,
                                color: _privateUse == private
                                    ? Colors.white
                                    : tripInk),
                            showCheckmark: false,
                            shape: const StadiumBorder(),
                            side: BorderSide.none,
                            selectedColor: tripInk,
                            backgroundColor: tripCanvas,
                            label: Text(private ? 'Personal' : 'Business',
                                style: AppType.bodyStrong.copyWith(
                                    color: _privateUse == private
                                        ? Colors.white
                                        : tripInk)),
                            selected: _privateUse == private,
                            onSelected: (_) =>
                                setState(() => _privateUse = private))
                    ]),
                    if (_privateUse == false)
                      TextField(
                          controller: _reason,
                          minLines: 1,
                          maxLines: 3,
                          decoration: const InputDecoration(
                              labelText: 'Business purpose',
                              hintText:
                                  'Inspect roof damage for the Wilson repair',
                              filled: false,
                              enabledBorder: InputBorder.none,
                              border: InputBorder.none)),
                  ]),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<double>(
                      valueListenable: _distanceNotifier,
                      builder: (context, distance, _) => LogbookOdometerCard(
                          appState: widget.appState,
                          startOdometer: _customStartOdo,
                          endOdometer: _customStartOdo + distance,
                          onEndOdometerChanged: (val) => setState(() {
                                _currentDistance = val - _customStartOdo;
                                _distanceNotifier.value = _currentDistance;
                                _distanceController.text =
                                    _currentDistance.toStringAsFixed(1);
                              }),
                          onStartOdometerChanged: (val) =>
                              setState(() => _customStartOdo = val))),
                  const SizedBox(height: 12),
                  DraftChecks(
                      distance: _distanceController,
                      origin: _originController,
                      destination: _destinationController,
                      purpose: _reason,
                      dateConfirmed: _dateConfirmed,
                      logbook: true,
                      personal: _privateUse),
                ]),
          )),
    );
  }
}
