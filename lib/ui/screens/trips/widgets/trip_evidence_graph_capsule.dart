import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle_expense.dart';
import '../../../../state/app_state.dart';
import '../../../../core/layout/viewport_budget.dart';
import '../../expenses/expense_detail_screen.dart';

class TripEvidenceGraphCapsule extends StatelessWidget {
  final Trip trip;
  final AppState appState;

  const TripEvidenceGraphCapsule({
    super.key,
    required this.trip,
    required this.appState,
  });

  @override
  Widget build(BuildContext context) {
    final jobRef = (trip.jobReference ?? '').trim();
    final isAutoGps = trip.evidenceSource == 'auto_telemetry';

    final activeExpenses = {
      for (final expense in appState.expenses)
        if (!expense.isDeleted) expense.id: expense
    };
    final linkedExpenses = <VehicleExpense>[];
    final seenDeductionIds = <String>{};
    for (final id in trip.linkedExpenseIds) {
      if (!seenDeductionIds.add(id)) continue;
      final expense = activeExpenses[id];
      if (expense != null) linkedExpenses.add(expense);
    }

    final corroborationExpenses = <VehicleExpense>[];
    final seenCorroborationIds = <String>{};
    for (final link in trip.evidenceLinks) {
      if (link.linkKind != EvidenceLinkKind.corroboration) continue;
      final id = link.expenseId;
      // A direct link takes precedence over an additional travel match.
      if (id == null ||
          seenDeductionIds.contains(id) ||
          !seenCorroborationIds.add(id)) continue;
      final expense = activeExpenses[id];
      if (expense != null) corroborationExpenses.add(expense);
    }

    if (linkedExpenses.isEmpty &&
        corroborationExpenses.isEmpty &&
        jobRef.isEmpty) {
      return const SizedBox.shrink();
    }

    final route = trip.shareRoute
        ? [trip.originAddress, trip.destinationAddress]
            .whereType<String>()
            .where((v) => v.trim().isNotEmpty)
            .join(' → ')
        : '';
    final nodes = [
      for (final expense in linkedExpenses)
        _ExpenseNodeCard(
            expense: expense, appState: appState, isCorroboration: false),
      for (final expense in corroborationExpenses)
        _ExpenseNodeCard(
            expense: expense, appState: appState, isCorroboration: true),
    ];
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
        decoration: BoxDecoration(
            color: AppColor.brandTint, borderRadius: BorderRadius.circular(26)),
        child: Column(children: [
          Text('Evidence Graph & Substantiation',
              style: AppType.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
              '${linkedExpenses.length} linked · ${corroborationExpenses.length} supporting',
              style: AppType.secondary),
          const SizedBox(height: 16),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                  color: AppColor.surfaceNavy,
                  borderRadius: BorderRadius.circular(20)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(LucideIcons.route,
                    color: AppColor.brandTintStrong, size: 21),
                const SizedBox(height: 6),
                Text(route.isEmpty ? 'Trip' : route,
                    style: AppType.bodyStrong.copyWith(color: AppColor.onNavy),
                    textAlign: TextAlign.center),
                Text(
                    '${Formatters.date(trip.date)} · ${Formatters.distance(trip.distanceKm)}',
                    style:
                        AppType.navLabel.copyWith(color: AppColor.onNavyMuted)),
                if (jobRef.isNotEmpty)
                  Text('Job Site / Reference: $jobRef',
                      style: AppType.navLabel
                          .copyWith(color: AppColor.brandTintStrong),
                      textAlign: TextAlign.center),
                if (isAutoGps)
                  Text('Auto-GPS Telemetry',
                      style: AppType.navLabel
                          .copyWith(color: AppColor.positiveTintStrong)),
              ])),
          if (nodes.isNotEmpty) _Branches(key: ValueKey(trip.id), nodes: nodes),
        ]));
  }
}

class _Branches extends StatefulWidget {
  const _Branches({super.key, required this.nodes});
  final List<_ExpenseNodeCard> nodes;
  @override
  State<_Branches> createState() => _BranchesState();
}

class _BranchesState extends State<_Branches> {
  int first = 0;
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final budget = ViewportBudget.fromConstraints(context, constraints);
        final count =
            (budget.maxWidth / budget.bodyScale / 102).floor().clamp(1, 4);
        final start =
            (first.clamp(0, widget.nodes.length - 1) ~/ count) * count;
        final visible = widget.nodes.skip(start).take(count).toList();
        return Column(children: [
          CustomPaint(
              size: Size(constraints.maxWidth, 48),
              painter:
                  _Fork([for (final node in visible) node.isCorroboration])),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final node in visible)
              Expanded(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: node))
          ]),
          if (widget.nodes.length > count)
            Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                      tooltip: 'Previous receipts',
                      onPressed: start == 0
                          ? null
                          : () => setState(() => first = start - count),
                      icon: const Icon(Icons.chevron_left)),
                  Text(
                      '${start + 1}–${start + visible.length} of ${widget.nodes.length}',
                      style: AppType.secondary),
                  IconButton(
                      tooltip: 'Next receipts',
                      onPressed: start + count >= widget.nodes.length
                          ? null
                          : () => setState(() => first = start + count),
                      icon: const Icon(Icons.chevron_right)),
                ])
        ]);
      });
}

class _Fork extends CustomPainter {
  const _Fork(this.supporting);
  final List<bool> supporting;
  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final h = size.height;
    for (final (i, proof) in supporting.indexed) {
      final end = size.width * (i + .5) / supporting.length;
      final brush = Paint()
        ..color = proof ? AppColor.inkSubtle : AppColor.brandBright
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(x, 0)
        ..cubicTo(x, h * .65, end, h * .35, end, h - 4);
      if (proof) {
        final metric = path.computeMetrics().first;
        for (double offset = 0; offset < metric.length; offset += 8) {
          canvas.drawPath(metric.extractPath(offset, offset + 3), brush);
        }
      } else {
        canvas.drawPath(path, brush);
      }
      canvas.drawCircle(
          Offset(end, h - 4), 3, brush..style = PaintingStyle.fill);
    }
    canvas.drawCircle(Offset(x, 1), 5, Paint()..color = AppColor.brandBright);
  }

  @override
  bool shouldRepaint(_Fork oldDelegate) =>
      !listEquals(oldDelegate.supporting, supporting);
}

class _ExpenseNodeCard extends StatelessWidget {
  final VehicleExpense expense;
  final AppState appState;
  final bool isCorroboration;

  const _ExpenseNodeCard({
    required this.expense,
    required this.appState,
    required this.isCorroboration,
  });

  @override
  Widget build(BuildContext context) {
    final isBunningsOrTools =
        expense.category == ExpenseCategory.toolsMaterials ||
            (expense.notes?.toLowerCase().contains('bunnings') ?? false) ||
            (expense.supplier?.toLowerCase().contains('bunnings') ?? false);
    final isFuel = expense.category == ExpenseCategory.fuel;
    final isService = expense.category == ExpenseCategory.maintenanceTyres;
    final iconData = isFuel
        ? LucideIcons.fuel
        : (isService
            ? LucideIcons.wrench
            : (isBunningsOrTools ? LucideIcons.hammer : LucideIcons.receipt));

    final supplier = expense.supplier?.trim() ?? '';
    final notes = expense.notes?.trim() ?? '';
    final merchantName = supplier.isNotEmpty
        ? supplier
        : (notes.isNotEmpty ? notes : expense.category.displayName);

    final hasSha256 = (expense.sha256Hash?.isNotEmpty ?? false) ||
        (expense.receiptAudit?.sha256Hash?.isNotEmpty ?? false);

    final currency = expense.currency ?? 'AUD';
    String money(double value) => currency == 'AUD'
        ? Formatters.currency(value)
        : '$currency ${value.toStringAsFixed(2)}';
    final color = isCorroboration ? AppColor.inkMuted : AppColor.brand;
    return Semantics(
        button: true,
        child: Material(
            color: AppColor.surface,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  ExpenseDetailScreen.show(context,
                      expense: expense, appState: appState);
                },
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                    child: Column(children: [
                      CircleAvatar(
                          radius: 17,
                          backgroundColor: isCorroboration
                              ? AppColor.surfaceMuted
                              : AppColor.brandTint,
                          child: Icon(iconData, size: 17, color: color)),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 28),
                          child: Text(merchantName,
                              style: AppType.navLabel
                                  .copyWith(fontWeight: FontWeight.w700),
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis)),
                      const SizedBox(height: 5),
                      Text(money(expense.amount),
                          style: AppType.bodyStrong,
                          textAlign: TextAlign.center),
                      if (expense.gstAmount case final gst? when gst > 0)
                        Text('GST ${money(gst)}',
                            style: AppType.navLabel,
                            textAlign: TextAlign.center),
                      Text(TimeOfDay.fromDateTime(expense.date).format(context),
                          style: AppType.navLabel),
                      const Divider(height: 18, color: AppColor.hairline),
                      Text(
                          isCorroboration
                              ? 'Corroboration · Travel Proof'
                              : 'Linked expense',
                          style: AppType.navLabel.copyWith(color: color),
                          textAlign: TextAlign.center),
                      if (hasSha256) ...[
                        const SizedBox(height: 6),
                        Text('SHA-256 recorded',
                            style: AppType.navLabel
                                .copyWith(color: AppColor.positiveInk),
                            textAlign: TextAlign.center)
                      ],
                    ])))));
  }
}
