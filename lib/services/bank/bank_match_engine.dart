import '../../data/models/bank_transaction.dart';
import '../../data/models/trip.dart';
import '../../data/models/vehicle_expense.dart';

class BankMatchCandidate {
  final BankTransaction transaction;
  final VehicleExpense expense;
  final Trip? trip;
  final double score;

  const BankMatchCandidate({
    required this.transaction,
    required this.expense,
    this.trip,
    required this.score,
  });
}

class BankMatchEngine {
  const BankMatchEngine();

  /// Finds deterministic 3-way match candidates (Bank <-> Receipt <-> Trip)
  /// for unmatched debit transactions.
  List<BankMatchCandidate> findCandidates({
    required List<BankTransaction> transactions,
    required List<VehicleExpense> expenses,
    List<Trip> trips = const [],
    int maxDateDeltaDays = 3,
  }) {
    final activeExpenses =
        expenses.where((e) => !e.isDeleted && e.amount > 0).toList();
    final activeTrips = trips.where((t) => !t.isDeleted).toList();
    final tripsById = {for (final t in activeTrips) t.id: t};

    final alreadyMatchedExpenseIds = <String>{
      for (final tx in transactions)
        if (tx.matchStatus == BankMatchStatus.matched &&
            tx.matchedExpenseId != null)
          tx.matchedExpenseId!,
    };

    final candidates = <BankMatchCandidate>[];
    for (final tx in transactions) {
      if (tx.matchStatus != BankMatchStatus.unmatched || !tx.isDebit) continue;
      final txAmount = tx.amount.abs();

      BankMatchCandidate? best;
      for (final expense in activeExpenses) {
        if (alreadyMatchedExpenseIds.contains(expense.id)) continue;
        if ((txAmount - expense.amount).abs() > 0.01) continue;

        final daysApart = _dateDeltaDays(tx.postedDate, expense.date);
        if (daysApart > maxDateDeltaDays) continue;

        final dateScore = 1.0 - (daysApart / (maxDateDeltaDays + 1));
        final tokenScore =
            _merchantTokenSimilarity(tx.description, expense.supplier ?? '');
        final totalScore = 0.65 * dateScore + 0.35 * tokenScore;

        Trip? linkedTrip = expense.linkedTripId != null
            ? tripsById[expense.linkedTripId!]
            : null;
        linkedTrip ??= _findSameDayTrip(tx.postedDate, activeTrips);

        if (best == null || totalScore > best.score) {
          best = BankMatchCandidate(
            transaction: tx,
            expense: expense,
            trip: linkedTrip,
            score: totalScore,
          );
        }
      }
      if (best != null) {
        candidates.add(best);
      }
    }
    return candidates;
  }

  /// Confirms a 3-way match on a bank transaction.
  BankTransaction confirmMatch({
    required BankTransaction transaction,
    required VehicleExpense expense,
    Trip? trip,
  }) {
    return transaction.copyWith(
      matchedExpenseId: expense.id,
      matchedTripId: trip?.id ?? expense.linkedTripId,
      matchStatus: BankMatchStatus.matched,
    );
  }

  /// Unmatches a previously matched bank transaction.
  BankTransaction unmatch(BankTransaction transaction) {
    return transaction.copyWith(
      clearMatchedExpenseId: true,
      clearMatchedTripId: true,
      matchStatus: BankMatchStatus.unmatched,
    );
  }

  /// Returns unmatched debit transactions flagged as 'Missing Receipt'.
  List<({BankTransaction transaction, String flag})> missingReceiptDebits(
      List<BankTransaction> transactions) {
    return [
      for (final tx in transactions)
        if (tx.matchStatus == BankMatchStatus.unmatched && tx.isDebit)
          (transaction: tx, flag: 'Missing Receipt'),
    ];
  }

  static int _dateDeltaDays(DateTime a, DateTime b) {
    final dayA = DateTime(a.year, a.month, a.day);
    final dayB = DateTime(b.year, b.month, b.day);
    return dayA.difference(dayB).inDays.abs();
  }

  static Trip? _findSameDayTrip(DateTime postedDate, List<Trip> trips) {
    Trip? fallback;
    for (final trip in trips) {
      if (_dateDeltaDays(postedDate, trip.date) <= 1) {
        if (trip.isBusiness) return trip;
        fallback ??= trip;
      }
    }
    return fallback;
  }

  static double _merchantTokenSimilarity(String bankDesc, String supplier) {
    final aTokens = _tokenize(bankDesc);
    final bTokens = _tokenize(supplier);
    if (aTokens.isEmpty || bTokens.isEmpty) return 0.0;
    final intersection = aTokens.intersection(bTokens).length;
    if (intersection == 0) return 0.0;
    final union = aTokens.union(bTokens).length;
    return intersection / union;
  }

  static Set<String> _tokenize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toSet();
  }
}
