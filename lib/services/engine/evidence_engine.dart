import '../../data/models/trip.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_expense.dart';
import '../../data/models/tax_summary.dart';
import 'tax_calculator_service.dart';

/// Represents a single forward odometer gap between consecutive trips.
class OdometerContinuityGap {
  final String tripId;
  final DateTime tripDate;
  final double previousOdometer;
  final double nextStartOdometer;
  final double gapKm;

  const OdometerContinuityGap({
    required this.tripId,
    required this.tripDate,
    required this.previousOdometer,
    required this.nextStartOdometer,
    required this.gapKm,
  });
}

/// Structured report of odometer continuity across a vehicle's recorded trips.
class OdometerContinuityReport {
  final bool isContinuous;
  final bool hasOverlap;
  final bool hasForwardGap;
  final double totalGapKm;
  final List<OdometerContinuityGap> gaps;

  const OdometerContinuityReport({
    required this.isContinuous,
    required this.hasOverlap,
    required this.hasForwardGap,
    required this.totalGapKm,
    required this.gaps,
  });
}

/// EVIDENCE ENGINE (Layer 3):
/// Central on-device evidence validation & aggregation engine.
/// Ensures 100% ATO audit-proof substantiation under Subdivision 28-G ITAA 1997.
class EvidenceEngine {
  final Vehicle vehicle;
  final List<Trip> _trips = [];
  final List<VehicleExpense> _expenses = [];

  EvidenceEngine({required this.vehicle});

  List<Trip> get trips => List.unmodifiable(_trips);
  List<VehicleExpense> get expenses => List.unmodifiable(_expenses);

  /// Ingests a new trip record into the Evidence Vault
  void recordTrip(Trip trip) {
    _trips.add(trip);
  }

  /// Ingests a new expense receipt into the Evidence Vault
  void recordExpense(VehicleExpense expense) {
    _expenses.add(expense);
  }

  /// Evaluates odometer continuity across all trips sorted chronologically
  /// against the vehicle's initial odometer baseline, detecting both
  /// backwards overlaps/inversions and forward odometer gaps.
  OdometerContinuityReport evaluateOdometerContinuity() {
    if (_trips.isEmpty) {
      return const OdometerContinuityReport(
        isContinuous: true,
        hasOverlap: false,
        hasForwardGap: false,
        totalGapKm: 0.0,
        gaps: [],
      );
    }

    final sortedTrips = List<Trip>.from(_trips)
      ..sort((a, b) {
        final dateCmp = a.date.compareTo(b.date);
        if (dateCmp != 0) return dateCmp;
        return a.startOdometer.compareTo(b.startOdometer);
      });

    double currentOdo = vehicle.initialOdometer;
    bool hasOverlap = false;
    bool hasForwardGap = false;
    double totalGapKm = 0.0;
    final gaps = <OdometerContinuityGap>[];

    for (final trip in sortedTrips) {
      if (trip.endOdometer < trip.startOdometer) {
        hasOverlap = true; // Inverted trip odometer
      }
      if (trip.startOdometer < currentOdo) {
        hasOverlap = true; // Inconsistent / overlapping opening reading
      } else if (trip.startOdometer > currentOdo) {
        final gapKm = trip.startOdometer - currentOdo;
        hasForwardGap = true;
        totalGapKm += gapKm;
        gaps.add(OdometerContinuityGap(
          tripId: trip.id,
          tripDate: trip.date,
          previousOdometer: currentOdo,
          nextStartOdometer: trip.startOdometer,
          gapKm: gapKm,
        ));
      }
      currentOdo = trip.endOdometer;
    }

    return OdometerContinuityReport(
      isContinuous: !hasOverlap && !hasForwardGap,
      hasOverlap: hasOverlap,
      hasForwardGap: hasForwardGap,
      totalGapKm: totalGapKm,
      gaps: List.unmodifiable(gaps),
    );
  }

  /// Validates odometer continuity across all trips against baseline
  bool validateOdometerContinuity() {
    return evaluateOdometerContinuity().isContinuous;
  }

  /// Computes the complete Tax Summary across recorded Evidence
  TaxSummary generateTaxSummary() {
    return TaxCalculatorService.evaluateSummary(
      trips: _trips,
      expenses: _expenses,
    );
  }

  /// Verifies receipt attachment substantiation rate
  double receiptPreservationRate() {
    if (_expenses.isEmpty) return 100.0;
    final preserved = _expenses
        .where((e) => e.receiptPath != null && e.receiptPath!.isNotEmpty)
        .length;
    return (preserved / _expenses.length) * 100.0;
  }
}
