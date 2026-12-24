import '../../data/models/vehicle.dart';

/// Tax eligibility is independent of the vehicle's artwork/body type.
enum VehicleTaxEligibility { eligibleCar, nonCar, needsCapacity }

/// ATO car methods require designed load <1000 kg AND fewer than nine
/// occupants (including the driver). Missing evidence is not confirmation.
class VehicleClassificationEngine {
  static const double maxCarPayloadKg = 1000.0;
  static const int maxCarSeatingCapacity = 8;

  static bool validPayload(double? value) =>
      value != null && value.isFinite && value > 0;
  static bool validSeating(int? value) => value != null && value > 0;

  static bool isOverOneTonnePayload(Vehicle vehicle) =>
      validPayload(vehicle.payloadKg) && vehicle.payloadKg! >= maxCarPayloadKg;

  static VehicleTaxEligibility eligibility(Vehicle vehicle) {
    if (isOverOneTonnePayload(vehicle) ||
        (validSeating(vehicle.seatingCapacity) &&
            vehicle.seatingCapacity! > maxCarSeatingCapacity)) {
      return VehicleTaxEligibility.nonCar;
    }
    if (validPayload(vehicle.payloadKg) &&
        validSeating(vehicle.seatingCapacity)) {
      return VehicleTaxEligibility.eligibleCar;
    }
    return VehicleTaxEligibility.needsCapacity;
  }

  static bool isCarForTaxPurposes(Vehicle vehicle) =>
      eligibility(vehicle) == VehicleTaxEligibility.eligibleCar;
  static bool isEligibleForCpk(Vehicle vehicle) => isCarForTaxPurposes(vehicle);

  static List<TaxMethod> allowedTaxMethods(Vehicle vehicle) =>
      switch (eligibility(vehicle)) {
        VehicleTaxEligibility.eligibleCar => const [
            TaxMethod.centsPerKm,
            TaxMethod.logbook
          ],
        VehicleTaxEligibility.nonCar => const [TaxMethod.actualExpenses],
        VehicleTaxEligibility.needsCapacity => const [],
      };

  static bool canSelectMethod(Vehicle vehicle, TaxMethod method) =>
      allowedTaxMethods(vehicle).contains(method);

  static bool canIllustrateCarMethods(Vehicle? vehicle) =>
      vehicle != null &&
      vehicle.taxMethod != TaxMethod.actualExpenses &&
      isCarForTaxPurposes(vehicle);

  /// Existing actual-cost records stay readable regardless of missing
  /// capacity, but a new statutory car-method claim requires both facts.
  static bool canIssueCarClaim(Vehicle vehicle) =>
      vehicle.taxMethod == TaxMethod.actualExpenses ||
      isCarForTaxPurposes(vehicle);

  static String? disqualificationReason(Vehicle vehicle) {
    if (isOverOneTonnePayload(vehicle)) {
      return 'Designed payload is 1,000 kg or more (not towing capacity).';
    }
    if (validSeating(vehicle.seatingCapacity) &&
        vehicle.seatingCapacity! > maxCarSeatingCapacity) {
      return 'Designed seating capacity is 9 or more, including the driver.';
    }
    if (eligibility(vehicle) == VehicleTaxEligibility.needsCapacity) {
      return 'Confirm designed payload and seats including driver before choosing a tax method.';
    }
    return null;
  }
}
