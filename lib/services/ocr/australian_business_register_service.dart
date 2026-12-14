import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'australian_tax_validator.dart';

class AbrEntityRecord {
  final String abn;
  final String entityName;
  final bool isVerified;
  final bool? isGstRegistered;
  final String? entityStatus;
  final bool fromOnlineLookup;

  const AbrEntityRecord({
    required this.abn,
    required this.entityName,
    required this.isVerified,
    this.isGstRegistered,
    this.entityStatus,
    this.fromOnlineLookup = false,
  });
}

/// Australian Business Register (ABR) / ABN Entity & GST Registration Lookup Service.
///
/// Verifies 11-digit ABNs via Mod-89 offline, and when configured with
/// `KILOCLAIM_ABR_PROXY_URL` (the `abr-lookup` Supabase Edge Function),
/// resolves the legal entity name and GST registration status through the
/// server-side proxy so credentials never ship in client builds.
class AustralianBusinessRegisterService {
  static const String _defaultProxyUrl = String.fromEnvironment(
    'KILOCLAIM_ABR_PROXY_URL',
    defaultValue: '',
  );

  static final Map<String, AbrEntityRecord> _cache = {};

  final http.Client? client;
  final String proxyUrl;

  const AustralianBusinessRegisterService({
    this.client,
    this.proxyUrl = _defaultProxyUrl,
  });

  static void clearCache() => _cache.clear();

  /// Formats ABN digits into standard 2-3-3-3 spaced format: "XX XXX XXX XXX"
  static String formatAbn(String rawAbn) {
    final digits = rawAbn.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11) {
      return '${digits.substring(0, 2)} ${digits.substring(2, 5)} ${digits.substring(5, 8)} ${digits.substring(8, 11)}';
    }
    return rawAbn;
  }

  /// Backward-compatible entity resolution returning entityName + isVerified.
  Future<({String entityName, bool isVerified})> resolveEntityName({
    required String rawAbn,
  }) async {
    final record = await lookupAbn(rawAbn: rawAbn);
    return (entityName: record.entityName, isVerified: record.isVerified);
  }

  /// Full ABR lookup including GST registration status (`isGstRegistered`).
  /// Falls back gracefully to Mod-89 offline verification when offline or unconfigured.
  Future<AbrEntityRecord> lookupAbn({required String rawAbn}) async {
    final digitsOnly = rawAbn.replaceAll(RegExp(r'\D'), '');
    if (!AustralianTaxValidator.isValidAbn(digitsOnly)) {
      return AbrEntityRecord(
        abn: digitsOnly,
        entityName: '',
        isVerified: false,
      );
    }

    final cached = _cache[digitsOnly];
    if (cached != null) return cached;

    final formatted = formatAbn(digitsOnly);
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;

    try {
      final trimmedProxy = proxyUrl.trim();
      if (trimmedProxy.isNotEmpty) {
        final base = trimmedProxy.replaceAll(RegExp(r'/+$'), '');
        final uri = Uri.parse('$base?abn=$digitsOnly');
        final response = await httpClient
            .get(uri, headers: {'Accept': 'application/json'})
            .timeout(const Duration(seconds: 4));

        if (response.statusCode == 200) {
          final parsed = _parseAbrResponse(digitsOnly, formatted, response.body);
          if (parsed != null) {
            _cache[digitsOnly] = parsed;
            return parsed;
          }
        }
      }
    } catch (e) {
      debugPrint('[ABR] Online lookup skipped (offline fallback): $e');
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }

    return AbrEntityRecord(
      abn: formatted,
      entityName: 'ABN $formatted',
      isVerified: true,
      isGstRegistered: null,
      fromOnlineLookup: false,
    );
  }

  static AbrEntityRecord? _parseAbrResponse(
    String digitsOnly,
    String formatted,
    String rawBody,
  ) {
    var body = rawBody.trim();
    if (body.startsWith('callback(') && body.endsWith(')')) {
      body = body.substring('callback('.length, body.length - 1).trim();
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;

    final entityName = (decoded['EntityName'] ??
            decoded['entityName'] ??
            decoded['BusinessName'] ??
            '')
        .toString()
        .trim();
    final status = (decoded['AbnStatus'] ?? decoded['entityStatus'] ?? '')
        .toString()
        .trim();
    final gstRaw = decoded['Gst'] ?? decoded['isGstRegistered'];
    bool? isGstRegistered;
    if (gstRaw is bool) {
      isGstRegistered = gstRaw;
    } else if (gstRaw is String) {
      isGstRegistered = gstRaw.trim().isNotEmpty &&
          gstRaw.trim().toLowerCase() != 'null' &&
          gstRaw.trim().toLowerCase() != 'false';
    }

    final isActive = status.isEmpty || status.toLowerCase() == 'active';
    return AbrEntityRecord(
      abn: formatted,
      entityName: entityName.isNotEmpty ? entityName : 'ABN $formatted',
      isVerified: isActive,
      isGstRegistered: isGstRegistered,
      entityStatus: status.isNotEmpty ? status : null,
      fromOnlineLookup: true,
    );
  }
}
