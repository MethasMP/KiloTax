import '../../widgets/ledger_summary.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_typography.dart' show AppType;
import '../../../data/models/trip.dart';
import '../../../services/engine/evidence_review_service.dart';
import '../../../state/app_state.dart';

class WorkflowTripEditor extends StatefulWidget {
  final AppState appState;
  final Trip trip;
  final TripClassification? initialClassification;
  const WorkflowTripEditor(
      {super.key,
      required this.appState,
      required this.trip,
      this.initialClassification});

  static Future<void> show(BuildContext context,
          {required AppState appState,
          required Trip trip,
          TripClassification? initialClassification}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => WorkflowTripEditor(
              appState: appState,
              trip: trip,
              initialClassification: initialClassification)));

  @override
  State<WorkflowTripEditor> createState() => _WorkflowTripEditorState();
}

class _WorkflowTripEditorState extends State<WorkflowTripEditor> {
  late final TextEditingController _purpose;
  late final TextEditingController _distance;
  late final TextEditingController _reason;
  late String _use;
  String? _job;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final trip = widget.trip;
    _purpose = TextEditingController(
        text: EvidenceReviewService.hasMeaningfulBusinessPurpose(trip.purpose)
            ? trip.purpose
            : '');
    _distance =
        TextEditingController(text: trip.businessDistanceKm.toStringAsFixed(2));
    _reason = TextEditingController(
        text: trip.review['allocationReason'] as String? ?? '');
    _use = switch (widget.initialClassification ?? trip.classification) {
      TripClassification.personal => 'Personal',
      TripClassification.business =>
        trip.isMixed && widget.initialClassification == null
            ? 'Mixed'
            : 'Business',
      TripClassification.unclassified => 'Not sure',
    };
    _job = trip.jobId;
  }

  @override
  void dispose() {
    _purpose.dispose();
    _distance.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final business = _use == 'Business' || _use == 'Mixed';
      final km = _use == 'Mixed'
          ? double.tryParse(_distance.text)
          : business
              ? widget.trip.distanceKm
              : 0.0;
      if (km == null ||
          (_use == 'Mixed' && (km <= 0 || km >= widget.trip.distanceKm))) {
        throw ArgumentError(
            'Enter a business distance greater than zero and less than the full trip.');
      }
      await widget.appState.reviewWorkflowTrip(
        tripId: widget.trip.id,
        classification: business
            ? TripClassification.business
            : _use == 'Personal'
                ? TripClassification.personal
                : TripClassification.unclassified,
        purpose: _purpose.text,
        businessKm: km,
        jobId: _job,
        allocationReason: _reason.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is ArgumentError
              ? '${error.message}'
              : 'Could not save. Your changes are still here; try again.';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final jobs = widget.appState.jobSites
        .where((j) => j.isActive || j.id == _job)
        .toList();
    final business = _use == 'Business' || _use == 'Mixed';
    return Scaffold(
      appBar: AppBar(title: const Text('Review trip')),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Semantics(
                          liveRegion: true,
                          child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(_error!,
                                  style: AppType.secondary.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error)))),
                    FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save review'))
                  ]))),
      body: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(20),
          children: [
            LedgerSummary(
                icon: Icons.route_rounded,
                heading: Text(trip.evidenceSource.startsWith('manual')
                    ? 'Entered manually'
                    : 'Captured automatically'),
                metrics: ['${trip.distanceKm.toStringAsFixed(2)} km recorded']),
            const SizedBox(height: 12),
            Text(
                '${trip.originAddress ?? 'Origin not recorded'} → ${trip.destinationAddress ?? 'Destination not recorded'}',
                style: AppType.bodyStrong),
            const SizedBox(height: 24),
            const Text('What was this trip for?', style: AppType.section),
            const SizedBox(height: 8),
            Wrap(
                spacing: 8,
                children: ['Business', 'Personal', 'Mixed', 'Not sure']
                    .map((use) => ChoiceChip(
                          label: Text(use),
                          selected: _use == use,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() => _use = use),
                        ))
                    .toList()),
            if (business) ...[
              const SizedBox(height: 16),
              if (trip.review['jobSuggested'] == true)
                const Text(
                    'Job suggested from a saved site. Confirm that it relates to this journey.'),
              DropdownButtonFormField<String>(
                initialValue: jobs.any((j) => j.id == _job) ? _job : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Job (optional)'),
                items: [
                  const DropdownMenuItem<String>(
                      value: null, child: Text('No specific job')),
                  ...jobs.map((j) => DropdownMenuItem(
                      value: j.id,
                      child: Text('${j.name} · ${j.clientName}',
                          overflow: TextOverflow.ellipsis)))
                ],
                onChanged:
                    _saving ? null : (value) => setState(() => _job = value),
              ),
              const SizedBox(height: 12),
              TextField(
                  controller: _purpose,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                      labelText: 'Business purpose',
                      hintText: 'Install switchboard for Smith renovation'),
                  maxLines: 3),
              const SizedBox(height: 12),
              const Text(
                  'Home-to-work travel and private detours need separate consideration. A job link or a store visit does not establish a tax deduction.'),
            ],
            if (_use == 'Mixed') ...[
              const SizedBox(height: 12),
              TextField(
                  controller: _distance,
                  enabled: !_saving,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: AppType.cardNumeric,
                  decoration: InputDecoration(
                      labelText: 'Business distance (km)',
                      hintText: '0',
                      hintStyle: AppType.numericHint(AppType.cardNumeric))),
              const SizedBox(height: 12),
              TextField(
                  controller: _reason,
                  enabled: !_saving,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Allocation explanation',
                      hintText: 'Private detour measured from the route…')),
              const Text(
                  'The remaining distance stays private. Original distance and odometer readings are preserved. Shared reports hide this mixed route.'),
            ],
            if (_use == 'Not sure')
              const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                      'Keep this in review. No business kilometres will be included until you decide.')),
            const SizedBox(height: 24),
          ]),
    );
  }
}
