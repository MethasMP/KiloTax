import 'package:flutter/foundation.dart';

import '../../data/models/trade_persona.dart';
import '../../data/models/trip.dart';
import '../../data/models/vehicle_expense.dart';
import '../tracking/trade_poi_resolver.dart';

/// A work trip to a trade supplier or fuel station that has no matching
/// linked or temporally nearby receipt in the expense ledger.
@immutable
class MissedReceiptCandidate {
  final String id;
  final Trip trip;
  final String merchantName;
  final DateTime tripTimestamp;
  final String promptText;

  const MissedReceiptCandidate({
    required this.id,
    required this.trip,
    required this.merchantName,
    required this.tripTimestamp,
    required this.promptText,
  });
}

/// Reverse of [GhostTripDetector]:
/// Cross-references non-deleted business trips against trade/fuel merchants
/// and checks whether a linked or temporally nearby (±45m) non-deleted
/// expense exists for the same vehicle.
class MissedReceiptDetector {
  MissedReceiptDetector._();

  static const Duration defaultMatchWindow = Duration(minutes: 45);

  static final RegExp _tradeAndFuelPattern = RegExp(
    r'\b(bunnings|reece|mitre\s+10|total\s+tools|sydney\s+tools|bp|shell|ampol|7-eleven|caltex)\b',
    caseSensitive: false,
  );

  static const Map<String, String> _canonicalMerchantNames = {
    'bunnings': 'Bunnings Warehouse',
    'reece': 'Reece Plumbing',
    'mitre 10': 'Mitre 10',
    'total tools': 'Total Tools',
    'sydney tools': 'Sydney Tools',
    'bp': 'BP',
    'shell': 'Shell',
    'ampol': 'Ampol',
    '7-eleven': '7-Eleven',
    'caltex': 'Caltex',
  };

  /// Detects non-deleted business trips that visited a trade supplier or fuel
  /// station without a linked or nearby (±[matchWindow]) non-deleted expense.
  static List<MissedReceiptCandidate> detectMissedReceipts({
    required List<Trip> trips,
    required List<VehicleExpense> expenses,
    Duration matchWindow = defaultMatchWindow,
    TradePersona? persona,
  }) {
    final activeExpenses = expenses.where((e) => !e.isDeleted).toList();
    final candidates = <MissedReceiptCandidate>[];

    for (final trip in trips) {
      if (trip.isDeleted || trip.classification == TripClassification.personal) {
        continue;
      }

      final merchantName = _resolveMerchant(trip, persona: persona);
      if (merchantName == null) continue;

      final hasLinkedExpense = activeExpenses.any(
        (e) =>
            e.linkedTripId == trip.id ||
            trip.linkedExpenseIds.contains(e.id) ||
            trip.evidenceLinks.any((l) => l.expenseId == e.id),
      );
      if (hasLinkedExpense) continue;

      final hasNearbyExpense = activeExpenses.any((e) {
        if (e.vehicleId != trip.vehicleId) return false;
        final startDiff = trip.date.difference(e.date).abs();
        final endDiff = trip.stoppedAt != null
            ? trip.stoppedAt!.difference(e.date).abs()
            : startDiff;
        return startDiff <= matchWindow || endDiff <= matchWindow;
      });
      if (hasNearbyExpense) continue;

      final hh = trip.date.hour.toString().padLeft(2, '0');
      final mm = trip.date.minute.toString().padLeft(2, '0');

      candidates.add(
        MissedReceiptCandidate(
          id: 'missed_receipt_${trip.id}',
          trip: trip,
          merchantName: merchantName,
          tripTimestamp: trip.date,
          promptText:
              'You drove to $merchantName at $hh:$mm — did you snap the receipt?',
        ),
      );
    }

    candidates.sort((a, b) => b.tripTimestamp.compareTo(a.tripTimestamp));
    return List.unmodifiable(candidates);
  }

  static String? _resolveMerchant(Trip trip, {TradePersona? persona}) {
    final fields = [
      trip.destinationAddress,
      trip.originAddress,
      trip.purpose,
    ];

    for (final field in fields) {
      if (field == null || field.trim().isEmpty) continue;

      final poiMatch = TradePoiResolver.resolve(field, persona: persona);
      if (poiMatch != null) {
        return poiMatch.merchantName;
      }

      final match = _tradeAndFuelPattern.firstMatch(field);
      if (match != null) {
        final normalized =
            match.group(1)!.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        return _canonicalMerchantNames[normalized] ?? match.group(1)!;
      }
    }

    return null;
  }
}
