import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../data/models/bank_transaction.dart';

class BankStatementParser {
  const BankStatementParser();

  /// Computes a deterministic SHA-256 deduplication hash for a bank line.
  static String computeDedupHash({
    required DateTime postedDate,
    required double amount,
    required String description,
  }) {
    final dateStr =
        '${postedDate.year.toString().padLeft(4, '0')}-${postedDate.month.toString().padLeft(2, '0')}-${postedDate.day.toString().padLeft(2, '0')}';
    final amountStr = amount.toStringAsFixed(2);
    final normDesc =
        description.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return sha256
        .convert(utf8.encode('$dateStr|$amountStr|$normDesc'))
        .toString();
  }

  /// Parses Australian bank CSV or OFX/QFX content and deduplicates against [existing].
  List<BankTransaction> parseAndDeduplicate({
    required String content,
    String accountLabel = 'Business Account',
    List<BankTransaction> existing = const [],
  }) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return const [];

    final parsed = trimmed.toUpperCase().contains('<OFX>') ||
            trimmed.toUpperCase().contains('<STMTTRN>')
        ? parseOfx(trimmed, accountLabel: accountLabel)
        : parseCsv(trimmed, accountLabel: accountLabel);

    final seenFitIds = <String>{
      for (final tx in existing)
        if (tx.fitId != null && tx.fitId!.isNotEmpty) tx.fitId!,
    };
    final seenHashes = <String>{
      for (final tx in existing) tx.dedupHash,
    };

    final result = <BankTransaction>[];
    for (final tx in parsed) {
      if (tx.fitId != null && tx.fitId!.isNotEmpty) {
        if (!seenFitIds.add(tx.fitId!)) continue;
      }
      if (!seenHashes.add(tx.dedupHash)) continue;
      result.add(tx);
    }
    return result;
  }

  List<BankTransaction> parseCsv(
    String csvContent, {
    String accountLabel = 'Business Account',
  }) {
    final lines = const LineSplitter()
        .convert(csvContent)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return const [];

    final firstRow = _splitCsvRow(lines.first);
    final lowerHeaders = firstRow.map((h) => h.trim().toLowerCase()).toList();
    final hasHeader = lowerHeaders.any((h) =>
        h.contains('date') ||
        h.contains('amount') ||
        h.contains('debit') ||
        h.contains('description') ||
        h.contains('narrative'));

    int dateIdx = 0;
    int descIdx = 2;
    int amountIdx = 1;
    int debitIdx = -1;
    int creditIdx = -1;
    int fitIdIdx = -1;

    if (hasHeader) {
      dateIdx = lowerHeaders.indexWhere((h) => h.contains('date'));
      if (dateIdx < 0) dateIdx = 0;

      descIdx = lowerHeaders.indexWhere((h) =>
          h.contains('description') ||
          h.contains('narrative') ||
          h.contains('memo') ||
          h.contains('merchant') ||
          h.contains('details'));
      if (descIdx < 0) descIdx = lowerHeaders.length > 2 ? 2 : 1;

      amountIdx = lowerHeaders.indexWhere((h) => h == 'amount' || h.contains('amount'));
      debitIdx = lowerHeaders.indexWhere((h) => h.contains('debit'));
      creditIdx = lowerHeaders.indexWhere((h) => h.contains('credit'));
      fitIdIdx = lowerHeaders.indexWhere((h) => h.contains('fitid') || h == 'id');
    }

    final startRow = hasHeader ? 1 : 0;
    final transactions = <BankTransaction>[];
    for (var i = startRow; i < lines.length; i++) {
      final cols = _splitCsvRow(lines[i]);
      if (cols.length < 2) continue;
      final date = _parseDate(cols[dateIdx]);
      if (date == null) continue;

      double? amount;
      if (amountIdx >= 0 && amountIdx < cols.length && cols[amountIdx].trim().isNotEmpty) {
        amount = _parseAmount(cols[amountIdx]);
      } else if (debitIdx >= 0 || creditIdx >= 0) {
        final debit = (debitIdx >= 0 && debitIdx < cols.length)
            ? (_parseAmount(cols[debitIdx]) ?? 0.0).abs()
            : 0.0;
        final credit = (creditIdx >= 0 && creditIdx < cols.length)
            ? (_parseAmount(cols[creditIdx]) ?? 0.0).abs()
            : 0.0;
        amount = credit > 0 ? credit : (debit > 0 ? -debit : 0.0);
      }
      if (amount == null) continue;
      final roundedAmount = double.parse(amount.toStringAsFixed(2));
      final description = descIdx >= 0 && descIdx < cols.length
          ? cols[descIdx].trim()
          : 'Bank Transaction';
      final fitId = fitIdIdx >= 0 && fitIdIdx < cols.length && cols[fitIdIdx].trim().isNotEmpty
          ? cols[fitIdIdx].trim()
          : null;
      final dedupHash = computeDedupHash(
        postedDate: date,
        amount: roundedAmount,
        description: description,
      );

      transactions.add(BankTransaction(
        id: 'bank_${dedupHash.substring(0, 16)}',
        accountLabel: accountLabel,
        postedDate: date,
        amount: roundedAmount,
        description: description,
        fitId: fitId,
        dedupHash: dedupHash,
      ));
    }
    return transactions;
  }

  List<BankTransaction> parseOfx(
    String ofxContent, {
    String accountLabel = 'Business Account',
  }) {
    final blocks = RegExp(
      r'<STMTTRN>([\s\S]*?)(?:</STMTTRN>|(?=<STMTTRN>|</BANKTRANLIST>))',
      caseSensitive: false,
    ).allMatches(ofxContent);

    final transactions = <BankTransaction>[];
    for (final match in blocks) {
      final block = match.group(1) ?? '';
      final dtRaw = _extractOfxTag(block, 'DTPOSTED');
      final amtRaw = _extractOfxTag(block, 'TRNAMT');
      final fitId = _extractOfxTag(block, 'FITID');
      final name = _extractOfxTag(block, 'NAME') ?? '';
      final memo = _extractOfxTag(block, 'MEMO') ?? '';

      final date = dtRaw == null ? null : _parseDate(dtRaw);
      final amount = amtRaw == null ? null : _parseAmount(amtRaw);
      if (date == null || amount == null) continue;

      final roundedAmount = double.parse(amount.toStringAsFixed(2));
      final description = [name, memo]
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .join(' - ');
      final effectiveDesc =
          description.isEmpty ? 'OFX Transaction' : description;
      final dedupHash = computeDedupHash(
        postedDate: date,
        amount: roundedAmount,
        description: effectiveDesc,
      );

      transactions.add(BankTransaction(
        id: 'bank_${dedupHash.substring(0, 16)}',
        accountLabel: accountLabel,
        postedDate: date,
        amount: roundedAmount,
        description: effectiveDesc,
        fitId: (fitId != null && fitId.trim().isNotEmpty) ? fitId.trim() : null,
        dedupHash: dedupHash,
      ));
    }
    return transactions;
  }

  static String? _extractOfxTag(String block, String tag) {
    final xmlMatch = RegExp(
      '<$tag>([^<\r\n]+)',
      caseSensitive: false,
    ).firstMatch(block);
    return xmlMatch?.group(1)?.trim();
  }

  static List<String> _splitCsvRow(String row) {
    final result = <String>[];
    final current = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < row.length; i++) {
      final ch = row[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < row.length && row[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    result.add(current.toString());
    return result;
  }

  static DateTime? _parseDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;

    // OFX YYYYMMDD...
    final ofxMatch = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(s);
    if (ofxMatch != null) {
      return DateTime.tryParse(
          '${ofxMatch.group(1)}-${ofxMatch.group(2)}-${ofxMatch.group(3)}');
    }

    // ISO YYYY-MM-DD
    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
    if (isoMatch != null) {
      final y = int.parse(isoMatch.group(1)!);
      final m = int.parse(isoMatch.group(2)!);
      final d = int.parse(isoMatch.group(3)!);
      return DateTime(y, m, d);
    }

    // AU DD/MM/YYYY or DD-MM-YYYY
    final auMatch = RegExp(r'^(\d{1,2})[/\-](\d{1,2})[/\-](\d{4})').firstMatch(s);
    if (auMatch != null) {
      final d = int.parse(auMatch.group(1)!);
      final m = int.parse(auMatch.group(2)!);
      final y = int.parse(auMatch.group(3)!);
      return DateTime(y, m, d);
    }

    return DateTime.tryParse(s);
  }

  static double? _parseAmount(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[\$,\s]'), '');
    if (cleaned.isEmpty) return null;
    if (cleaned.startsWith('(') && cleaned.endsWith(')')) {
      final inner = double.tryParse(cleaned.substring(1, cleaned.length - 1));
      return inner == null ? null : -inner.abs();
    }
    return double.tryParse(cleaned);
  }
}
