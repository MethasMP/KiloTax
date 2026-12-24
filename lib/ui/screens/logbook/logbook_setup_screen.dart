import '../../../services/vehicle/vehicle_classification_engine.dart';
import '../vehicle/widgets/vehicle_capacity_fields.dart';
import '../../../core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/app_space.dart';
import 'widgets/logbook_design.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/formatters.dart';
import '../../../state/app_state.dart';

import '../../../data/models/logbook_schedule.dart';
import '../../../data/models/logbook_period.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'widgets/logbook_started_sheet.dart';

class LogbookSetupScreen extends StatefulWidget {
  final AppState appState;
  const LogbookSetupScreen({super.key, required this.appState});

  @override
  State<LogbookSetupScreen> createState() => _LogbookSetupScreenState();
}

class _LogbookSetupScreenState extends State<LogbookSetupScreen> {
  final _reading = TextEditingController();
  final _focus = FocusNode();
  final _fieldKey = GlobalKey();
  final _confirmation = GlobalKey();
  DateTime _start = DateUtils.dateOnly(DateTime.now());
  bool _confirmed = false;
  bool _submitted = false;
  bool _dateChanged = false;
  bool _ensureVisibleScheduled = false;

  String? _readingError;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (_focus.hasFocus) return;
    final error =
        _reading.text.trim().isEmpty && !_submitted ? null : _validateReading();
    if (error != _readingError) setState(() => _readingError = error);
  }

  String? _validateReading() {
    if (_reading.text.trim().isEmpty) {
      return 'Enter the odometer reading for ${Formatters.date(_start)}.';
    }
    if (_value != null) return null;
    return double.tryParse(_reading.text.trim()) != null
        ? 'Enter a reading greater than 0 km.'
        : 'Use digits like 42150 or 42150.5.';
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _reading.dispose();
    _focus.dispose();
    super.dispose();
  }

  double? get _value {
    final text = _reading.text.trim();
    if (!RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d+)?$').hasMatch(text)) {
      return null;
    }
    final value = double.tryParse(text.replaceAll(',', ''));
    return value != null && value.isFinite && value > 0 ? value : null;
  }

  Future<void> _chooseDate() async {
    _focus.unfocus();
    final date = await showDatePicker(
        context: context,
        initialDate: _start,
        firstDate: DateTime(2000),
        lastDate: DateTime.now(),
        helpText: 'First day of your logbook');
    if (!mounted || date == null || DateUtils.isSameDay(date, _start)) return;
    setState(() {
      _start = date;
      _dateChanged = _reading.text.isNotEmpty;
      _reading.clear();
      _readingError = null;
      _submitted = false;
    });
  }

  Future<void> _addVehicle() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (route) => VehicleSetupFlow(
              onVehicleCreated: (vehicle) async {
                await widget.appState.addVehicle(vehicle);
                if (route.mounted) Navigator.pop(route);
              },
              onCancel: () => Navigator.pop(route),
            )));
    if (mounted) setState(() {});
  }

  Future<void> _submit() async {
    final value = _value;
    setState(() {
      _submitted = true;
      _readingError = _validateReading();
    });
    if (value == null) {
      _focus.requestFocus();
      return;
    }
    _focus.unfocus();
    if (!_confirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _confirmation.currentContext;
        if (target != null) Scrollable.ensureVisible(target, alignment: .5);
      });
      return;
    }
    HapticFeedback.mediumImpact();
    if (!widget.appState
        .startLogbookPeriod(startDate: _start, startingOdometer: value)) return;
    final closingDate =
        LogbookSchedule.day(_start, AppConstants.statutoryLogbookDays - 1);
    final vehicleName =
        widget.appState.primaryVehicle?.displayName ?? 'Vehicle';
    await LogbookStartedSheet.show(
      context,
      vehicleName: vehicleName,
      startDate: _start,
      closingDate: closingDate,
      startingOdometer: value,
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = widget.appState.primaryVehicle;
    final active = widget.appState.logbookPeriods.any((p) =>
        p.vehicleId == vehicle?.id && p.status == LogbookStatus.inProgress);
    final eligibility = vehicle == null
        ? null
        : VehicleClassificationEngine.eligibility(vehicle);
    final blocked = eligibility == VehicleTaxEligibility.nonCar;
    final needsCapacity = eligibility == VehicleTaxEligibility.needsCapacity;
    final previous = vehicle?.initialOdometer ?? 0;
    final start = Formatters.date(_start);
    final last =
        LogbookSchedule.day(_start, AppConstants.statutoryLogbookDays - 1);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AdaptiveActionPage(
        appBar: logbookAppBar(context, 'Set up logbook'),
        centerWhenFits: false,
        bottomAction: keyboardOpen
            ? null
            : FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: AppColor.ink,
                    foregroundColor: AppColor.onNavy,
                    minimumSize: const Size.fromHeight(56),
                    shape: RoundedRectangleBorder(borderRadius: R.controlR)),
                onPressed: vehicle == null
                    ? _addVehicle
                    : active || blocked
                        ? () => Navigator.maybePop(context)
                        : needsCapacity
                            ? () async {
                                final confirmed =
                                    await showVehicleCapacityDialog(
                                        context, vehicle);
                                if (confirmed != null &&
                                    mounted &&
                                    widget.appState.primaryVehicle?.id ==
                                        vehicle.id) {
                                  final saved = await widget.appState
                                      .updateVehicleCapacity(vehicle.id,
                                          payloadKg: confirmed.payload,
                                          seatingCapacity: confirmed.seats);
                                  if (mounted) {
                                    if (!saved)
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Could not save capacity. Try again.')));
                                    setState(() {});
                                  }
                                }
                              }
                            : _submit,
                child: Text(
                    vehicle == null
                        ? 'Add vehicle'
                        : active || blocked
                            ? 'Go back'
                            : needsCapacity
                                ? 'Check vehicle capacity'
                                : 'Start 12-week logbook',
                    textAlign: TextAlign.center,
                    style:
                        AppType.bodyStrong.copyWith(color: AppColor.onNavy))),
        bodyBuilder: (context, budget) {
          if (keyboardOpen && _focus.hasFocus && !_ensureVisibleScheduled) {
            _ensureVisibleScheduled = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _ensureVisibleScheduled = false;
              final field = _fieldKey.currentContext;
              if (mounted && field != null && _focus.hasFocus) {
                Scrollable.ensureVisible(field,
                    alignmentPolicy:
                        ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
              }
            });
          }
          return Padding(
              padding: const EdgeInsets.all(S.xl),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(
                          padding: const EdgeInsets.all(S.md),
                          decoration: BoxDecoration(
                              color: AppColor.brandTint,
                              borderRadius: R.controlR),
                          child: const Icon(AppIcons.vehicle,
                              color: AppColor.brand)),
                      const SizedBox(width: S.md),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            const Text('YOUR VEHICLE', style: AppType.eyebrow),
                            const SizedBox(height: S.xs),
                            Text(vehicle?.displayName ?? 'Add your vehicle',
                                style: AppType.cardTitle),
                          ])),
                    ]),
                    const SizedBox(height: S.xl),
                    if (vehicle == null)
                      const Text(
                          'Add the vehicle you’ll use to record your trips.',
                          style: AppType.body)
                    else if (active)
                      const Text(
                          'This vehicle already has a logbook in progress. Keep recording trips in that logbook.',
                          style: AppType.body)
                    else if (needsCapacity)
                      const Text(
                          'Confirm designed payload and seats including driver before starting a logbook.',
                          style: AppType.body)
                    else if (blocked)
                      const Text(
                          'This vehicle’s recorded payload or seating capacity exceeds the limit for this method. Check the vehicle details before continuing.',
                          style: AppType.body)
                    else ...[
                      _PeriodCard(
                          start: start,
                          end: Formatters.date(last),
                          onEdit: _chooseDate),
                      const SizedBox(height: S.sm),
                      const Text(
                          'Pick 12 weeks of typical driving. Record both work and personal trips.',
                          style: AppType.secondary),
                      const SizedBox(height: S.xxl),
                      LogbookSection('Starting odometer',
                          subtitle: _dateChanged
                              ? 'Start date changed. Enter the reading for $start.'
                              : 'Enter the total distance shown on your odometer on $start.'),
                      Padding(
                          key: _fieldKey,
                          padding: const EdgeInsets.only(bottom: S.sm),
                          child: Semantics(
                              label: 'Starting odometer in kilometres',
                              child: TextField(
                                  controller: _reading,
                                  focusNode: _focus,
                                  onTapOutside: (_) => _focus.unfocus(),
                                  onChanged: (_) {
                                    if (_dateChanged || _readingError != null) {
                                      setState(() {
                                        _dateChanged = false;
                                        _readingError = null;
                                      });
                                    }
                                  },
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  textInputAction: TextInputAction.done,
                                  scrollPadding: const EdgeInsets.all(S.huge),
                                  style: AppType.titleSmall
                                      .copyWith(fontFeatures: AppType.tabular),
                                  decoration: InputDecoration(
                                      hintText: '0',
                                      hintStyle: AppType.numericHint(
                                          AppType.titleSmall),
                                      filled: true,
                                      fillColor: AppColor.surface,
                                      contentPadding:
                                          const EdgeInsets.all(S.lg),
                                      border: OutlineInputBorder(
                                          borderRadius: R.controlR),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius: R.controlR,
                                          borderSide: const BorderSide(
                                              color: AppColor.line)),
                                      focusedBorder: OutlineInputBorder(
                                          borderRadius: R.controlR,
                                          borderSide: const BorderSide(
                                              color: AppColor.brand, width: 2)),
                                      suffixIcon: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text('km',
                                                style: AppType.bodyStrong),
                                            if (keyboardOpen)
                                              IconButton(
                                                  tooltip: 'Done',
                                                  onPressed: _focus.unfocus,
                                                  icon: const Icon(
                                                      LucideIcons.check,
                                                      color: AppColor.brand))
                                            else
                                              const SizedBox(width: S.lg),
                                          ]),
                                      errorMaxLines: 4,
                                      errorText: _readingError)))),
                      if (previous > 0 && previous.isFinite)
                        Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                                onPressed: () {
                                  _focus.unfocus();
                                  setState(() {
                                    _reading.text = previous
                                        .toString()
                                        .replaceFirst(RegExp(r'\.0$'), '');
                                    _dateChanged = false;
                                    _readingError = null;
                                  });
                                },
                                child: Text(
                                    'Use previous reading · ${previous == previous.roundToDouble() ? Formatters.odometer(previous) : previous} km',
                                    style: AppType.bodyStrong
                                        .copyWith(color: AppColor.brand)))),
                      const SizedBox(height: S.lg),
                      Material(
                          key: _confirmation,
                          color: _confirmed
                              ? AppColor.positiveTint
                              : AppColor.surface,
                          shape: RoundedRectangleBorder(
                              borderRadius: R.cardR,
                              side: BorderSide(
                                  color: _confirmed
                                      ? AppColor.positive
                                      : _submitted
                                          ? AppColor.critical
                                          : AppColor.line)),
                          child: CheckboxListTile(
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: S.md, vertical: S.sm),
                              activeColor: AppColor.positiveStrong,
                              value: _confirmed,
                              onChanged: (value) {
                                _focus.unfocus();
                                setState(() => _confirmed = value ?? false);
                              },
                              title: const Text(
                                  'I’ve checked the vehicle specs',
                                  style: AppType.bodyStrong),
                              subtitle: const Text(
                                  'It has a payload under 1,000 kg and seats up to 8 people, including the driver.',
                                  style: AppType.secondary))),
                      if (_submitted && !_confirmed)
                        Semantics(
                            liveRegion: true,
                            child: Padding(
                                padding: const EdgeInsets.only(top: S.sm),
                                child: Text(
                                    'Check the vehicle specs and tick the box to start.',
                                    style: AppType.secondary.copyWith(
                                        color: AppColor.criticalStrong)))),
                    ],
                  ]));
        });
  }
}

class _PeriodCard extends StatelessWidget {
  final String start;
  final String end;
  final VoidCallback onEdit;
  const _PeriodCard(
      {required this.start, required this.end, required this.onEdit});

  @override
  Widget build(BuildContext context) => Material(
      color: AppColor.surfaceNavy,
      borderRadius: R.cardR,
      child: InkWell(
          onTap: onEdit,
          borderRadius: R.cardR,
          child: Padding(
              padding: S.cardPad,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(LucideIcons.calendar,
                          color: AppColor.brandTintStrong, size: 20),
                      const SizedBox(width: S.sm),
                      Expanded(
                          child: Text('12-week logbook',
                              style: AppType.cardTitle
                                  .copyWith(color: AppColor.onNavy))),
                      const Icon(LucideIcons.pencil,
                          semanticLabel: 'Choose start date',
                          size: 18,
                          color: AppColor.onNavyMuted),
                    ]),
                    const Divider(height: S.xxxl, color: AppColor.navyLine),
                    Wrap(
                        spacing: S.xxl,
                        runSpacing: S.md,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          for (final item in [
                            ('Change start date', start),
                            ('Last day', end)
                          ])
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.$1,
                                      style: AppType.secondary.copyWith(
                                          color: AppColor.onNavyMuted)),
                                  const SizedBox(height: S.xs),
                                  Text(item.$2,
                                      style: AppType.bodyStrong
                                          .copyWith(color: AppColor.onNavy)),
                                ]),
                        ]),
                  ]))));
}
