import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../data/models/vehicle_expense.dart';
import '../ocr/receipt_intelligence_service.dart';
import '../storage/receipt_image_optimization_service.dart';
import 'receipt_inbox_service.dart';

class PdfReceiptImportResult {
  final ReceiptDraft? draft;
  final ReceiptOcrResult? ocrResult;
  final String? sha256Hash;
  final String? error;

  const PdfReceiptImportResult({
    this.draft,
    this.ocrResult,
    this.sha256Hash,
    this.error,
  });

  bool get isSuccess => draft != null && error == null;
}

/// Imports PDF tax invoices (e.g. emailed Rego, Insurance, Bunnings PowerPass,
/// Reece Trade, Linkt Toll statements) directly into KiloClaim's Receipt Inbox.
///
/// Performs lightweight pure-Dart PDF text extraction (BT..ET text objects +
/// uncompressed FlateDecode streams) + SHA-256 document hashing, then routes
/// the extracted invoice text through [ReceiptIntelligenceService].
class ReceiptPdfImportService {
  static final RegExp _pdfMagic = RegExp(r'^%PDF-\d\.\d');
  static final RegExp _literalTextPattern = RegExp(r'\(([^()\\]*(?:\\.[^()\\]*)*)\)\s*Tj');
  static final RegExp _arrayTextPattern = RegExp(r'\[(.*?)\]\s*TJ', dotAll: true);
  static final RegExp _innerParenPattern = RegExp(r'\(([^()\\]*(?:\\.[^()\\]*)*)\)');

  /// Validates a PDF file, extracts readable text, runs ATO receipt intelligence,
  /// and produces a ready-to-save [ReceiptDraft] with SHA-256 provenance.
  static Future<PdfReceiptImportResult> importPdfFile({
    required File pdfFile,
    required String vehicleId,
    ReceiptIntelligenceService intelligence = const ReceiptIntelligenceService(),
  }) async {
    if (!await pdfFile.exists()) {
      return const PdfReceiptImportResult(error: 'Selected PDF file does not exist.');
    }

    final bytes = await pdfFile.readAsBytes();
    if (bytes.length < 10) {
      return const PdfReceiptImportResult(error: 'PDF file is empty or corrupted.');
    }

    final header = latin1.decode(bytes.sublist(0, bytes.length < 16 ? bytes.length : 16));
    if (!_pdfMagic.hasMatch(header)) {
      return const PdfReceiptImportResult(
        error: 'File is not a valid PDF document (missing %PDF header).',
      );
    }

    final hash = sha256.convert(bytes).toString();
    var durablePath = pdfFile.path;
    try {
      final vaultDir =
          await ReceiptImageOptimizationService().getEvidenceVaultDirectory();
      final retained = File('${vaultDir.path}/source_$hash.pdf');
      if (!await retained.exists()) {
        await retained.writeAsBytes(bytes, flush: true);
      }
      durablePath = retained.path;
    } catch (_) {
      // Fallback to original path in environments without path_provider.
    }
    final extractedText = extractReadableTextFromPdfBytes(bytes);
    final ocrResult = intelligence.analyseText(extractedText);

    final expenseId = 'pdf_${DateTime.now().microsecondsSinceEpoch}';
    final expense = VehicleExpense(
      id: expenseId,
      vehicleId: vehicleId,
      category: ocrResult.category,
      amount: ocrResult.amount,
      gstAmount: ocrResult.gstAmount,
      date: ocrResult.date,
      supplier: ocrResult.merchant.isNotEmpty ? ocrResult.merchant : null,
      supplierAbn: ocrResult.abn,
      receiptPath: durablePath,
      sha256Hash: hash,
      notes: ocrResult.invoiceNumber != null
          ? 'PDF Tax Invoice #${ocrResult.invoiceNumber}'
          : 'Imported PDF Tax Invoice',
    );

    final issues = <String>[
      if (ocrResult.amount <= 0) 'amount_missing',
      if (ocrResult.dateNeedsReview) 'purchase_date_missing',
      if (ocrResult.merchant.isEmpty) 'merchant_missing',
      if (extractedText.trim().isEmpty) 'scanned_image_pdf_needs_review',
    ];

    final draft = ReceiptDraft(
      expense,
      processed: true,
      issues: issues,
      state: issues.isEmpty
          ? ReceiptDraftState.ready
          : ReceiptDraftState.needsReview,
      purchaseDate: ocrResult.parsedDate,
      capturedAt: DateTime.now(),
      sourcePath: pdfFile.path,
      normalizedPath: pdfFile.path,
      pagePaths: [pdfFile.path],
    );

    return PdfReceiptImportResult(
      draft: draft,
      ocrResult: ocrResult,
      sha256Hash: hash,
    );
  }

  /// Pure-Dart extraction of text operators (`Tj` / `TJ`) from both raw and
  /// FlateDecode-compressed PDF streams.
  static String extractReadableTextFromPdfBytes(List<int> bytes) {
    final content = latin1.decode(bytes, allowInvalid: true);
    final buffer = StringBuffer();

    _appendTextOperators(content, buffer);

    int searchFrom = 0;
    while (true) {
      final streamIdx = content.indexOf('stream', searchFrom);
      if (streamIdx == -1) break;
      var dataStart = streamIdx + 'stream'.length;
      if (dataStart < bytes.length && bytes[dataStart] == 0x0D) dataStart++;
      if (dataStart < bytes.length && bytes[dataStart] == 0x0A) dataStart++;

      final endIdx = content.indexOf('endstream', dataStart);
      if (endIdx == -1) break;
      searchFrom = endIdx + 'endstream'.length;

      if (endIdx > dataStart && endIdx - dataStart < 2 * 1024 * 1024) {
        try {
          final inflated = zlib.decode(bytes.sublist(dataStart, endIdx));
          final streamStr = latin1.decode(inflated, allowInvalid: true);
          _appendTextOperators(streamStr, buffer);
        } catch (_) {
        }
      }
    }

    return buffer.toString().trim();
  }

  static void _appendTextOperators(String source, StringBuffer buffer) {
    for (final m in _literalTextPattern.allMatches(source)) {
      final text = _unescapePdfString(m.group(1) ?? '');
      if (text.trim().isNotEmpty) {
        buffer.writeln(text);
      }
    }
    for (final m in _arrayTextPattern.allMatches(source)) {
      final body = m.group(1) ?? '';
      final line = StringBuffer();
      for (final inner in _innerParenPattern.allMatches(body)) {
        line.write(_unescapePdfString(inner.group(1) ?? ''));
      }
      if (line.toString().trim().isNotEmpty) {
        buffer.writeln(line.toString());
      }
    }
  }

  static String _unescapePdfString(String raw) {
    return raw
        .replaceAll(r'\(', '(')
        .replaceAll(r'\)', ')')
        .replaceAll(r'\\', r'\')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\r', '')
        .replaceAll(r'\t', ' ');
  }
}
