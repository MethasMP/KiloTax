import '../tracking/trade_poi_resolver.dart';

/// Result of classifying whether an OCR extraction looks like a real receipt.
class ReceiptClassificationResult {
  final bool isReceipt;
  final int score;
  final List<String> matchedSignals;
  final String? rejectionReason;

  const ReceiptClassificationResult({
    required this.isReceipt,
    required this.score,
    required this.matchedSignals,
    this.rejectionReason,
  });
}

/// Lightweight, deterministic classifier that distinguishes real receipts/tax
/// invoices from arbitrary photos (e.g., steering wheels, walls, blank pages).
class ReceiptDocumentClassifier {
  const ReceiptDocumentClassifier();

  static final RegExp _amountPattern = RegExp(
    r'(\$\s*\d+(?:,\d{3})*(?:\.\d{2})?|\b\d+(?:,\d{3})*\.\d{2}\b)',
  );
  static final RegExp _datePattern = RegExp(
    r'(\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b|\b\d{4}[/-]\d{1,2}[/-]\d{1,2}\b)',
  );
  static final RegExp _abnPattern = RegExp(r'\bABN\b', caseSensitive: false);

  static const List<String> _receiptKeywords = [
    'tax invoice',
    'receipt',
    'gst',
    'total',
    'subtotal',
    'eftpos',
    'visa',
    'mastercard',
    'change',
    'balance',
    'qty',
    'invoice',
  ];
  static const List<String> _fuelBrands = [
    'shell',
    'caltex',
    'ampol',
    '7-eleven',
    'coles express',
    'united petroleum',
    'eg fuel',
    'bp ',
    'bp\n',
  ];

  /// Classifies [rawText] (and optional parsed [parsedAmount] / [parsedMerchant])
  /// to determine whether the captured image is likely a receipt.
  ReceiptClassificationResult classify({
    required String rawText,
    double parsedAmount = 0.0,
    String parsedMerchant = '',
  }) {
    final trimmed = rawText.trim();
    if (trimmed.length < 15 &&
        parsedAmount <= 0 &&
        !_amountPattern.hasMatch(trimmed)) {
      return const ReceiptClassificationResult(
        isReceipt: false,
        score: 0,
        matchedSignals: [],
        rejectionReason: 'Too little text detected to be a receipt.',
      );
    }

    var score = 0;
    final signals = <String>[];
    final lower = trimmed.toLowerCase();

    if (_amountPattern.hasMatch(trimmed) || parsedAmount > 0) {
      score += 2;
      signals.add('amount');
    }

    final keywordHits = _receiptKeywords.where(lower.contains).length;
    if (keywordHits > 0) {
      score += keywordHits >= 2 ? 3 : 2;
      signals.add('keywords($keywordHits)');
    }

    if (_abnPattern.hasMatch(trimmed)) {
      score += 2;
      signals.add('abn');
    }

    if (_datePattern.hasMatch(trimmed)) {
      score += 1;
      signals.add('date');
    }

    final nonEmptyLines =
        trimmed.split('\n').where((l) => l.trim().isNotEmpty).length;
    if (nonEmptyLines >= 4) {
      score += 1;
      signals.add('lines($nonEmptyLines)');
    }

    if (parsedMerchant.trim().isNotEmpty && parsedAmount > 0) {
      score += 1;
      signals.add('parsed_fields');
    } else if (_amountPattern.hasMatch(trimmed) &&
        (TradePoiResolver.resolve(trimmed) != null ||
            _fuelBrands.any(lower.contains))) {
      score += 1;
      signals.add('known_merchant');
    }

    final isReceipt = score >= 3;
    return ReceiptClassificationResult(
      isReceipt: isReceipt,
      score: score,
      matchedSignals: signals,
      rejectionReason: isReceipt
          ? null
          : 'No receipt structure, total, or tax keywords detected.',
    );
  }
}
