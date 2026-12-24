import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/vehicle/australian_vehicle_catalog.dart';
import 'package:kiloclaim/services/vehicle/vehicle_lookup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String bundle;
  late List<VehicleLookupResult> bundledRows;
  late String version;
  int getCount() => bundledRows.length;
  String nextVersion() => '$version.1';

  setUpAll(() async {
    bundle = await rootBundle.loadString(VehicleLookupService.bundledAsset);
    version = (jsonDecode(bundle) as Map<String, dynamic>)['version'] as String;
    bundledRows = await VehicleDirectoryLoader(
      loadBundle: () async => bundle,
      fetch: (_) async => (statusCode: 404, body: ''),
    ).load();
  });

  String mutate(void Function(Map<String, dynamic>) update) {
    final data = jsonDecode(bundle) as Map<String, dynamic>;
    update(data);
    return jsonEncode(data);
  }

  ({int statusCode, String body}) ok(String body) =>
      (statusCode: 200, body: body);

  test('primary 404 tries the correct CDN, coalesces and caches valid result',
      () async {
    final requests = <String>[];
    final remote = mutate((data) {
      data['version'] = nextVersion();
      (data['vehicles'] as List).add({
        'id': 'test-new-variant',
        'make': 'Test Fixture',
        'model': 'Variant',
        'type': 'van',
        'fuel': 'Diesel',
        'variant': '',
        'display_name': 'Test Fixture Variant',
        'engine': '',
      });
      data['total'] = (data['vehicles'] as List).length;
    });
    final loader = VehicleDirectoryLoader(
      loadBundle: () async => bundle,
      fetch: (uri) async {
        requests.add(uri.toString());
        return requests.length == 1 ? (statusCode: 404, body: '') : ok(remote);
      },
    );
    final results = await Future.wait([loader.load(), loader.load()]);
    expect(requests, [
      'https://raw.githubusercontent.com/MethasMP/KiloTax/main/australia_vehicles.json',
      'https://cdn.jsdelivr.net/gh/MethasMP/KiloTax@main/australia_vehicles.json',
    ]);
    expect(results[0], same(results[1]));
    expect(results[0], hasLength(getCount() + 1));
    expect(await loader.load(), same(results[0]));
    expect(requests, hasLength(2));
  });

  test('network, invalid, empty and partial remote never replace full bundle',
      () async {
    final invalidBodies = [
      'not json',
      mutate((data) {
        data['vehicles'] = [];
        data['total'] = 0;
      }),
      mutate((data) {
        (data['vehicles'] as List).removeLast();
      }),
      mutate((data) {
        (data['vehicles'] as List).removeLast();
        data['total'] = (data['vehicles'] as List).length;
      }),
      mutate((data) {
        final rows = data['vehicles'] as List;
        rows[1] = rows[0];
      }),
      mutate((data) {
        (data['vehicles'] as List).first['make'] = '';
      }),
      mutate((data) {
        (data['vehicles'] as List).first['id'] = 'same-version-id-drop';
      }),
    ];
    for (final invalid in invalidBodies) {
      var attempts = 0;
      final loader = VehicleDirectoryLoader(
        loadBundle: () async => bundle,
        fetch: (_) async {
          attempts++;
          if (attempts == 1) throw StateError('simulated offline');
          return ok(invalid);
        },
      );
      final result = await loader.load();
      expect(result, hasLength(getCount()));
      expect(result.map((v) => v.id).toSet(), hasLength(getCount()));
      expect(attempts, 2);
    }
  });

  test(
      'full count and IDs cannot conceal missing or unknown known body metadata',
      () async {
    for (final mutation in <void Function(Map<String, dynamic>)>[
      (data) {
        (data['vehicles'] as List).first.remove('type');
      },
      (data) {
        (data['vehicles'] as List).first['type'] = ' ';
      },
      (data) {
        (data['vehicles'] as List).first['type'] = 'undocumented';
      },
      (data) {
        (data['vehicles'] as List).first.remove('display_name');
      },
    ]) {
      final invalid = mutate(mutation);
      final loader = VehicleDirectoryLoader(
        loadBundle: () async => bundle,
        fetch: (_) async => ok(invalid),
      );
      final result = await loader.load();
      expect(result, hasLength(getCount()));
      expect(result.map((v) => v.hasKnownBodyType),
          bundledRows.map((v) => v.hasKnownBodyType));
      expect(result.first.vehicleType, bundledRows.first.vehicleType);
    }
  });

  test('newer response cannot erase known Commuter seating metadata', () async {
    final invalid = mutate((data) {
      data['version'] = nextVersion();
      (data['vehicles'] as List)
          .firstWhere((row) => row['id'] == 'toyota-hiace-commuter')
          .remove('seating_capacity');
    });
    final loader = VehicleDirectoryLoader(
        loadBundle: () async => bundle, fetch: (_) async => ok(invalid));
    expect(
        (await loader.load())
            .firstWhere((v) => v.id == 'toyota-hiace-commuter')
            .seatingCapacity,
        12);
  });

  test('remote zero payload cannot erase previously verified positive payload',
      () async {
    final known = mutate((data) {
      (data['vehicles'] as List).first['payload_kg'] = 999;
    });
    final invalid = jsonDecode(known) as Map<String, dynamic>;
    invalid['version'] = nextVersion();
    (invalid['vehicles'] as List).first['payload_kg'] = 0;
    final loader = VehicleDirectoryLoader(
        loadBundle: () async => known,
        fetch: (_) async => ok(jsonEncode(invalid)));
    expect((await loader.load()).first.payloadKg, 999);
  });

  test('stale remote snapshot cannot erase newer known seats', () async {
    final stale = mutate((data) {
      data['version'] = '0';
      for (final row in data['vehicles'] as List) {
        if (row['id'] != 'toyota-hiace-commuter') {
          row.remove('seating_capacity');
          row.remove('seating_capacity_source');
        }
      }
    });
    final loader = VehicleDirectoryLoader(
      loadBundle: () async => bundle,
      fetch: (_) async => ok(stale),
    );
    final rows = await loader.load();
    expect(rows.where((r) => r.seatingCapacity != null),
        hasLength(bundledRows.where((r) => r.seatingCapacity != null).length));
    expect(
        rows
            .firstWhere((r) => r.id == 'hyundai-staria-load-5seat')
            .seatingCapacity,
        5);
  });

  test('bundled full directory available promptly during a stalled endpoint',
      () async {
    final pending = Completer<({int statusCode, String body})>();
    final requests = <Uri>[];
    final loader = VehicleDirectoryLoader(
      loadBundle: () async => bundle,
      fetch: (uri) {
        requests.add(uri);
        return pending.future;
      },
    );
    final local = await loader.loadForSearch();
    expect(local, hasLength(getCount()));
    expect(pending.isCompleted, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(requests, hasLength(1));
    final remoteDone = loader.load();
    pending.complete(ok(bundle));
    expect(await remoteDone, hasLength(getCount()));
    expect(requests, hasLength(1));
  });

  test('both timed-out requests use complete snapshot and retry after expiry',
      () async {
    var clock = DateTime(2026, 12, 24);
    bool recovered = false;
    int attempts = 0;
    final loader = VehicleDirectoryLoader(
      now: () => clock,
      loadBundle: () async => bundle,
      requestTimeout: const Duration(milliseconds: 5),
      offlineRetry: const Duration(minutes: 1),
      fetch: (_) {
        attempts++;
        return recovered
            ? Future.value(ok(bundle))
            : Completer<({int statusCode, String body})>().future;
      },
    );
    expect(await loader.load(), hasLength(getCount()));
    expect(attempts, 2);
    await loader.load();
    expect(attempts, 2);
    recovered = true;
    clock = clock.add(const Duration(minutes: 2));
    expect(await loader.load(), hasLength(getCount()));
    expect(attempts, 3);
  });

  test('newer complete migration accepted, stale refresh cannot downgrade it',
      () async {
    var clock = DateTime(2026, 12, 24);
    var newer = true;
    final updated = mutate((data) {
      data['version'] = nextVersion();
      (data['vehicles'] as List).first['id'] = 'migrated-entry';
    });
    final loader = VehicleDirectoryLoader(
      now: () => clock,
      remoteTtl: const Duration(minutes: 1),
      loadBundle: () async => bundle,
      fetch: (_) async => ok(newer ? updated : bundle),
    );
    final first = await loader.load();
    expect(first.first.id, 'migrated-entry');
    newer = false;
    clock = clock.add(const Duration(minutes: 2));
    expect((await loader.load()).first.id, 'migrated-entry');
  });

  test(
      'real bundle search preserves known models and explicit truck identities',
      () async {
    final loader = VehicleDirectoryLoader(
      loadBundle: () async => bundle,
      fetch: (_) async => (statusCode: 503, body: ''),
    );
    final data = await loader.load();
    for (final fixture in [
      ('Toyota Corolla', 2, VehicleType.car),
      ('Toyota RAV4', 3, VehicleType.suv),
      ('Toyota HiAce', 3, VehicleType.van),
      ('BYD Atto 3', 2, VehicleType.suv),
      ('Toyota Hilux', 7, VehicleType.ute),
      ('Ford Ranger', 11, VehicleType.ute),
    ]) {
      final matches = VehicleLookupService.searchDirectory(data, fixture.$1);
      expect(matches.where((v) => v.vehicleType == fixture.$3).length,
          greaterThanOrEqualTo(fixture.$2),
          reason: fixture.$1);
    }
    final raw =
        (jsonDecode(bundle) as Map<String, dynamic>)['vehicles'] as List;
    expect(
        data.where((v) => v.vehicleType == VehicleType.truck).map((v) => v.id),
        raw.where((r) => r['type'] == 'truck').map((r) => r['id']));
    const unknown = 'synthetic no matching vehicle 914875';
    expect(VehicleLookupService.searchDirectory(data, unknown), isEmpty);
    expect(
        AustralianVehicleCatalog.resolveLookupEntries(
            unknown, VehicleLookupService.searchDirectory(data, unknown)),
        isEmpty);
  });

  test('broken bundle does not wait for remote or cache an empty result',
      () async {
    final pending = Completer<({int statusCode, String body})>();
    var assetRecovered = false;
    final loader = VehicleDirectoryLoader(
      loadBundle: () async => assetRecovered ? bundle : 'broken',
      fetch: (_) => pending.future,
    );
    final empty = await loader.loadForSearch();
    expect(empty, isEmpty);
    expect(AustralianVehicleCatalog.resolveLookupEntries('Toyota HiLux', empty),
        isNotEmpty);
    expect(pending.isCompleted, isFalse);
    final remote = loader.load();
    pending.complete((statusCode: 503, body: ''));
    expect(await remote, isEmpty);
    assetRecovered = true;
    expect(await loader.loadForSearch(), hasLength(getCount()));
    expect(await loader.load(), hasLength(getCount()));
  });

  testWidgets(
      'real vehicle setup search shows bundled models offline while refresh hangs',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pending = Completer<({int statusCode, String body})>();
    final requests = <Uri>[];
    final loader = VehicleDirectoryLoader(
      loadBundle: () async => bundle,
      fetch: (uri) {
        requests.add(uri);
        return pending.future;
      },
    );
    await tester.pumpWidget(MaterialApp(
        home: VehicleSetupFlow(
      onVehicleCreated: (_) {},
      searchVehicles: (query) =>
          AustralianVehicleCatalog.searchAsync(query, directoryLoader: loader),
    )));
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'Toyota Corolla');
    await tester.pumpAndSettle();
    expect(find.text('Car'), findsAtLeastNWidgets(2));
    expect(pending.isCompleted, isFalse);
    expect(requests, hasLength(1));
    expect(requests.single.query, isEmpty);
    await tester.enterText(field, 'BYD Atto 3');
    await tester.pumpAndSettle();
    expect(find.text('SUV'), findsAtLeastNWidgets(2));
    expect(pending.isCompleted, isFalse);
    await tester.enterText(field, 'synthetic no matching vehicle 914875');
    await tester.pumpAndSettle();
    expect(find.textContaining('No matching vehicles'), findsOneWidget);
    expect(find.text('Enter vehicle manually'), findsOneWidget);
    expect(requests, hasLength(1),
        reason: 'one shared refresh, never search text');
    pending.complete((statusCode: 503, body: ''));
    await tester.pumpAndSettle();
  });

  test('Body label serialization stays car', () {
    expect(VehicleType.car.displayName, 'Car');
    expect(VehicleType.car.shortCategoryName, 'Car');
    for (final raw in ['car', 'passenger']) {
      final result = VehicleLookupResult.fromJson({
        'type': raw,
        'make': 'Toyota',
        'model': 'Corolla',
      });
      expect(result.vehicleType, VehicleType.car);
      expect(result.toJson()['type'], 'car');
      expect(AustralianVehicleCatalogEntry.fromLookup(result).subtitle,
          startsWith('Car'));
    }
  });
}
