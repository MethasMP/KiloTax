import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_expense.dart';

enum BasQuarter { q1JulSep, q2OctDec, q3JanMar, q4AprJun }

class BasSummary {
  final int g11Cents;
  final int label1bCents;
  final int includedLineCount;
  final int excludedCount;

  const BasSummary({
    required this.g11Cents,
    required this.label1bCents,
    required this.includedLineCount,
    required this.excludedCount,
  });

  double get g11Dollars => g11Cents / 100.0;
  double get label1bDollars => label1bCents / 100.0;

  Map<String, dynamic> toJson() => {
        'g11Cents': g11Cents,
        'label1bCents': label1bCents,
        'g11Dollars': g11Dollars,
        'label1bDollars': label1bDollars,
        'includedLineCount': includedLineCount,
        'excludedCount': excludedCount,
      };
}

class BasSummaryService {
  const BasSummaryService();

  /// Returns inclusive start and exclusive end dates for an ATO BAS quarter
  /// given the financial year string (e.g. '2025-26').
  static ({DateTime start, DateTime endExclusive}) quarterDateRange(
    String financialYear,
    BasQuarter quarter,
  ) {
    final startYear = int.parse(financialYear.split('-').first);
    switch (quarter) {
      case BasQuarter.q1JulSep:
        return (
          start: DateTime(startYear, 7, 1),
          endExclusive: DateTime(startYear, 10, 1),
        );
      case BasQuarter.q2OctDec:
        return (
          start: DateTime(startYear, 10, 1),
          endExclusive: DateTime(startYear + 1, 1, 1),
        );
      case BasQuarter.q3JanMar:
        return (
          start: DateTime(startYear + 1, 1, 1),
          endExclusive: DateTime(startYear + 1, 4, 1),
        );
      case BasQuarter.q4AprJun:
        return (
          start: DateTime(startYear + 1, 4, 1),
          endExclusive: DateTime(startYear + 1, 7, 1),
        );
    }
  }

  /// Computes ATO BAS G11 (non-capital purchases) and 1B (GST on purchases)
  /// using integer-cent arithmetic.
  BasSummary summarize({
    required List<VehicleExpense> expenses,
    Map<String, TaxMethod> vehicleMethods = const {},
    Map<String, bool> gstRegisteredByAbn = const {},
    DateTime? periodStart,
    DateTime? periodEndExclusive,
    TaxMethod? defaultVehicleMethod,
  }) {
    var g11Cents = 0;
    var label1bCents = 0;
    var includedLineCount = 0;
    var excludedCount = 0;

    for (final expense in expenses) {
      if (expense.isDeleted || expense.isVaultOnly) {
        excludedCount++;
        continue;
      }
      if ((expense.currency ?? 'AUD').toUpperCase() != 'AUD') {
        excludedCount++;
        continue;
      }
      if (periodStart != null && expense.date.isBefore(periodStart)) {
        continue;
      }
      if (periodEndExclusive != null &&
          !expense.date.isBefore(periodEndExclusive)) {
        continue;
      }

      final method = expense.vehicleId != null
          ? (vehicleMethods[expense.vehicleId!] ?? defaultVehicleMethod)
          : null;
      final isCpkCarExpense =
          method == TaxMethod.centsPerKm && expense.category.isCarExpense;
      if (isCpkCarExpense) {
        excludedCount++;
        continue;
      }

      final cleanAbn = expense.supplierAbn?.replaceAll(RegExp(r'\D'), '');
      final abrGstRegistered =
          cleanAbn != null && gstRegisteredByAbn.containsKey(cleanAbn)
              ? gstRegisteredByAbn[cleanAbn]
              : null;

      if (expense.allocations.isNotEmpty) {
        if (expense.allocationError != null) {
          excludedCount++;
          continue;
        }
        for (final line in expense.allocations) {
          if (line.purpose != AllocationPurpose.work) continue;
          final effectiveTaxCode = line.taxCode ??
              ((line.gstAmount ?? 0) > 0 ? TaxCode.gst : TaxCode.none);
          if (effectiveTaxCode == TaxCode.none) {
            excludedCount++;
            continue;
          }
          final grossCents = (line.amount * 100).round();
          final gstCents = abrGstRegistered == false
              ? 0
              : ((line.gstAmount ?? 0) * 100).round();
          g11Cents += grossCents;
          label1bCents += gstCents;
          includedLineCount++;
        }
      } else {
        final bp = expense.businessPercentage / 100.0;
        final grossCents = (expense.amount * bp * 100).round();
        final gstCents = abrGstRegistered == false
            ? 0
            : ((expense.gstAmount ?? 0) * bp * 100).round();
        final hasGst = gstCents > 0;
        if (!hasGst && expense.gstAmount == null) {
          // Include non-capital work purchases even if GST is 0 when explicitly recorded,
          // but skip unknown-tax unallocated items only if taxCode is NONE.
        }
        g11Cents += grossCents;
        label1bCents += gstCents;
        includedLineCount++;
      }
    }

    return BasSummary(
      g11Cents: g11Cents,
      label1bCents: label1bCents,
      includedLineCount: includedLineCount,
      excludedCount: excludedCount,
    );
  }
}
