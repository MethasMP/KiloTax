import '../../core/constants/app_constants.dart';
import '../../data/models/trip.dart';

/// Immutable real-time AUD tax-back estimate for a single [Trip].
class TripTaxBackEstimate {
  final String tripId;
  final double deductibleAud;
  final double estimatedTaxRefundAud;
  final double marginalTaxRate;
  final String methodBasis;
  final String headlineLabel;

  const TripTaxBackEstimate({
    required this.tripId,
    required this.deductibleAud,
    required this.estimatedTaxRefundAud,
    required this.marginalTaxRate,
    required this.methodBasis,
    required this.headlineLabel,
  });
}

/// Real-Time Tax-Back AUD Estimator for Australian tradies & sole traders.
/// Translates each logged trip into an immediate AUD deduction and estimated
/// tax refund under either the ATO Cents-per-Km or Logbook method.
class TripTaxBackService {
  static TripTaxBackEstimate estimateTrip({
    required Trip trip,
    required bool useLogbookMethod,
    double logbookBusinessPct = 0.0,
    double annualRunningCostsAud = 0.0,
    double annualTotalKm = 0.0,
    double marginalTaxRate = 0.325,
    double? centsPerKmRate,
  }) {
    final safeMarginalRate =
        marginalTaxRate.isFinite ? marginalTaxRate.clamp(0.0, 0.47) : 0.325;

    final businessKm = trip.businessDistanceKm;
    if (!trip.isBusiness ||
        trip.isDeleted ||
        !businessKm.isFinite ||
        businessKm <= 0.0) {
      return TripTaxBackEstimate(
        tripId: trip.id,
        deductibleAud: 0.0,
        estimatedTaxRefundAud: 0.0,
        marginalTaxRate: safeMarginalRate,
        methodBasis: 'Personal (Non-deductible)',
        headlineLabel: '\$0.00 (Personal)',
      );
    }

    double deductibleAud = 0.0;
    String methodBasis;

    if (!useLogbookMethod) {
      final cpkRate = centsPerKmRate ?? AppConstants.centsPerKmRate2026;
      deductibleAud = businessKm * cpkRate;
      methodBasis = 'Cents per km (\$${cpkRate.toStringAsFixed(2)}/km)';
    } else {
      final hasValidRunningCosts =
          annualRunningCostsAud.isFinite && annualRunningCostsAud > 0.0;
      final hasValidAnnualKm = annualTotalKm.isFinite && annualTotalKm > 0.0;

      if (hasValidRunningCosts && hasValidAnnualKm) {
        final costPerKm = annualRunningCostsAud / annualTotalKm;
        deductibleAud = businessKm * costPerKm;
        final safePct = logbookBusinessPct.isFinite
            ? logbookBusinessPct.clamp(0.0, 100.0)
            : 0.0;
        methodBasis = safePct > 0.0
            ? 'Logbook (${safePct.toStringAsFixed(0)}% bus. • \$${costPerKm.toStringAsFixed(2)}/km)'
            : 'Logbook (\$${costPerKm.toStringAsFixed(2)}/km)';
      } else {
        deductibleAud = 0.0;
        methodBasis = 'Logbook (Awaiting running costs & annual km)';
      }
    }

    final estimatedTaxRefundAud = deductibleAud * safeMarginalRate;
    final headlineLabel =
        '+\$${estimatedTaxRefundAud.toStringAsFixed(2)} est. tax back';

    return TripTaxBackEstimate(
      tripId: trip.id,
      deductibleAud: deductibleAud,
      estimatedTaxRefundAud: estimatedTaxRefundAud,
      marginalTaxRate: safeMarginalRate,
      methodBasis: methodBasis,
      headlineLabel: headlineLabel,
    );
  }
}
