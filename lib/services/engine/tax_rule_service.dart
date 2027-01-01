import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../storage/local_storage_service.dart';

/// Only a reviewed, complete KiloTax canonical snapshot may extend the bundled
/// statutory baseline. Supabase mirrors and legacy caches cannot override it.
class TaxRuleService {
  static const String remoteEndpoint =
      'https://raw.githubusercontent.com/MethasMP/KiloTax/main/assets/data/ato_rates_baseline.json';
  static const String cacheKey = 'kiloclaim_reviewed_tax_rules_v3';
  static const int _firstYear = 2020;
  static const int _minimumLastYear = 2026;

  final LocalStorageService? _storageService;
  final http.Client _httpClient;
  final DateTime Function() _clock;
  final Map<int, Map<String, dynamic>> _accepted = {};
  final Map<String, AtoTaxRule> _rulesByYear = {
    AppConstants.activeTaxRule.financialYear: AppConstants.activeTaxRule,
  };
  bool _baselineLoaded = false;
  bool _hasSyncedFromCloud = false;
  Future<void>? _initialization;

  TaxRuleService({
    LocalStorageService? storageService,
    http.Client? httpClient,
    // Legacy named parameters retained for existing callers. Database data
    // is not a trusted publication channel for statutory tax rules.
    String? supabaseUrl,
    String? anonKey,
    DateTime Function()? clock,
  })  : _storageService = storageService,
        _httpClient = httpClient ?? http.Client(),
        _clock = clock ?? DateTime.now;

  static int _startYear(DateTime date) =>
      date.month >= 7 ? date.year : date.year - 1;
  static String _fy(int year) =>
      '$year-${((year + 1) % 100).toString().padLeft(2, '0')}';

  /// Use actual FY even when no verified rule exists, so new records remain
  /// visible while statutory calculation and export are unavailable.
  AtoTaxRule get currentRule {
    final fy = _fy(_startYear(_clock()));
    return _rulesByYear[fy] ??
        AtoTaxRule(
          financialYear: fy,
          centsPerKmRate: 0,
          centsPerKmMaxKm: 0,
          carDepreciationLimit: 0,
          legislativeRef: 'Unverified income year',
        );
  }

  Map<String, AtoTaxRule> get rulesByYear => Map.unmodifiable(_rulesByYear);
  bool get hasSyncedFromCloud => _hasSyncedFromCloud;
  Map<int, double> get allKnownRates => Map.unmodifiable({
        for (final rule in _rulesByYear.values)
          int.parse(rule.financialYear.substring(0, 4)): rule.centsPerKmRate,
      });

  Future<void> init() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      final data = await rootBundle.loadString(
        'assets/data/ato_rates_baseline.json',
        cache: false,
      );
      final snapshot = _parse(data);
      final compiledYear =
          int.parse(AppConstants.activeTaxRule.financialYear.substring(0, 4));
      final fallback = snapshot[compiledYear];
      if (fallback == null ||
          fallback['centsPerKmRate'] !=
              AppConstants.activeTaxRule.centsPerKmRate ||
          fallback['carDepreciationLimit'] !=
              AppConstants.activeTaxRule.carDepreciationLimit) {
        throw const FormatException(
          'Bundled baseline disagrees with compiled verified FY',
        );
      }
      _replace(snapshot);
      _baselineLoaded = true;
    } catch (error) {
      debugPrint(
        '[TaxRuleService] Bundled baseline unavailable or invalid: $error',
      );
      // Without a verified bundled baseline there is no safe remote anchor.
      return;
    }
    // Old single/list/rate-map caches may contain the Sentinel regression.
    // Do not import them; accept only a complete, validated v3 snapshot.
    final cached = _storageService?.loadRawString(cacheKey);
    if (cached != null) {
      try {
        final snapshot = _parse(cached);
        _checkExtension(snapshot);
        _replace(snapshot);
      } catch (error) {
        debugPrint('[TaxRuleService] Ignoring unverified tax cache: $error');
      }
    }
  }

  static bool _safeAtoUrl(Object? value) {
    if (value is! String) return false;
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.authority == 'www.ato.gov.au' &&
        uri.path.isNotEmpty;
  }

  static bool _validNumber(Object? value, double lower, double upper) =>
      value is num && value.isFinite && value >= lower && value <= upper;

  static Map<int, Map<String, dynamic>> _parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List || decoded.isEmpty)
      throw const FormatException('Incomplete tax snapshot');
    final rows = <int, Map<String, dynamic>>{};
    var active = 0;
    for (final item in decoded) {
      if (item is! Map<String, dynamic>)
        throw const FormatException('Malformed tax row');
      final year = item['startYear'];
      final rate = item['centsPerKmRate'];
      final cap = item['carDepreciationLimit'];
      final instrument = item['cpkInstrumentId'];
      if (year is! int ||
          year < _firstYear ||
          year > 2200 ||
          rows.containsKey(year) ||
          item['financialYear'] != _fy(year) ||
          !_validNumber(rate, .5, 2) ||
          ((rate as num) * 100 - (rate * 100).round()).abs() > 1e-8 ||
          item['centsPerKmMaxKm'] != 5000 ||
          !_validNumber(cap, 10000, 1000000) ||
          (cap as num) != cap.round() ||
          instrument is! String ||
          !RegExp(r'^F\d{4}L\d{5}$').hasMatch(instrument) ||
          int.parse(instrument.substring(1, 5)) > year ||
          item['sourceUrl'] != 'https://www.legislation.gov.au/$instrument' ||
          item['legislativeRef'] is! String ||
          !(item['legislativeRef'] as String).contains(instrument) ||
          item['source'] is! String ||
          !(item['source'] as String).contains(instrument) ||
          item['carLimitLegislativeRef'] != 'ITAA 1997 s.40-230' ||
          !_safeAtoUrl(item['carLimitSourceUrl']) ||
          item.containsKey('logbook_min_weeks') ||
          item.containsKey('logbook_validity_years') ||
          (item.containsKey('logbookMinWeeks') &&
              item['logbookMinWeeks'] != 12) ||
          (item.containsKey('logbookValidityYears') &&
              item['logbookValidityYears'] != 5) ||
          item['isActive'] is! bool) {
        throw FormatException('Invalid or incomplete tax row: $year');
      }
      if (item['isActive'] == true) active++;
      rows[year] = item;
    }
    final last = rows.keys.reduce((a, b) => a > b ? a : b);
    if (last < _minimumLastYear ||
        rows.length != last - _firstYear + 1 ||
        active != 1) {
      throw const FormatException(
        'Missing financial years or invalid published active marker',
      );
    }
    return rows;
  }

  void _checkExtension(Map<int, Map<String, dynamic>> snapshot) {
    final permittedLast = _startYear(_clock()) + 1;
    final acceptedLast = _accepted.keys.reduce((a, b) => a > b ? a : b);
    for (final entry in snapshot.entries) {
      if (entry.key > permittedLast && entry.key > acceptedLast) {
        throw const FormatException('Unreviewed distant future year');
      }
    }
    // Known statutory values and their evidence cannot be eroded or replaced
    // by a remote list, even if its HTTP status is 200 or newer-looking.
    for (final entry in _accepted.entries) {
      final incoming = snapshot[entry.key];
      if (incoming == null) throw const FormatException('Tax year removed');
      for (final key in const [
        'financialYear',
        'startYear',
        'centsPerKmRate',
        'centsPerKmMaxKm',
        'carDepreciationLimit',
        'cpkInstrumentId',
        'legislativeRef',
        'sourceUrl',
        'source',
        'carLimitLegislativeRef',
        'carLimitSourceUrl',
      ]) {
        if (incoming[key] != entry.value[key]) {
          throw FormatException(
            'Conflicting verified tax value for ${entry.key}: $key',
          );
        }
      }
    }
  }

  void _replace(Map<int, Map<String, dynamic>> snapshot) {
    final rules = {
      for (final entry in snapshot.entries)
        _fy(entry.key): AtoTaxRule.fromJson(entry.value),
    };
    _accepted
      ..clear()
      ..addAll(snapshot);
    _rulesByYear
      ..clear()
      ..addAll(rules);
  }

  Future<bool> syncLatestOfficialRates() async {
    await init();
    if (!_baselineLoaded) return false;
    try {
      final response = await _httpClient
          .get(Uri.parse(remoteEndpoint))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return false;
      final snapshot = _parse(response.body);
      _checkExtension(snapshot);
      // Stage and validate the entire list before publishing any row; a bad
      // row rejects the whole response. Cache only the same reviewed snapshot.
      _replace(snapshot);
      _hasSyncedFromCloud = true;
      try {
        await _storageService?.saveRawString(cacheKey, response.body);
      } catch (error) {
        debugPrint('[TaxRuleService] Could not cache validated rules: $error');
      }
      return true;
    } catch (error) {
      debugPrint(
        '[TaxRuleService] Keeping verified statutory baseline: $error',
      );
      return false;
    }
  }

  /// An unsupported date has no verified rate. Never borrow another year's
  /// number (zero preserves existing numeric callers without a false claim).
  double getRateForDate(DateTime date) =>
      _rulesByYear[_fy(_startYear(date))]?.centsPerKmRate ?? 0.0;

  int getRateCentsForDate(DateTime date) =>
      (getRateForDate(date) * 100).round();
}
