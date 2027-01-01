import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/services/engine/tax_rule_service.dart';

import 'tax_rule_service_test.dart' show canonicalRows, futureRows;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reviewed future row activates on July 1, not when published', () async {
    var now = DateTime(2027, 6, 30, 23, 59, 59);
    final candidate = futureRows(await canonicalRows());
    final service = TaxRuleService(
      clock: () => now,
      httpClient: MockClient(
        (_) async => http.Response(jsonEncode(candidate), 200),
      ),
    );
    expect(await service.syncLatestOfficialRates(), isTrue);
    expect(service.currentRule.financialYear, '2026-27');
    expect(service.currentRule.maxCentsPerKmClaim, 4550);
    now = DateTime(2027, 7, 1);
    expect(service.currentRule.financialYear, '2027-28');
    expect(service.currentRule.maxCentsPerKmClaim, 4750);
    expect(service.getRateForDate(DateTime(2028, 7, 1)), 0);
  });
}
