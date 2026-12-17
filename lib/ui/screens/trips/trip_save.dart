import 'package:flutter/material.dart';
import '../../../data/models/trip.dart';
import '../../../services/engine/evidence_review_service.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_toast.dart';
import '../workflow/workflow_trip_editor.dart';

Future<bool> saveTripFromUi(
    BuildContext context, AppState state, Trip trip) async {
  final saved = await state.saveTripChecked(trip);
  if (!saved && context.mounted) {
    AppToast.show(context, 'Trip not saved. Check the details and try again.',
        isError: true);
  }
  return saved;
}

Future<void> classifyTrip(BuildContext context, AppState state, Trip trip,
    TripClassification target) async {
  if (trip.review.isNotEmpty ||
      (target == TripClassification.business &&
          !EvidenceReviewService.hasMeaningfulBusinessPurpose(trip.purpose))) {
    await WorkflowTripEditor.show(context,
        appState: state, trip: trip, initialClassification: target);
    return;
  }
  await saveTripFromUi(
      context,
      state,
      trip.copyWith(
          classification: target,
          purpose: target == TripClassification.personal
              ? 'Personal'
              : trip.purpose));
}
