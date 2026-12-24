import '../../../../services/vehicle/vehicle_classification_engine.dart';
import '../../../../services/engine/evidence_review_service.dart';
import '../trip_save.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/job_site.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../services/engine/trip_confidence_classifier.dart';
import '../../../../services/tracking/job_site_auto_learner.dart';
import '../../../../state/app_state.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';

/// Universal Evidence Batch Review alias so Logbook and CPK callers share one engine.
typedef EvidenceBatchReviewSheet = CpkBatchReviewSheet;

/// Meta Muse-Inspired "Structured Approval Sheet"
/// Separates high-confidence work travel (1-tap sign-off) from high-audit-risk drives (user decision card)
/// to respect user laziness without compromising legal tax compliance.
class CpkBatchReviewSheet extends StatefulWidget {
  final AppState appState;

  const CpkBatchReviewSheet({super.key, required this.appState});

  static Future<void> show(BuildContext context, AppState appState) {
    return AppBottomSheet.show(
      context,
      builder: (ctx) => CpkBatchReviewSheet(appState: appState),
    );
  }

  @override
  State<CpkBatchReviewSheet> createState() => _CpkBatchReviewSheetState();
}

class _CpkBatchReviewSheetState extends State<CpkBatchReviewSheet> {
  late Set<String> _selectedHighConfidenceIds;
  final TextEditingController _jobRefController = TextEditingController();

  TripClassificationContext _contextFor(Trip trip) {
    final vehicle = widget.appState.vehicles
            .where((v) => v.id == trip.vehicleId)
            .firstOrNull ??
        widget.appState.primaryVehicle;
    return TripClassificationContext(
      userProfile: widget.appState.userProfile,
      vehicle: vehicle,
      jobSites: widget.appState.jobSites,
      expenses: widget.appState.expenses,
      isVehicleBluetoothMatched:
          trip.review['vehicleBluetoothMatched'] == true ||
              trip.evidenceSource == 'native_bluetooth_auto',
    );
  }

  @override
  void initState() {
    super.initState();
    final pendingTrips = widget.appState.missingComplianceTrips;
    _selectedHighConfidenceIds = pendingTrips
        .where((t) =>
            TripConfidenceClassifier.assess(t, context: _contextFor(t))
                .isHighConfidence)
        .map((t) => t.id)
        .toSet();
  }

  @override
  void dispose() {
    _jobRefController.dispose();
    super.dispose();
  }

  bool _canShowCpk(Trip trip) {
    final vehicle = widget.appState.vehicles
        .where((v) => v.id == trip.vehicleId)
        .firstOrNull;
    return VehicleClassificationEngine.canIllustrateCarMethods(vehicle) &&
        vehicle?.taxMethod == TaxMethod.centsPerKm;
  }

  Future<void> _signOffHighConfidenceBatch(
      List<ClassifiedTripAssessment> highConfidenceList) async {
    HapticFeedback.heavyImpact();
    final isLogbook = !highConfidenceList
        .where((a) => _selectedHighConfidenceIds.contains(a.trip.id))
        .every((a) => _canShowCpk(a.trip));
    final rate = widget.appState.activeTaxRule.centsPerKmRate;
    final totalKm = highConfidenceList
        .where((a) => _selectedHighConfidenceIds.contains(a.trip.id))
        .fold(0.0, (sum, a) => sum + a.trip.distanceKm);
    final dollarClaimed = totalKm * rate;

    final jobRef = _jobRefController.text.trim().isNotEmpty
        ? _jobRefController.text.trim()
        : null;

    final selectedAssessments = highConfidenceList
        .where((a) => _selectedHighConfidenceIds.contains(a.trip.id))
        .toList();

    for (final assessment in selectedAssessments) {
      if (!EvidenceReviewService.hasMeaningfulBusinessPurpose(
          assessment.suggestedPurpose)) {
        await classifyTrip(context, widget.appState, assessment.trip,
            TripClassification.business);
        return;
      }
      final updated = assessment.trip.copyWith(
          classification: TripClassification.business,
          purpose: assessment.suggestedPurpose,
          jobReference: jobRef,
          review: {
            ...assessment.trip.review,
            'userConfirmedAt': DateTime.now().toUtc().toIso8601String(),
            'confirmationMethod': '1tap_batch_signoff',
            'evidenceSignals':
                assessment.evidenceSignals.map((s) => s.name).toList(),
          });
      if (!await saveTripFromUi(context, widget.appState, updated) ||
          !mounted) {
        return;
      }
      _selectedHighConfidenceIds.remove(updated.id);
    }

    final summaryMsg = isLogbook
        ? 'Signed off ${selectedAssessments.length} drives (+${totalKm.toStringAsFixed(0)} km)'
        : 'Signed off ${selectedAssessments.length} drives (+${Formatters.currency(dollarClaimed)})';

    AppToast.show(context, summaryMsg, isError: false);

    if (widget.appState.missingComplianceTrips.isEmpty) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _selectedHighConfidenceIds.clear();
      });
    }
  }

  Future<void> _resolveIndividualTrip(Trip trip,
      {required bool isBusiness, required String purpose}) async {
    HapticFeedback.mediumImpact();
    if (isBusiness &&
        !EvidenceReviewService.hasMeaningfulBusinessPurpose(purpose)) {
      await classifyTrip(
          context, widget.appState, trip, TripClassification.business);
    } else {
      final updated = trip.copyWith(
          classification: isBusiness
              ? TripClassification.business
              : TripClassification.personal,
          purpose: isBusiness ? purpose : 'Personal journey',
          jobReference: _jobRefController.text.trim().isEmpty
              ? null
              : _jobRefController.text.trim());
      if (!await saveTripFromUi(context, widget.appState, updated)) return;
    }
    if (!mounted) return;
    if (widget.appState.missingComplianceTrips.isEmpty) {
      Navigator.of(context).pop();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingTrips = widget.appState.missingComplianceTrips;
    final isLogbook = pendingTrips.isEmpty || !pendingTrips.every(_canShowCpk);
    final rate = widget.appState.activeTaxRule.centsPerKmRate;

    final assessments = pendingTrips
        .map((t) => TripConfidenceClassifier.assess(t, context: _contextFor(t)))
        .toList();
    final activeVehicleId = widget.appState.primaryVehicle?.id;
    final siteSuggestions = JobSiteAutoLearner.suggest(
      trips: activeVehicleId == null
          ? widget.appState.trips
          : widget.appState.trips
              .where((t) => t.vehicleId == activeVehicleId)
              .toList(),
      existingSites: widget.appState.jobSites,
      userProfile: widget.appState.userProfile,
    );
    final highConfidence =
        assessments.where((a) => a.isHighConfidence).toList();
    final requiresDecision =
        assessments.where((a) => !a.isHighConfidence).toList();

    final selectedHighConfidenceKm = highConfidence
        .where((a) => _selectedHighConfidenceIds.contains(a.trip.id))
        .fold(0.0, (sum, a) => sum + a.trip.distanceKm);
    final selectedHighConfidenceDollars = selectedHighConfidenceKm * rate;

    return LayoutBuilder(
      builder: (context, constraints) => Container(
        height:
            constraints.hasBoundedHeight ? constraints.maxHeight * 0.90 : 660.0,
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        decoration: const BoxDecoration(
          color: AppColor.canvas,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColor.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColor.positiveTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.shieldCheck,
                      color: AppColor.positive, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Smart Trip Verification',
                        style: AppType.section.copyWith(
                          fontWeight: FontWeight.w900,
                          color: AppColor.surfaceNavy,
                          letterSpacing: -0.3,
                        ),
                      ),
                      Text(
                        '${pendingTrips.length} drives pending review',
                        style: AppType.navLabel.copyWith(
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon:
                      const Icon(Icons.close_rounded, color: AppColor.inkMuted),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColor.line),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.tag,
                      size: 16, color: AppColor.inkMuted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _jobRefController,
                      style: AppType.secondary.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColor.ink,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText:
                            'Job / Client Reference (Optional, e.g. Job #402)',
                        hintStyle: AppType.secondary,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                children: [
                  if (siteSuggestions.isNotEmpty) ...[
                    Container(
                      key: const ValueKey('auto_learn_job_site_banner'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColor.positiveTint,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColor.positive.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.mapPin,
                            size: 18,
                            color: AppColor.positive,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Save "${siteSuggestions.first.name}" as Job Site?',
                                  style: AppType.secondary.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColor.surfaceNavy,
                                  ),
                                ),
                                Text(
                                  'Visited ${siteSuggestions.first.visitCount} work trips. Auto-approves future drives.',
                                  style: AppType.navLabel.copyWith(
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            key: const ValueKey('btn_save_suggested_job_site'),
                            onPressed: () async {
                              final s = siteSuggestions.first;
                              await widget.appState.addJobSite(
                                JobSite(
                                  name: s.name,
                                  address: s.address,
                                  latitude: s.latitude,
                                  longitude: s.longitude,
                                ),
                              );
                              if (mounted) {
                                setState(() {});
                              }
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColor.positive,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(48, 48),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            child: Text(
                              'Save Site',
                              style: AppType.secondary.copyWith(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (highConfidence.isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(LucideIcons.shieldCheck,
                                size: 14, color: AppColor.positive),
                            const SizedBox(width: 6),
                            Text(
                              'CONFIRMED WORK DRIVES (READY)',
                              style: AppType.eyebrow.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColor.positive,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${highConfidence.length} trips',
                          style: AppType.navLabel,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColor.surfaceNavy, AppColor.surfaceNavy],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isLogbook
                                        ? 'LOGBOOK BATCH IMPACT'
                                        : 'BATCH CLAIM VALUE',
                                    style: AppType.eyebrow.copyWith(
                                      color: AppColor.line,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isLogbook
                                        ? '+${selectedHighConfidenceKm.toStringAsFixed(0)} km'
                                        : '+${Formatters.currency(selectedHighConfidenceDollars)}',
                                    style: AppType.title.copyWith(
                                      color: AppColor.positiveBright,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(
                                height: 48,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColor.positive,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 48),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    elevation: 0,
                                  ),
                                  onPressed:
                                      _selectedHighConfidenceIds.isNotEmpty
                                          ? () => _signOffHighConfidenceBatch(
                                              highConfidence)
                                          : null,
                                  icon: const Icon(LucideIcons.checkCheck,
                                      size: 16),
                                  label: Text(
                                    'Approve All (${_selectedHighConfidenceIds.length})',
                                    style: AppType.secondary.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...highConfidence.map((assessment) {
                      final isSelected = _selectedHighConfidenceIds
                          .contains(assessment.trip.id);
                      final tripVal = assessment.trip.distanceKm * rate;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? AppColor.positive.withValues(alpha: 0.5)
                                : AppColor.line,
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Checkbox.adaptive(
                                  value: isSelected,
                                  activeColor: AppColor.positive,
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == true) {
                                        _selectedHighConfidenceIds
                                            .add(assessment.trip.id);
                                      } else {
                                        _selectedHighConfidenceIds
                                            .remove(assessment.trip.id);
                                      }
                                    });
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        Formatters.dateTime(
                                            assessment.trip.date),
                                        style: AppType.navLabel.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        isLogbook
                                            ? '+${assessment.trip.distanceKm.toStringAsFixed(1)} km'
                                            : '+${Formatters.currency(tripVal)}',
                                        style: AppType.secondary.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: AppColor.positive,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${assessment.trip.originAddress ?? "Origin"} → ${assessment.trip.destinationAddress ?? "Destination"}',
                                    style: AppType.secondary.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColor.surfaceNavy,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${Formatters.distance(assessment.trip.distanceKm)} • ${assessment.decisionReason}',
                                    style: AppType.navLabel.copyWith(
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                  ],
                  if (requiresDecision.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(LucideIcons.alertTriangle,
                            size: 14, color: AppColor.attentionStrong),
                        const SizedBox(width: 6),
                        Text(
                          'NEEDS YOUR CONFIRMATION',
                          style: AppType.eyebrow.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColor.attentionStrong,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...requiresDecision.map((assessment) {
                      final tripVal = assessment.trip.distanceKm * rate;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border:
                              Border.all(color: AppColor.attentionTintStrong),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.02),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColor.attentionTint,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    Formatters.dateTime(assessment.trip.date),
                                    style: AppType.navLabel.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: AppColor.attentionStrong,
                                    ),
                                  ),
                                ),
                                Text(
                                  isLogbook
                                      ? '+${assessment.trip.distanceKm.toStringAsFixed(1)} km'
                                      : '+${Formatters.currency(tripVal)}',
                                  style: AppType.secondary.copyWith(
                                    fontWeight: FontWeight.w900,
                                    color: AppColor.surfaceNavy,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${assessment.trip.originAddress ?? "Origin"} → ${assessment.trip.destinationAddress ?? "Destination"}',
                              style: AppType.secondary.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColor.surfaceNavy,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${Formatters.distance(assessment.trip.distanceKm)} • ${assessment.decisionReason}',
                              style: AppType.navLabel.copyWith(
                                fontWeight: FontWeight.w400,
                                color: AppColor.attentionInk,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColor.positiveTint,
                                      foregroundColor: AppColor.positive,
                                      elevation: 0,
                                      minimumSize: const Size(0, 48),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        side: const BorderSide(
                                            color: AppColor.positive),
                                      ),
                                    ),
                                    icon:
                                        const Icon(LucideIcons.check, size: 14),
                                    label: Text(
                                      'Claim Work Trip',
                                      style: AppType.navLabel.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: AppColor.positive,
                                      ),
                                    ),
                                    onPressed: () => _resolveIndividualTrip(
                                      assessment.trip,
                                      isBusiness: true,
                                      purpose: assessment.suggestedPurpose,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColor.inkMuted,
                                      minimumSize: const Size(0, 48),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10)),
                                      side: const BorderSide(
                                          color: AppColor.line),
                                    ),
                                    icon:
                                        const Icon(LucideIcons.home, size: 14),
                                    label: Text(
                                      'Personal',
                                      style: AppType.navLabel.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    onPressed: () => _resolveIndividualTrip(
                                      assessment.trip,
                                      isBusiness: false,
                                      purpose: 'Personal journey',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
