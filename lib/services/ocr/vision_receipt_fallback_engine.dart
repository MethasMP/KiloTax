import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../data/models/vehicle_expense.dart';
import 'australian_tax_validator.dart';
import 'receipt_fallback_engine.dart';
import 'receipt_intelligence_service.dart';

/// Concrete Tier-2 Multimodal Vision LLM Fallback Engine.
///
/// Invoked when Tier-1 on-device ML Kit OCR fails or has low confidence
/// (faded thermal paper, crumpled Bunnings/servo receipts, poor lighting).
/// Posts the compressed image to the configured Supabase Edge Function / Vision API
/// (`--dart-define=KILOCLAIM_RECEIPT_VISION_URL=...`) and validates all returned
/// fields through ATO ABN Mod-89 and GST 1/11th math checks before returning.
class VisionReceiptFallbackEngine implements ReceiptFallbackEngine {
  static const String defaultEndpointUrl = String.fromEnvironment(
    'KILOCLAIM_RECEIPT_VISION_URL',
    defaultValue: '',
  );
  static const String _defaultApiKey = String.fromEnvironment(
    'KILOCLAIM_RECEIPT_VISION_KEY',
    defaultValue: '',
  );

  final http.Client _client;
  final String _endpointUrl;
  final String _apiKey;
  final Duration timeout;

  VisionReceiptFallbackEngine({
    http.Client? client,
    String? endpointUrl,
    String? apiKey,
    this.timeout = const Duration(seconds: 12),
  })  : _client = client ?? http.Client(),
        _endpointUrl = (endpointUrl ?? defaultEndpointUrl).trim(),
        _apiKey = (apiKey ?? _defaultApiKey).trim();

  bool get isConfigured => _endpointUrl.isNotEmpty;

  @override
  Future<ReceiptOcrResult?> parseImage(String imagePath) async {
    if (!isConfigured) return null;

    final file = File(imagePath);
    if (!await file.exists()) return null;

    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;

      final uri = Uri.parse(_endpointUrl);
      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              if (_apiKey.isNotEmpty) 'Authorization': 'Bearer $_apiKey',
            },
            body: jsonEncode({
              'imageBase64': base64Encode(bytes),
              'country': 'AU',
              'schema': 'ato_tax_invoice_v1',
            }),
          )
          .timeout(timeout);

      if (response.statusCode != 200) {
        debugPrint(
            '[VisionReceiptFallbackEngine] Non-200 status: ${response.statusCode}');
        return null;
      }

      final payload = jsonDecode(response.body);
      if (payload is! Map<String, dynamic>) return null;
      return parseStructuredPayload(payload);
    } catch (e) {
      debugPrint('[VisionReceiptFallbackEngine] Vision fallback skipped: $e');
      return null;
    }
  }

  /// Pure deterministic parser & ATO validator for Vision LLM JSON responses.
  static ReceiptOcrResult? parseStructuredPayload(Map<String, dynamic> json) {
    final merchant = (json['merchant'] as String? ?? '').trim();
    final amount = (json['amount'] as num?)?.toDouble() ??
        (json['total'] as num?)?.toDouble() ??
        0.0;
    if (amount <= 0 && merchant.isEmpty) return null;

    final rawGst = (json['gstAmount'] as num?)?.toDouble() ??
        (json['gst'] as num?)?.toDouble();
    final rawAbn = (json['abn'] as String?)?.trim();
    String? validAbn;
    if (rawAbn != null && rawAbn.isNotEmpty) {
      if (AustralianTaxValidator.isValidAbn(rawAbn)) {
        validAbn = rawAbn;
      } else {
        validAbn = AustralianTaxValidator.repairOcrAbn(rawAbn);
      }
    }

    final parsedDate = DateTime.tryParse(json['date'] as String? ?? '');
    final dateNeedsReview = parsedDate == null;
    final effectiveDate = parsedDate ?? DateTime.now();

    final categoryStr = (json['category'] as String? ?? '').toLowerCase();
    final category = _mapCategory(categoryStr);

    final rawCurrency = (json['currency'] as String? ?? 'AUD').toUpperCase();
    final hasMixed = json['hasMixedItems'] == true;
    final rawConf = (json['confidence'] as num?)?.toDouble() ?? 0.85;
    final gstConsistent = rawGst == null ||
        amount <= 0 ||
        AustralianTaxValidator.isGstConsistent(amount, rawGst);
    final effectiveConf =
        (gstConsistent ? rawConf : (rawConf * 0.75)).clamp(0.0, 0.99);

    final rawLines = (json['lineItems'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return ReceiptOcrResult(
      merchant: merchant,
      amount: double.parse(amount.toStringAsFixed(2)),
      gstAmount: rawGst != null ? double.parse(rawGst.toStringAsFixed(2)) : null,
      abn: validAbn,
      date: effectiveDate,
      parsedDate: parsedDate,
      dateNeedsReview: dateNeedsReview,
      currency: rawCurrency,
      invoiceNumber: (json['invoiceNumber'] as String?)?.trim(),
      hasMixedItems: hasMixed,
      lineObservations: rawLines,
      category: category,
      confidence: effectiveConf,
      evidence: [
        'tier2_vision_llm',
        if (validAbn != null) 'abn_mod89_verified',
        if (gstConsistent && rawGst != null) 'gst_math_consistent',
        if (hasMixed) 'mixed_items',
      ],
      rawText: (json['rawText'] as String? ?? '').trim(),
    );
  }

  static ExpenseCategory _mapCategory(String raw) {
    if (raw.contains('fuel') || raw.contains('petrol') || raw.contains('diesel')) {
      return ExpenseCategory.fuel;
    }
    if (raw.contains('rego') || raw.contains('registration')) {
      return ExpenseCategory.rego;
    }
    if (raw.contains('insur')) {
      return ExpenseCategory.insurance;
    }
    if (raw.contains('serv') || raw.contains('tyre') || raw.contains('maint') || raw.contains('repair')) {
      return ExpenseCategory.maintenanceTyres;
    }
    if (raw.contains('toll') || raw.contains('park')) {
      return ExpenseCategory.tollsParking;
    }
    if (raw.contains('tool') || raw.contains('material') || raw.contains('hardware') || raw.contains('bunnings')) {
      return ExpenseCategory.toolsMaterials;
    }
    if (raw.contains('interest') || raw.contains('finance')) {
      return ExpenseCategory.interest;
    }
    return ExpenseCategory.otherBusiness;
  }
}
