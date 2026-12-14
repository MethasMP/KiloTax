import 'package:flutter/material.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/logbook_period.dart';
import '../../../data/models/logbook_schedule.dart';
import '../../../data/models/tax_summary.dart';
import '../../../state/app_state.dart';
import 'logbook_setup_screen.dart';
import '../workflow/workflow_trip_editor.dart';
import '../../../services/engine/evidence_review_service.dart';
import 'widgets/logbook_design.dart';

class LogbookHomeOverview extends StatelessWidget {
  final AppState state;
  final TaxSummary summary;
  final VoidCallback logTrip, addReceipt;
  final List<({String label, VoidCallback open})> findings;
  final String? reviewStatus;
  final VoidCallback? reviewEvidence;
  const LogbookHomeOverview(
      {super.key,
      required this.state,
      required this.summary,
      required this.logTrip,
      required this.addReceipt,
      this.findings = const [],
      this.reviewStatus,
      this.reviewEvidence});
  @override
  Widget build(BuildContext context) {
    final p = state.selectedLogbook;
    final time = p == null ? null : LogbookSchedule(p, DateTime.now());
    final saved = time?.saved == true;
    final stale = p != null &&
        [LogbookStatus.invalidated, LogbookStatus.expired5Years]
            .contains(p.status);
    final ready = time?.due == true;
    final finalWeek = time?.finalWeek == true;
    final title = stale
        ? 'Start a new period'
        : p == null
            ? 'Start your 12-week logbook'
            : saved
                ? 'Logbook saved'
                : ready
                    ? 'Record your closing odometer'
                    : finalWeek
                        ? 'Final week'
                        : 'Week ${time!.week} of ${time.weeks}';
    final pct =
        state.savedWorkUseFor(p?.vehicleId, state.activeTaxRule.financialYear);
    final basis = p != null &&
        !stale &&
        saved &&
        pct != null &&
        (summary.totalRunningExpenses > 0 || summary.totalDirectDeductions > 0);
    final workUse = pct ?? 0.0;
    final running = summary.totalRunningExpenses;
    final direct = summary.totalDirectDeductions;
    final amount = running * workUse / 100 + direct;
    final periodAction = stale || p == null
        ? 'Enter opening odometer'
        : saved
            ? 'View saved period'
            : ready
                ? 'Enter closing reading'
                : finalWeek
                    ? 'View finish checklist'
                    : 'View period';
    final guidance = stale
        ? 'Choose a new representative period.'
        : p == null
            ? 'Start with the date and your dashboard odometer reading.'
            : saved
                ? 'Your period is saved. Keep adding trips and receipts.'
                : ready
                    ? 'Review your trips and closing odometer before saving.'
                    : finalWeek
                        ? 'Keep logging through the last day, then record your closing odometer.'
                        : 'Record work trips and their purpose as you go.';
    void openPeriod() {
      if (p == null || stale) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/logbook/setup'),
            builder: (_) => LogbookSetupScreen(appState: state),
          ),
        );
        return;
      }
      showDialog<void>(
          context: context, builder: (_) => _PeriodDialog(state: state, p: p));
    }

    final entries = state.trips
        .where((t) =>
            p != null &&
            !t.isDeleted &&
            t.vehicleId == p.vehicleId &&
            !t.date.isBefore(LogbookSchedule.day(p.startDate)) &&
            t.date.isBefore(LogbookSchedule.day(time!.lastDay, 1)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final latest = entries.firstOrNull;
    final work =
        entries.fold<double>(0, (total, t) => total + t.businessDistanceKm);
    final starting = p == null || stale;
    final collecting = !starting && !ready && !saved;
    final heroTitle = saved && !stale
        ? '${Formatters.percentage(p!.certifiedBusinessPercentage!)} work use'
        : title;
    final detail = starting
        ? 'Keep the dashboard reading from the day you start. You’ll use it again when you close the period.'
        : saved
            ? '${Formatters.distance((p.endOdometer! - p.startOdometer) * p.certifiedBusinessPercentage! / 100)} for work out of ${Formatters.distance(p.endOdometer! - p.startOdometer)} travelled in this period.'
            : ready
                ? 'Enter the dashboard reading for ${Formatters.date(time!.lastDay)}. Your opening reading was ${Formatters.odometer(p.startOdometer)} km.'
                : latest == null
                    ? 'Opening reading saved · ${Formatters.odometer(p.startOdometer)} km. Record through ${Formatters.date(time!.lastDay)}.'
                    : '${Formatters.distance(work)} recorded for work in this period';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
            color: AppColor.surfaceNavy,
            borderRadius: BorderRadius.circular(20)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.folder_outlined,
                color: AppColor.onNavyMuted, size: 20),
            const SizedBox(width: 8),
            Expanded(
                child: Text('Vehicle logbook',
                    style: AppType.bodyStrong
                        .copyWith(color: AppColor.onNavyMuted))),
          ]),
          const SizedBox(height: 20),
          Semantics(
              header: true,
              child: Text(heroTitle,
                  style: AppType.title.copyWith(color: AppColor.onNavy))),
          const SizedBox(height: 8),
          Text(detail,
              style: AppType.body.copyWith(color: AppColor.onNavyMuted)),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: collecting ? logTrip : openPeriod,
              child: Text(collecting
                  ? (latest == null ? 'Record first trip' : 'Record trip')
                  : periodAction)),
        ]),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 4, children: [
        if (!collecting)
          OutlinedButton.icon(
              onPressed: logTrip,
              icon: const Icon(Icons.add_road),
              label: const Text('Log trip')),
        OutlinedButton(onPressed: addReceipt, child: const Text('Add receipt'))
      ]),
      if (collecting && latest != null)
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Latest trip · ${Formatters.date(latest.date)}'),
            subtitle: Text([
              if ((latest.destinationAddress ?? '').isNotEmpty)
                latest.destinationAddress!,
              Formatters.distance(latest.distanceKm),
              if (latest.isBusiness &&
                  !EvidenceReviewService.hasMeaningfulBusinessPurpose(
                      latest.purpose))
                'Add a business purpose'
            ].join(' · ')),
            onTap: () => WorkflowTripEditor.show(context,
                trip: latest, appState: state)),
      if (collecting) ...[
        const SizedBox(height: 12),
        LogbookPanel(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              const Text('Recording period', style: AppType.section),
              if (time != null && !stale) ...[
                const SizedBox(height: 8),
                if (time.weeks == 12)
                  Semantics(
                      label: 'Calendar progress: $title',
                      excludeSemantics: true,
                      child: Row(children: [
                        for (var i = 0; i < 12; i++)
                          Expanded(
                              child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 1),
                                  child: LinearProgressIndicator(
                                      minHeight: 8,
                                      borderRadius: BorderRadius.circular(3),
                                      color: AppColor.brand,
                                      backgroundColor: AppColor.surfaceSunken,
                                      value: saved || ready
                                          ? 1.0
                                          : ((LogbookSchedule.between(
                                                          p.startDate,
                                                          time.today) +
                                                      1 -
                                                      i * 7) /
                                                  7)
                                              .clamp(0.0, 1.0)))),
                      ])),
                if (!saved && !ready)
                  Text(
                      '${LogbookSchedule.between(time.today, time.lastDay)} days remaining',
                      style: AppType.secondary),
                const SizedBox(height: 8),
                Text(
                    '${Formatters.date(p.startDate)} – ${Formatters.date(time.lastDay)}',
                    style: AppType.secondary)
              ],
              const SizedBox(height: 8),
              Text(guidance, style: AppType.secondary),
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                      onPressed: openPeriod, child: Text(periodAction))),
            ])),
      ],
      const SizedBox(height: 12),
      if (basis) ...[
        Text(
            'Estimated car deduction · FY ${state.activeTaxRule.financialYear}',
            style: AppType.secondary),
        Text(Formatters.currency(amount), style: AppType.title),
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
                onPressed: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                            title: const Text('How this is calculated'),
                            content: Text(
                                '${Formatters.currency(running)} in eligible running expenses × ${Formatters.percentage(workUse)} work use, plus ${Formatters.currency(direct)} in direct deductions. This is an estimated deduction, not a tax refund.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Close'))
                            ])),
                child: Text(
                    '${Formatters.percentage(workUse)} work use · View calculation'))),
        const SizedBox(height: 12),
      ],
      for (final item in findings.take(1))
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(item.label),
            trailing: const Icon(Icons.chevron_right),
            onTap: item.open),
      if (findings.length > 1)
        TextButton(
            onPressed: reviewEvidence,
            child: Text('View all ${findings.length} records to check')),
      if (reviewStatus != null) Text(reviewStatus!, style: AppType.secondary),
    ]);
  }
}

class _PeriodDialog extends StatefulWidget {
  final AppState state;
  final LogbookPeriod p;
  const _PeriodDialog({required this.state, required this.p});
  @override
  State<_PeriodDialog> createState() => _PeriodDialogState();
}

class _PeriodDialogState extends State<_PeriodDialog> {
  String reading = '', error = '';
  bool checked = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.p, schedule = LogbookSchedule(p, DateTime.now());
    final end = Formatters.date(schedule.lastDay);
    return AlertDialog(
        scrollable: true,
        title: Text(schedule.saved
            ? 'Saved logbook'
            : schedule.due
                ? 'Review and finish'
                : 'Your logbook period'),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${Formatters.date(p.startDate)} – $end'),
              Text(
                  'Opening odometer: ${Formatters.odometer(p.startOdometer)} km'),
              if (schedule.saved) ...[
                Text(
                    'Closing odometer: ${Formatters.odometer(p.endOdometer!)} km'),
                Text(
                    'Saved work use: ${Formatters.percentage(p.certifiedBusinessPercentage!)}')
              ],
              if (!schedule.saved) ...[
                const SizedBox(height: 12),
                const Text(
                    'Check the date, destination, purpose and odometer readings for each work trip.'),
                if (schedule.due) ...[
                  TextField(
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: AppType.cardNumeric,
                      onChanged: (v) => reading = v,
                      decoration: InputDecoration(
                          labelText: 'Closing odometer (km)',
                          hintText: '0',
                          hintStyle: AppType.numericHint(AppType.cardNumeric),
                          helperText: 'Dashboard reading on $end')),
                  CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: checked,
                      onChanged: (v) => setState(() => checked = v ?? false),
                      title: const Text(
                          'I checked the entries and this period reflects my usual driving.')),
                  if (error.isNotEmpty)
                    Text(error,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  FilledButton(
                      onPressed: !checked
                          ? null
                          : () {
                              final result = widget.state.finishReviewedLogbook(
                                  p.id,
                                  double.tryParse(
                                          reading.replaceAll(',', '')) ??
                                      double.nan);
                              if (result == null) {
                                Navigator.pop(context);
                              } else {
                                setState(() => error = result);
                              }
                            },
                      child: const Text('Save logbook period')),
                  TextButton(
                      onPressed: () {
                        if (widget.state.extendOpenLogbook(p.id)) {
                          Navigator.pop(context);
                        }
                      },
                      child: const Text('Extend by one week'))
                ] else
                  Text('Keep recording through $end.')
              ]
            ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'))
        ]);
  }
}
