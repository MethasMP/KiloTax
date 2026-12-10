import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle_expense.dart';
import '../../../../state/app_state.dart';
import '../../../widgets/adaptive_row.dart';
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

    final linkedExpenses = <VehicleExpense>[];
    final seenDeductionIds = <String>{};
    for (final id in trip.linkedExpenseIds) {
      if (!seenDeductionIds.add(id)) continue;
      final expense = _findActiveExpense(id);
      if (expense != null) linkedExpenses.add(expense);
    }

    final corroborationExpenses = <VehicleExpense>[];
    final seenCorroborationIds = <String>{};
    for (final link in trip.evidenceLinks) {
      if (link.linkKind != EvidenceLinkKind.corroboration) continue;
      final id = link.expenseId;
      if (id == null || !seenCorroborationIds.add(id)) continue;
      final expense = _findActiveExpense(id);
      if (expense != null) corroborationExpenses.add(expense);
    }

    if (linkedExpenses.isEmpty &&
        corroborationExpenses.isEmpty &&
        jobRef.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColor.line),
        boxShadow: const [
          BoxShadow(
            color: AppColor.scrimSoft,
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdaptiveRow(
            children: [
              const Icon(LucideIcons.link,
                  size: 16, color: AppColor.surfaceNavy),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Evidence Graph & Substantiation',
                  style: AppType.bodyStrong.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Direct ATO audit chain linking trip telemetry to verified tax substantiation.',
            style: AppType.navLabel.copyWith(
              fontWeight: FontWeight.w400,
              height: 1.35,
            ),
          ),
          if (isAutoGps || jobRef.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (isAutoGps) _buildTelemetryChip(),
                if (jobRef.isNotEmpty) _buildJobReferenceChip(jobRef),
              ],
            ),
          ],
          if (linkedExpenses.isNotEmpty || corroborationExpenses.isNotEmpty)
            const SizedBox(height: 14),
          for (final expense in linkedExpenses)
            _ExpenseNodeCard(
              expense: expense,
              appState: appState,
              isCorroboration: false,
            ),
          for (final expense in corroborationExpenses)
            _ExpenseNodeCard(
              expense: expense,
              appState: appState,
              isCorroboration: true,
            ),
        ],
      ),
    );
  }

  VehicleExpense? _findActiveExpense(String id) {
    for (final expense in appState.expenses) {
      if (!expense.isDeleted && expense.id == id) {
        return expense;
      }
    }
    return null;
  }

  Widget _buildTelemetryChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColor.positiveTint,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColor.positiveTintStrong, width: 0.5),
      ),
      child: AdaptiveRow(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            LucideIcons.navigation,
            size: 13,
            color: AppColor.positiveStrong,
          ),
          const SizedBox(width: 6),
          Text(
            'Auto-GPS Telemetry',
            style: AppType.navLabel.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColor.positiveStrong,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobReferenceChip(String jobRef) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColor.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColor.line),
      ),
      child: AdaptiveRow(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            LucideIcons.briefcase,
            size: 13,
            color: AppColor.surfaceNavy,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Job Site / Reference: $jobRef',
              style: AppType.navLabel.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColor.ink,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Material(
        color: AppColor.surfaceSunken,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            HapticFeedback.selectionClick();
            ExpenseDetailScreen.show(
              context,
              expense: expense,
              appState: appState,
            );
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AdaptiveRow(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColor.line),
                    ),
                    child:
                        Icon(iconData, size: 18, color: AppColor.surfaceNavy),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          merchantName,
                          style: AppType.secondary.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColor.ink,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        AdaptiveRow(
                          children: [
                            Text(
                              '\$${expense.amount.toStringAsFixed(2)}',
                              style: AppType.navLabel.copyWith(
                                color: AppColor.surfaceNavy,
                              ),
                            ),
                            if (expense.gstAmount != null &&
                                expense.gstAmount! > 0) ...[
                              const SizedBox(width: 4),
                              Text(
                                '(incl. \$${expense.gstAmount!.toStringAsFixed(2)} GST)',
                                style: AppType.navLabel.copyWith(
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (isCorroboration || hasSha256) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (isCorroboration)
                                _buildBadge(
                                  icon: LucideIcons.route,
                                  label: 'Corroboration · Travel Proof',
                                  bgColor: AppColor.attentionTintSoft,
                                  borderColor: AppColor.attentionTintStrong,
                                  fgColor: AppColor.attentionInk,
                                ),
                              if (hasSha256)
                                _buildBadge(
                                  icon: LucideIcons.shieldCheck,
                                  label: 'SHA-256 Verified',
                                  bgColor: AppColor.positiveTint,
                                  borderColor: AppColor.positiveTintStrong,
                                  fgColor: AppColor.positiveStrong,
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 12,
                    color: AppColor.inkMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBadge({
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color borderColor,
    required Color fgColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 0.5),
      ),
      child: AdaptiveRow(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: fgColor),
          const SizedBox(width: 3),
          Text(
            label,
            style: AppType.navLabel.copyWith(
              fontWeight: FontWeight.w700,
              color: fgColor,
            ),
          ),
        ],
      ),
    );
  }
}
