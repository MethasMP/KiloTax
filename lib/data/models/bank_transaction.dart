enum BankMatchStatus { unmatched, matched, excluded }

class BankTransaction {
  final String id;
  final String accountLabel;
  final DateTime postedDate;
  final double amount;
  final String description;
  final String? fitId;
  final String dedupHash;
  final String? matchedExpenseId;
  final String? matchedTripId;
  final BankMatchStatus matchStatus;

  const BankTransaction({
    required this.id,
    this.accountLabel = 'Business Account',
    required this.postedDate,
    required this.amount,
    required this.description,
    this.fitId,
    required this.dedupHash,
    this.matchedExpenseId,
    this.matchedTripId,
    this.matchStatus = BankMatchStatus.unmatched,
  });

  bool get isDebit => amount < 0;

  BankTransaction copyWith({
    String? id,
    String? accountLabel,
    DateTime? postedDate,
    double? amount,
    String? description,
    String? fitId,
    String? dedupHash,
    String? matchedExpenseId,
    bool clearMatchedExpenseId = false,
    String? matchedTripId,
    bool clearMatchedTripId = false,
    BankMatchStatus? matchStatus,
  }) {
    return BankTransaction(
      id: id ?? this.id,
      accountLabel: accountLabel ?? this.accountLabel,
      postedDate: postedDate ?? this.postedDate,
      amount: amount ?? this.amount,
      description: description ?? this.description,
      fitId: fitId ?? this.fitId,
      dedupHash: dedupHash ?? this.dedupHash,
      matchedExpenseId: clearMatchedExpenseId
          ? null
          : (matchedExpenseId ?? this.matchedExpenseId),
      matchedTripId:
          clearMatchedTripId ? null : (matchedTripId ?? this.matchedTripId),
      matchStatus: matchStatus ?? this.matchStatus,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'accountLabel': accountLabel,
        'postedDate': postedDate.toIso8601String(),
        'amount': amount,
        'description': description,
        'fitId': fitId,
        'dedupHash': dedupHash,
        'matchedExpenseId': matchedExpenseId,
        'matchedTripId': matchedTripId,
        'matchStatus': matchStatus.name,
      };

  factory BankTransaction.fromJson(Map<String, dynamic> json) {
    return BankTransaction(
      id: json['id'] as String,
      accountLabel: (json['accountLabel'] ??
          json['account_label'] ??
          'Business Account') as String,
      postedDate: DateTime.parse(
          (json['postedDate'] ?? json['posted_date']) as String),
      amount: (json['amount'] as num).toDouble(),
      description: json['description'] as String? ?? '',
      fitId: (json['fitId'] ?? json['fit_id']) as String?,
      dedupHash: (json['dedupHash'] ?? json['dedup_hash'] ?? '') as String,
      matchedExpenseId:
          (json['matchedExpenseId'] ?? json['matched_expense_id']) as String?,
      matchedTripId:
          (json['matchedTripId'] ?? json['matched_trip_id']) as String?,
      matchStatus: BankMatchStatus.values.firstWhere(
        (s) => s.name == (json['matchStatus'] ?? json['match_status']),
        orElse: () => BankMatchStatus.unmatched,
      ),
    );
  }
}
