import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/services/engine/tax_rule_service.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/services/engine/accountant_export_scope.dart';

Future<List<Map<String, dynamic>>> canonicalRows() async => (jsonDecode(
      await rootBundle.loadString('assets/data/ato_rates_baseline.json'),
    ) as List)
        .cast<Map<String, dynamic>>();

List<Map<String, dynamic>> futureRows(List<Map<String, dynamic>> source) => [
      {
        ...source.first,
        'financialYear': '2027-28',
        'startYear': 2027,
        'centsPerKmRate': .95,
        'carDepreciationLimit': 71000.0,
        'cpkInstrumentId': 'F2027L12345',
        'legislativeRef': 'ITAA 1997 s.28-25 / F2027L12345',
        'source': 'Australian Government Gazette (F2027L12345)',
        'sourceUrl': 'https://www.legislation.gov.au/F2027L12345',
        'isActive': true,
      },
      for (final row in source) {...row, 'isActive': false},
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Map<String, dynamic>> baseline;
  setUpAll(() async => baseline = await canonicalRows());
  setUp(() => SharedPreferences.setMockInitialValues({}));
  DateTime clock() => DateTime(2027, 1, 1);
  final expected = {
    2020: (.72, 59136.0),
    2021: (.72, 60733.0),
    2022: (.78, 64741.0),
    2023: (.85, 68108.0),
    2024: (.88, 69674.0),
    2025: (.88, 69674.0),
    2026: (.91, 69883.0),
  };

  test(
      'all seven exact statutory rates, car caps and June/July boundaries offline',
      () async {
    final service = TaxRuleService(clock: clock);
    await service.init();
    expect(service.rulesByYear.length, greaterThanOrEqualTo(7));
    for (final entry in expected.entries) {
      final y = entry.key;
      expect(service.getRateForDate(DateTime(y, 7, 1)), entry.value.$1);
      expect(
        service.getRateForDate(DateTime(y + 1, 6, 30, 23, 59, 59)),
        entry.value.$1,
      );
      expect(
        service.rulesByYear['$y-${(y + 1) % 100}']!.carDepreciationLimit,
        entry.value.$2,
      );
    }
    expect(service.currentRule.financialYear, '2026-27');
    expect(service.currentRule.carDepreciationLimit, 69883.0);
    expect(service.getRateForDate(DateTime(2019, 7, 1)), 0);
    expect(service.getRateForDate(DateTime(2027, 7, 1)), 0);
  });

  test(
      'unsupported current FY retains its own records and blocks claims and export',
      () async {
    final service = TaxRuleService(clock: () => DateTime(2027, 7, 1));
    await service.init();
    expect(service.currentRule.financialYear, '2027-28');
    expect(service.currentRule.isVerified, isFalse);
    expect(service.currentRule.maxCentsPerKmClaim, 0);
    final state = AppState(taxRuleService: service);
    addTearDown(state.dispose);
    await state.addVehicle(Vehicle(
        id: 'v',
        make: 'Fixture',
        model: 'Car',
        payloadKg: 500,
        seatingCapacity: 5,
        taxMethod: TaxMethod.centsPerKm));
    state.recordTrip(Trip(
        id: 'future',
        vehicleId: 'v',
        date: DateTime(2027, 7, 2),
        purpose: 'Deliver materials to job',
        distanceKm: 20,
        classification: TripClassification.business));
    state.recordExpense(VehicleExpense(
        id: 'fuel',
        vehicleId: 'v',
        date: DateTime(2027, 7, 2),
        amount: 100,
        category: ExpenseCategory.fuel));
    expect(state.taxSummary.totalKm, 20);
    expect(state.taxSummary.centsPerKmClaim, 0);
    expect(state.taxSummary.logbookClaim, 0);
    expect(
        (await AccountantExportScope.loadRules(state)).containsKey('2027-28'),
        isFalse);
  });

  test(
    'old corrupt caches cannot override statutory rows or create future year',
    () async {
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      await storage.saveRawString(
        'kiloclaim_cached_tax_rule_v1',
        jsonEncode({
          'financialYear': '2026-27',
          'centsPerKmRate': .99,
          'carDepreciationLimit': 69674,
        }),
      );
      await storage.saveRawString(
        'kiloclaim_cached_rates_map_v1',
        jsonEncode({'2021': .99, '2027': .99}),
      );
      await storage.saveRawString(
        'kiloclaim_cached_tax_rules_v2',
        jsonEncode([
          {'financialYear': '2025-26', 'centsPerKmRate': .99},
        ]),
      );
      await storage.saveRawString(
        TaxRuleService.cacheKey,
        jsonEncode([
          for (final row in baseline) {...row, 'carDepreciationLimit': 69674},
        ]),
      );
      final service = TaxRuleService(storageService: storage, clock: clock);
      await service.init();
      expect(service.currentRule.carDepreciationLimit, 69883.0);
      expect(service.getRateForDate(DateTime(2021, 7, 1)), .72);
      expect(service.getRateForDate(DateTime(2025, 7, 1)), .88);
      expect(service.getRateForDate(DateTime(2027, 7, 1)), 0);
    },
  );

  test(
      'reviewed canonical complete snapshot is fetched from actual repo, cache restores it',
      () async {
    final storage = LocalStorageService(await SharedPreferences.getInstance());
    final candidate = futureRows(baseline);
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.toString(), TaxRuleService.remoteEndpoint);
      expect(request.url.path, contains('/MethasMP/KiloTax/main/'));
      expect(request.headers.containsKey('authorization'), isFalse);
      return http.Response(jsonEncode(candidate), 200);
    });
    final service = TaxRuleService(
      storageService: storage,
      httpClient: client,
      clock: clock,
    );
    expect(await service.syncLatestOfficialRates(), isTrue);
    expect(calls, 1);
    expect(
      service.currentRule.financialYear,
      '2026-27',
    ); // upcoming active marker cannot promote early
    expect(service.getRateForDate(DateTime(2027, 7, 1)), .95);
    expect(storage.loadRawString(TaxRuleService.cacheKey), isNotNull);
    final restart = TaxRuleService(
      storageService: storage,
      clock: () => DateTime(2027, 7, 1),
    );
    await restart.init();
    expect(restart.currentRule.financialYear, '2027-28');
    expect(restart.currentRule.maxCentsPerKmClaim, 4750);
    expect(restart.rulesByYear['2021-22']!.carDepreciationLimit, 60733);
  });

  test(
    'partial, malformed, conflicting or noncanonical responses reject all rows',
    () async {
      final candidate = futureRows(baseline);
      final failures = <Object>[
        [
          for (final row in candidate)
            if (row['startYear'] != 2021) row,
        ],
        [
          for (final row in candidate)
            {
              ...row,
              if (row['startYear'] == 2022) 'carDepreciationLimit': 69674.0,
            },
        ],
        [
          for (final row in candidate)
            {...row, if (row['startYear'] == 2025) 'centsPerKmRate': .99},
        ],
        [
          for (final row in candidate)
            {
              ...row,
              if (row['startYear'] == 2026)
                'carLimitSourceUrl': 'https://wrong.example',
            },
        ],
        [...candidate, candidate.first],
        [
          for (final row in candidate)
            {...row, if (row['startYear'] == 2027) 'logbook_min_weeks': 1}
        ],
        [
          for (final row in candidate)
            {...row, if (row['startYear'] == 2027) 'logbook_validity_years': 1}
        ],
        [
          {...candidate.first}..remove('centsPerKmRate'),
          ...candidate.skip(1),
        ],
        {'financialYear': '2027-28', 'centsPerKmRate': .95},
      ];
      for (final broken in failures) {
        final service = TaxRuleService(
          clock: clock,
          httpClient: MockClient(
            (_) async => http.Response(jsonEncode(broken), 200),
          ),
        );
        expect(await service.syncLatestOfficialRates(), isFalse);
        expect(service.rulesByYear.length, baseline.length);
        expect(service.getRateForDate(DateTime(2027, 7, 1)), 0);
        expect(service.rulesByYear['2022-23']!.carDepreciationLimit, 64741);
      }
    },
  );

  test(
      'network failure and stale canonical cannot degrade previously accepted coverage',
      () async {
    final storage = LocalStorageService(await SharedPreferences.getInstance());
    await storage.saveRawString(
      TaxRuleService.cacheKey,
      jsonEncode(futureRows(baseline)),
    );
    for (final client in [
      MockClient((_) async => http.Response(jsonEncode(baseline), 200)),
      MockClient((_) async => throw http.ClientException('offline')),
    ]) {
      final service = TaxRuleService(
        storageService: storage,
        httpClient: client,
        clock: clock,
      );
      expect(await service.syncLatestOfficialRates(), isFalse);
      expect(service.getRateForDate(DateTime(2027, 7, 1)), .95);
      expect(service.getRateForDate(DateTime(2026, 7, 1)), .91);
    }
  });
}
