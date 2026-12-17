import '../../data/models/vehicle_expense.dart';
import '../tax/ato_tax_period_engine.dart';
import 'australian_business_register_service.dart';
import 'receipt_intelligence_service.dart';

/// Validation status returned by the pre-database guardrail.
enum ValidationSeverity {
  valid,
  needsReview,
  rejected,
}

/// Human-friendly explanation designed according to Apple Human Interface Guidelines.
class HumanizedValidationError {
  final String title;
  final String explanation;
  final String primaryActionLabel;
  final String secondaryActionLabel;

  const HumanizedValidationError({
    required this.title,
    required this.explanation,
    required this.primaryActionLabel,
    this.secondaryActionLabel = 'Cancel',
  });
}

/// Minimal fingerprint of an existing saved receipt for duplicate detection.
class ReceiptFingerprint {
  final String merchant;
  final double amount;
  final DateTime date;

  const ReceiptFingerprint({
    required this.merchant,
    required this.amount,
    required this.date,
  });
}

/// ATO 5-Point Substantiation Completeness Report.
class AtoSubstantiationReport {
  final int score;
  final List<String> missingItems;

  const AtoSubstantiationReport({
    required this.score,
    required this.missingItems,
  });

  bool get isAuditReady => score == 5;
}

/// Comprehensive validation & sanitization result before persistence.
class ReceiptValidationResult {
  final ValidationSeverity severity;
  final bool isValid;
  final List<String> errorMessages;
  final List<String> warningMessages;
  final HumanizedValidationError? humanGuidance;

  final String sanitizedMerchant;
  final double sanitizedAmount;
  final double? sanitizedGstAmount;
  final String? sanitizedAbn;
  final DateTime validatedDate;
  final ExpenseCategory validatedCategory;

  final bool isVaultOnlyRecommended;
  final String? vaultReason;
  final double? recommendedCappedGst;
  final AtoSubstantiationReport atoReport;
  final bool isDuplicateSuspected;

  const ReceiptValidationResult({
    required this.severity,
    required this.isValid,
    required this.errorMessages,
    required this.warningMessages,
    required this.sanitizedMerchant,
    required this.sanitizedAmount,
    required this.sanitizedGstAmount,
    required this.sanitizedAbn,
    required this.validatedDate,
    required this.validatedCategory,
    this.humanGuidance,
    this.isVaultOnlyRecommended = false,
    this.vaultReason,
    this.recommendedCappedGst,
    this.atoReport = const AtoSubstantiationReport(score: 0, missingItems: []),
    this.isDuplicateSuspected = false,
  });
}

/// Pre-Database Gatekeeper: Enforces strict ATO tax integrity with Apple Human Interface microcopy.
class ReceiptPreDbValidator {
  const ReceiptPreDbValidator();

  /// Validates and sanitizes raw OCR extraction before saving to SQLite/Database,
  /// optionally performing a live ABR GST lookup via [abrService].
  Future<ReceiptValidationResult> validateWithCompliance({
    required ReceiptOcrResult ocrResult,
    AustralianBusinessRegisterService? abrService,
    String? buyerAbn,
    DateTime? currentSystemTime,
    DateTime? logbookStartDate,
    List<ReceiptFingerprint> existingReceipts = const [],
  }) async {
    AbrEntityRecord? abrRecord;
    final rawAbn = ocrResult.abn?.trim();
    if (abrService != null && rawAbn != null && rawAbn.isNotEmpty) {
      abrRecord = await abrService.lookupAbn(rawAbn: rawAbn);
    }
    return validateAndSanitize(
      ocrResult: ocrResult,
      abrRecord: abrRecord,
      buyerAbn: buyerAbn,
      currentSystemTime: currentSystemTime,
      logbookStartDate: logbookStartDate,
      existingReceipts: existingReceipts,
    );
  }

  /// Validates and sanitizes raw OCR extraction before saving to SQLite/Database.
  ReceiptValidationResult validateAndSanitize({
    required ReceiptOcrResult ocrResult,
    AbrEntityRecord? abrRecord,
    String? buyerAbn,
    DateTime? currentSystemTime,
    DateTime? logbookStartDate,
    List<ReceiptFingerprint> existingReceipts = const [],
  }) {
    final now = currentSystemTime ?? DateTime.now();
    final errors = <String>[];
    final warnings = <String>[];
    HumanizedValidationError? humanGuidance;
    bool isVaultOnly = false;
    String? vaultReason;
    double? recommendedCappedGst;

    final taxEngine = const AtoTaxPeriodEngine();
    final receiptDate = ocrResult.date;
    if (ocrResult.dateNeedsReview) errors.add('Purchase date needs review');
    if (ocrResult.currency != 'AUD') warnings.add('Currency needs review');
    if (ocrResult.hasMixedItems) {
      warnings.add('Mixed items need allocation review');
    }
    final currentFy = taxEngine.forDate(now);

    if (receiptDate.isAfter(now.add(const Duration(minutes: 5)))) {
      errors.add(
          'Date in future: ${receiptDate.toIso8601String().split('T').first}');
      humanGuidance = const HumanizedValidationError(
        title: 'Check receipt date',
        explanation:
            'The camera detected a future date on this receipt. Would you like to use today\'s date instead?',
        primaryActionLabel: 'Use Today\'s Date',
        secondaryActionLabel: 'Change Date',
      );
    } else if (logbookStartDate != null) {
      final logbookFyStart = taxEngine.forDate(logbookStartDate).startDate;
      if (receiptDate.isBefore(logbookFyStart)) {
        errors.add('Receipt date precedes logbook active financial year');
        isVaultOnly = true;
        vaultReason = 'prior_tax_year';
        humanGuidance = const HumanizedValidationError(
          title: 'Receipt from last tax year',
          explanation:
              'This purchase is dated before 1 July. We\'ll save the photo for your records so you have proof, without mixing it into this year\'s tax claim.',
          primaryActionLabel: 'Save Receipt',
          secondaryActionLabel: 'Change Date',
        );
      }
    } else if (receiptDate.isBefore(currentFy.startDate)) {
      errors.add('Date is outside current Australian Financial Year');
      isVaultOnly = true;
      vaultReason = 'prior_tax_year';
      humanGuidance = const HumanizedValidationError(
        title: 'Receipt from last tax year',
        explanation:
            'This purchase is dated before 1 July. We\'ll save the photo for your records so you have proof, without mixing it into this year\'s tax claim.',
        primaryActionLabel: 'Save Receipt',
        secondaryActionLabel: 'Change Date',
      );
    }

    double cleanAmount = ocrResult.amount;
    if (cleanAmount <= 0.0) {
      errors.add('Amount must be strictly greater than 0.00');
      humanGuidance ??= const HumanizedValidationError(
        title: 'Amount not detected',
        explanation:
            'We couldn\'t clearly read the total amount from this receipt. Please type the amount below.',
        primaryActionLabel: 'Enter Amount',
        secondaryActionLabel: 'Retake Photo',
      );
    }
    cleanAmount = double.parse(cleanAmount.toStringAsFixed(2));

    double? cleanGst = ocrResult.gstAmount;
    if (cleanGst != null) {
      cleanGst = double.parse(cleanGst.toStringAsFixed(2));
      if (cleanGst < 0.0) {
        errors.add('GST cannot be negative: \$${cleanGst.toStringAsFixed(2)}');
      } else if (cleanGst > cleanAmount) {
        errors.add(
            'GST (\$${cleanGst.toStringAsFixed(2)}) cannot exceed total amount (\$${cleanAmount.toStringAsFixed(2)})');
      } else {
        if (ocrResult.currency == 'AUD' && cleanGst > cleanAmount / 11 + 0.05) {
          warnings.add('Check the observed GST and the receipt tax scenario.');
        }
      }
    }

    String? cleanAbn;
    if (ocrResult.abn != null && ocrResult.abn!.trim().isNotEmpty) {
      cleanAbn = ocrResult.abn!.replaceAll(RegExp(r'\D'), '');
      if (cleanAbn.length != 11) {
        warnings.add(
            'ABN must be exactly 11 digits (found: $cleanAbn, length: ${cleanAbn.length})');
      } else if (!isValidAtoAbnChecksum(cleanAbn)) {
        warnings.add(
            'ABN $cleanAbn failed official ATO Modulus 89 checksum verification');
      }
    }

    String cleanMerchant = ocrResult.merchant
        .replaceAll(RegExp(r'[\r\n\t\x00-\x1F\x7F]'), ' ')
        .replaceAll(RegExp(r'[|~¥§©®<>\{\}\[\]\\]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final bool hadMerchant = cleanMerchant.isNotEmpty;
    if (!hadMerchant) {
      warnings.add('Merchant empty');
      cleanMerchant = 'Fuel & Vehicle Expense';
    }

    // Phase 2: Live ABR GST registration check
    if (abrRecord != null &&
        abrRecord.fromOnlineLookup &&
        abrRecord.isGstRegistered == false &&
        (cleanGst ?? 0.0) > 0.0) {
      warnings.add(
          'Supplier ABN is not GST-registered on ABR; GST credit cannot be claimed');
      recommendedCappedGst = 0.0;
    }

    // Phase 2: ATO $82.50 "Tax Invoice" wording gate
    if (ocrResult.currency == 'AUD' &&
        cleanAmount > 82.50 &&
        (cleanGst ?? 0.0) > 0.0 &&
        !RegExp(r'tax\s*invoice', caseSensitive: false)
            .hasMatch(ocrResult.rawText)) {
      warnings.add('Missing "Tax Invoice" wording required over \$82.50');
    }

    // Phase 2: ATO $1,000.00+ buyer identity / ABN gate
    if (ocrResult.currency == 'AUD' && cleanAmount >= 1000.00) {
      final hasBuyer = _hasBuyerIdentityOrAbn(
        rawText: ocrResult.rawText,
        supplierAbnDigits: cleanAbn,
        buyerAbn: buyerAbn,
      );
      if (!hasBuyer) {
        warnings.add(
            'Receipts \$1,000+ require buyer identity or ABN for ATO tax invoice compliance');
      }
    }

    final severity = errors.isNotEmpty
        ? ValidationSeverity.rejected
        : warnings.isNotEmpty
            ? ValidationSeverity.needsReview
            : ValidationSeverity.valid;

    final missingAtoItems = <String>[
      if (!hadMerchant) 'Supplier name',
      if (cleanAmount <= 0) 'Expense amount',
      if (ocrResult.rawText.trim().isEmpty &&
          ocrResult.lineObservations.isEmpty)
        'Nature of goods/services',
      if (ocrResult.dateNeedsReview) 'Purchase date',
      if (cleanAmount > 82.50 && (cleanAbn == null || cleanAbn.isEmpty))
        'ABN (required over \$82.50)',
    ];
    final atoReport = AtoSubstantiationReport(
      score: 5 - missingAtoItems.length,
      missingItems: missingAtoItems,
    );

    final normalizedMerchant = cleanMerchant.toLowerCase();
    final isDuplicateSuspected = existingReceipts.any((existing) =>
        existing.merchant.trim().toLowerCase() == normalizedMerchant &&
        (existing.amount - cleanAmount).abs() <= 0.01 &&
        existing.date.year == receiptDate.year &&
        existing.date.month == receiptDate.month &&
        existing.date.day == receiptDate.day);
    if (isDuplicateSuspected) {
      warnings.add('Possible duplicate receipt detected');
    }

    return ReceiptValidationResult(
      severity: severity,
      isValid: errors.isEmpty,
      errorMessages: errors,
      warningMessages: warnings,
      humanGuidance: humanGuidance,
      sanitizedMerchant: cleanMerchant,
      sanitizedAmount: cleanAmount,
      sanitizedGstAmount: cleanGst,
      sanitizedAbn: cleanAbn,
      validatedDate: receiptDate,
      validatedCategory: ocrResult.category,
      isVaultOnlyRecommended: isVaultOnly,
      vaultReason: vaultReason,
      recommendedCappedGst: recommendedCappedGst,
      atoReport: atoReport,
      isDuplicateSuspected: isDuplicateSuspected,
    );
  }

  /// Validates tax method compatibility (e.g. Cents-per-km vs Fuel/Repairs double-dipping)
  HumanizedValidationError? checkMethodConflict({
    required bool isCentsPerKm,
    required ExpenseCategory category,
    required int rateCents,
    String vehicleName = 'vehicle',
  }) {
    if (isCentsPerKm && category.isCarExpense) {
      return HumanizedValidationError(
        title: 'Fuel already covered',
        explanation:
            'Your $vehicleName is claiming ${rateCents}c/km, which already includes fuel and servicing. We\'ll store the receipt for your records without claiming it twice.',
        primaryActionLabel: 'Save Receipt',
        secondaryActionLabel: 'Cancel',
      );
    }
    return null;
  }

  /// ATO Modulus 89 Algorithm
  static bool isValidAtoAbnChecksum(String abnDigits) {
    if (abnDigits.length != 11) return false;
    const weights = [10, 1, 3, 5, 7, 9, 11, 13, 15, 17, 19];
    int sum = 0;
    for (int i = 0; i < 11; i++) {
      final digit = int.tryParse(abnDigits[i]);
      if (digit == null) return false;
      final effectiveDigit = (i == 0) ? (digit - 1) : digit;
      sum += effectiveDigit * weights[i];
    }
    return sum % 89 == 0;
  }

  static bool _hasBuyerIdentityOrAbn({
    required String rawText,
    String? supplierAbnDigits,
    String? buyerAbn,
  }) {
    final normalizedRawDigits = rawText.replaceAll(RegExp(r'\D'), '');
    final cleanBuyerAbn = buyerAbn?.replaceAll(RegExp(r'\D'), '');
    if (cleanBuyerAbn != null && cleanBuyerAbn.length == 11) {
      return normalizedRawDigits.contains(cleanBuyerAbn);
    }

    final abnCandidates = RegExp(r'(?:\d[\s-]?){11}')
        .allMatches(rawText)
        .map((m) => m.group(0)!.replaceAll(RegExp(r'\D'), ''))
        .where((digits) => digits.length == 11 && isValidAtoAbnChecksum(digits))
        .toSet();
    if (abnCandidates.any((abn) => abn != supplierAbnDigits)) {
      return true;
    }

    return RegExp(
      r'(?:bill\s*to|buyer|recipient|customer\s*name|sold\s*to)\s*[:\-]?\s*[A-Za-z0-9]{2,}',
      caseSensitive: false,
    ).hasMatch(rawText);
  }
}
