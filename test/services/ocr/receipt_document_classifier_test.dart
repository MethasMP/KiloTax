import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/ocr/receipt_document_classifier.dart';

void main() {
  const classifier = ReceiptDocumentClassifier();

  group('ReceiptDocumentClassifier', () {
    test('accepts a standard Australian tax invoice receipt', () {
      const sample = '''
BUNNINGS WAREHOUSE
ABN 63 008 672 179
TAX INVOICE
12/05/2026 14:32
TIMBER SCREWS 100PK   \$18.50
TOTAL                \$18.50
GST INCLUDED          \$1.68
EFTPOS APPROVED
''';
      final result = classifier.classify(
        rawText: sample,
        parsedAmount: 18.50,
        parsedMerchant: 'Bunnings Warehouse',
      );

      expect(result.isReceipt, isTrue);
      expect(result.score, greaterThanOrEqualTo(3));
      expect(result.rejectionReason, isNull);
    });

    test('rejects a random non-receipt photo with minimal text', () {
      final result = classifier.classify(rawText: 'TOYOTA');

      expect(result.isReceipt, isFalse);
      expect(result.rejectionReason, isNotNull);
    });

    test('rejects arbitrary text without receipt structure or amounts', () {
      const sample = '''
Welcome to the job site
Please wear your hard hat
and safety boots at all times
''';
      final result = classifier.classify(rawText: sample);

      expect(result.isReceipt, isFalse);
      expect(result.score, lessThan(3));
      expect(result.rejectionReason, isNotNull);
    });

    test('accepts a short receipt with a known trade/fuel merchant and amount',
        () {
      final result = classifier.classify(rawText: 'SHELL \$45.00');

      expect(result.isReceipt, isTrue);
      expect(result.score, greaterThanOrEqualTo(3));
      expect(result.matchedSignals, contains('known_merchant'));
    });
  });
}
