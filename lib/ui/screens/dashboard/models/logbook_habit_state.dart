import '../../../../core/constants/app_constants.dart';
import '../../../../data/models/trip.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../services/engine/evidence_review_service.dart';

enum HabitWeekStatus {
  verified,
  active,
  needsReview,
  future,
}

enum HabitNextStepTone {
  brand,
  attention,
  positive,
}

enum HabitActionKind {
  fixTracking,
  closeLogbook,
  reviewPassive,
  recoverMissed,
  reviewRecords,
  ghostTrip,
  missedReceipt,
  startLogbook,
  allClear,
}

class LogbookHabitWeek {
  final int weekNumber;
  final HabitWeekStatus status;
  final double dayProgress;
  final int pendingTrips;

  const LogbookHabitWeek({
    required this.weekNumber,
    required this.status,
    required this.dayProgress,
    required this.pendingTrips,
  });
}

class HabitNextStep {
  final HabitActionKind kind;
  final HabitNextStepTone tone;
  final String title;
  final String durationBadge;

  const HabitNextStep({
    required this.kind,
    required this.tone,
    required this.title,
    required this.durationBadge,
  });
}

/// Truthful 12-week habit state derived from ATO logbook dates and actual
/// trip verification status, plus a single prioritized next-step action.
class LogbookHabitState {
  final bool isLogbook;
  final bool hasStarted;
  final int currentWeek;
  final int verifiedWeeks;
  final int streakWeeks;
  final bool isComplete;
  final int daysRemaining;
  final List<LogbookHabitWeek> weeks;
  final HabitNextStep nextStep;

  const LogbookHabitState({
    required this.isLogbook,
    required this.hasStarted,
    required this.currentWeek,
    required this.verifiedWeeks,
    required this.streakWeeks,
    required this.isComplete,
    required this.daysRemaining,
    required this.weeks,
    required this.nextStep,
  });

  factory LogbookHabitState.compute({
    required Vehicle? vehicle,
    required List<Trip> trips,
    required DateTime now,
    required bool isAutoTrackingHealthy,
    int pendingPassiveCount = 0,
    int reviewItemsCount = 0,
    int ghostTripsCount = 0,
    int missedReceiptsCount = 0,
  }) {
    final isLogbook = vehicle?.taxMethod == TaxMethod.logbook;
    final start = vehicle?.logbookStartDate;
    final hasStarted = isLogbook && start != null;
    final capDays = AppConstants.statutoryLogbookDays;

    var elapsedDays = 0;
    var currentWeek = 1;
    var isComplete = false;
    var daysRemaining = capDays;
    var missedPastTrips = 0;
    final weeks = <LogbookHabitWeek>[];

    if (hasStarted) {
      final startDay = DateTime(start.year, start.month, start.day);
      final today = DateTime(now.year, now.month, now.day);
      final rawElapsed = today.difference(startDay).inDays + 1;
      elapsedDays = rawElapsed.clamp(1, capDays);
      currentWeek = ((elapsedDays - 1) ~/ 7 + 1).clamp(1, 12);
      isComplete = rawElapsed >= capDays;
      daysRemaining = (capDays - elapsedDays).clamp(0, capDays);

      final vehicleTrips = trips
          .where((t) => !t.isDeleted && t.vehicleId == vehicle!.id)
          .toList();

      for (var w = 1; w <= 12; w++) {
        final wStart = startDay.add(Duration(days: (w - 1) * 7));
        final wEndExclusive = startDay.add(Duration(days: w * 7));
        final pendingInWeek = vehicleTrips.where((t) {
          if (t.date.isBefore(wStart) || !t.date.isBefore(wEndExclusive)) {
            return false;
          }
          if (t.classification == TripClassification.unclassified) return true;
          if (t.classification == TripClassification.business &&
              !EvidenceReviewService.hasMeaningfulBusinessPurpose(t.purpose)) {
            return true;
          }
          return false;
        }).length;

        if (w > currentWeek) {
          weeks.add(LogbookHabitWeek(
            weekNumber: w,
            status: HabitWeekStatus.future,
            dayProgress: 0.0,
            pendingTrips: 0,
          ));
        } else if (w == currentWeek && !isComplete) {
          final dayProgress = (((elapsedDays - 1) % 7) + 1) / 7.0;
          weeks.add(LogbookHabitWeek(
            weekNumber: w,
            status: HabitWeekStatus.active,
            dayProgress: dayProgress.clamp(0.15, 1.0),
            pendingTrips: pendingInWeek,
          ));
        } else {
          if (pendingInWeek > 0) {
            missedPastTrips += pendingInWeek;
          }
          weeks.add(LogbookHabitWeek(
            weekNumber: w,
            status: pendingInWeek > 0
                ? HabitWeekStatus.needsReview
                : HabitWeekStatus.verified,
            dayProgress: 1.0,
            pendingTrips: pendingInWeek,
          ));
        }
      }
    } else {
      for (var w = 1; w <= 12; w++) {
        weeks.add(LogbookHabitWeek(
          weekNumber: w,
          status: HabitWeekStatus.future,
          dayProgress: 0.0,
          pendingTrips: 0,
        ));
      }
    }

    final verifiedWeeks =
        weeks.where((w) => w.status == HabitWeekStatus.verified).length;
    var streakWeeks = 0;
    for (final w in weeks.reversed) {
      if (w.status == HabitWeekStatus.future ||
          w.status == HabitWeekStatus.active) {
        continue;
      }
      if (w.status == HabitWeekStatus.verified) {
        streakWeeks++;
      } else {
        break;
      }
    }

    final nextStep = _resolveNextStep(
      vehicle: vehicle,
      isLogbook: isLogbook,
      hasStarted: hasStarted,
      isComplete: isComplete,
      isAutoTrackingHealthy: isAutoTrackingHealthy,
      pendingPassiveCount: pendingPassiveCount,
      missedPastTrips: missedPastTrips,
      reviewItemsCount: reviewItemsCount,
      ghostTripsCount: ghostTripsCount,
      missedReceiptsCount: missedReceiptsCount,
    );

    return LogbookHabitState(
      isLogbook: isLogbook,
      hasStarted: hasStarted,
      currentWeek: currentWeek,
      verifiedWeeks: verifiedWeeks,
      streakWeeks: streakWeeks,
      isComplete: isComplete,
      daysRemaining: daysRemaining,
      weeks: weeks,
      nextStep: nextStep,
    );
  }

  static HabitNextStep _resolveNextStep({
    required Vehicle? vehicle,
    required bool isLogbook,
    required bool hasStarted,
    required bool isComplete,
    required bool isAutoTrackingHealthy,
    required int pendingPassiveCount,
    required int missedPastTrips,
    required int reviewItemsCount,
    required int ghostTripsCount,
    required int missedReceiptsCount,
  }) {
    if (isLogbook && !hasStarted) {
      return const HabitNextStep(
        kind: HabitActionKind.startLogbook,
        tone: HabitNextStepTone.brand,
        title: 'Start your 12-week logbook · Enter odometer',
        durationBadge: '20 sec',
      );
    }
    if (isLogbook && hasStarted && isComplete) {
      return const HabitNextStep(
        kind: HabitActionKind.closeLogbook,
        tone: HabitNextStepTone.brand,
        title: 'Enter your final odometer reading',
        durationBadge: '30 sec',
      );
    }
    if (pendingPassiveCount > 0) {
      return HabitNextStep(
        kind: HabitActionKind.reviewPassive,
        tone: HabitNextStepTone.brand,
        title:
            'Review $pendingPassiveCount ${pendingPassiveCount == 1 ? 'trip' : 'trips'}',
        durationBadge: '15 sec',
      );
    }
    if (missedPastTrips > 0) {
      return HabitNextStep(
        kind: HabitActionKind.recoverMissed,
        tone: HabitNextStepTone.attention,
        title:
            'Review $missedPastTrips ${missedPastTrips == 1 ? 'trip' : 'trips'} from earlier weeks',
        durationBadge: '10 sec',
      );
    }
    if (reviewItemsCount > 0) {
      return HabitNextStep(
        kind: HabitActionKind.reviewRecords,
        tone: HabitNextStepTone.brand,
        title:
            'Review $reviewItemsCount ${reviewItemsCount == 1 ? 'record' : 'records'}',
        durationBadge: '15 sec',
      );
    }
    if (vehicle != null && !isAutoTrackingHealthy) {
      return const HabitNextStep(
        kind: HabitActionKind.fixTracking,
        tone: HabitNextStepTone.attention,
        title: 'Fix auto-tracking so drives log themselves',
        durationBadge: '15 sec',
      );
    }
    if (ghostTripsCount > 0) {
      return const HabitNextStep(
        kind: HabitActionKind.ghostTrip,
        tone: HabitNextStepTone.attention,
        title: 'Add a trip for a recent receipt',
        durationBadge: '10 sec',
      );
    }
    if (missedReceiptsCount > 0) {
      return const HabitNextStep(
        kind: HabitActionKind.missedReceipt,
        tone: HabitNextStepTone.brand,
        title: 'Scan a missing receipt',
        durationBadge: '10 sec',
      );
    }
    return const HabitNextStep(
      kind: HabitActionKind.allClear,
      tone: HabitNextStepTone.positive,
      title: 'All trips reviewed',
      durationBadge: '',
    );
  }
}
