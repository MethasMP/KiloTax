import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/vehicle/vehicle_classification_engine.dart';
import 'package:kiloclaim/services/vehicle/vehicle_lookup_service.dart';

/// Pre-publish check: stricter optional-fact quality than runtime (which
/// safely falls back to unknown). Reuse the loader and classifier so this
/// check cannot develop its own different eligibility rule.
Future<({Map<VehicleTaxEligibility, int> eligibility, int unknownBody})>
    validateCatalog(String raw) async {
  final decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic> ||
      decoded['version'] is! String ||
      !RegExp(r'^\d+(\.\d+)*$').hasMatch(decoded['version'] as String) ||
      decoded['vehicles'] is! List) {
    throw const FormatException('Invalid catalog envelope or numeric version');
  }
  final rows = decoded['vehicles'] as List;
  final directory = await VehicleDirectoryLoader(
    loadBundle: () async => raw,
    fetch: (_) async => (statusCode: 404, body: ''),
  ).load();
  if (directory.isEmpty || directory.length != rows.length) {
    throw const FormatException(
        'App loader rejected catalog: check total, minimum coverage, duplicate IDs, and required fields');
  }

  final counts = {for (final e in VehicleTaxEligibility.values) e: 0};
  var unknownBody = 0;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i] as Map<String, dynamic>;
    final vehicle = directory[i];
    final payload = row['payload_kg'];
    final seats = row['seating_capacity'];

    // Omitted/null = unknown, never zero or a guessed default.
    if (payload != null &&
        !VehicleClassificationEngine.validPayload(
            payload is num ? payload.toDouble() : null)) {
      throw FormatException('${vehicle.id}: invalid designed payload_kg');
    }
    if (seats != null &&
        !VehicleClassificationEngine.validSeating(
            seats is int ? seats : null)) {
      throw FormatException(
          '${vehicle.id}: invalid seating_capacity (integer)');
    }
    for (final (key, fact) in [
      ('payload_kg_source', payload),
      ('seating_capacity_source', seats),
    ]) {
      final source = row[key];
      if (fact == null && source == null) continue;
      final uri = source is String ? Uri.tryParse(source) : null;
      if (fact == null ||
          uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty) {
        throw FormatException(
            '${vehicle.id}: $key must link to evidence for a supplied fact');
      }
    }
    if (!vehicle.hasKnownBodyType) unknownBody++;
    final status = VehicleClassificationEngine.eligibility(Vehicle(
      id: vehicle.id,
      make: vehicle.make,
      model: vehicle.model,
      vehicleType: vehicle.vehicleType,
      payloadKg: vehicle.payloadKg,
      seatingCapacity: vehicle.seatingCapacity,
    ));
    counts[status] = counts[status]! + 1;
  }
  return (eligibility: counts, unknownBody: unknownBody);
}

/// Compare a changed proposal against the previous canonical using the
/// production loader's rollback/coverage rules. A real version increment
/// is needed, not an equivalent spelling with trailing zero components.
Future<void> validateCatalogUpdate(String previous, String candidate) async {
  final before = jsonDecode(previous) as Map<String, dynamic>;
  final after = jsonDecode(candidate) as Map<String, dynamic>;
  if (jsonEncode(before) == jsonEncode(after)) return;
  List<int> versionParts(String value) {
    final parts = value.split('.').map(int.parse).toList();
    while (parts.length > 1 && parts.last == 0) {
      parts.removeLast();
    }
    return parts;
  }

  if (versionParts(before['version'] as String).join('.') ==
      versionParts(after['version'] as String).join('.')) {
    throw const FormatException('Changed catalog requires a new version');
  }
  var attempts = 0;
  final loader = VehicleDirectoryLoader(
    loadBundle: () async => previous,
    fetch: (_) async {
      attempts++;
      return (statusCode: 200, body: candidate);
    },
  );
  final accepted = await loader.load();
  // A rejected primary is retried at the CDN and then falls back to the
  // previous bundle. A single successful primary proves runtime acceptance.
  if (attempts != 1 || accepted.length != after['total']) {
    throw const FormatException(
        'App loader rejected catalog update or rollback');
  }
}

void main() {
  // Explicitly set VEHICLE_CATALOG_FILE to validate a proposed update before
  // replacing the canonical JSON. No upload or network is involved.
  final canonicalPath = VehicleLookupService.bundledAsset;
  late String canonical;
  setUpAll(() async {
    canonical = await File(canonicalPath).readAsString();
  });

  test('proposed catalog passes pre-publish quality gate', () async {
    final path = Platform.environment['VEHICLE_CATALOG_FILE'] ?? canonicalPath;
    final raw = await File(path).readAsString();
    final result = await validateCatalog(raw);
    final baseline = Platform.environment['VEHICLE_CATALOG_BASELINE'] ??
        (path == canonicalPath ? null : canonicalPath);
    if (baseline != null) {
      await validateCatalogUpdate(await File(baseline).readAsString(), raw);
    }
    final total = result.eligibility.values.fold(0, (a, b) => a + b);
    // ignore: avoid_print
    print('Catalog: $path; total: $total; '
        'eligibleCar: ${result.eligibility[VehicleTaxEligibility.eligibleCar]}; '
        'nonCar: ${result.eligibility[VehicleTaxEligibility.nonCar]}; '
        'needsCapacity: ${result.eligibility[VehicleTaxEligibility.needsCapacity]}; '
        'unknownBody: ${result.unknownBody}');
    expect(total, (jsonDecode(raw) as Map<String, dynamic>)['total']);
  });

  String mutate(void Function(Map<String, dynamic>, List) update) {
    final data = jsonDecode(canonical) as Map<String, dynamic>;
    update(data, data['vehicles'] as List);
    return jsonEncode(data);
  }

  test('new model facts and unresolved identity use the same runtime rule',
      () async {
    final baseline = await validateCatalog(canonical);
    final raw = mutate((data, rows) {
      for (final (suffix, payload, seats, type) in [
        ('eligible', 999, 8, 'suv'),
        ('payload-boundary', 1000, 8, 'ute'),
        ('seat-boundary', null, 9, 'van'),
        ('unknown', null, null, 'unknown'),
      ]) {
        rows.add({
          'id': 'synthetic-publish-test-$suffix',
          'make': 'Future Fixture',
          'model': 'Unseen Model $suffix',
          'variant': '',
          'display_name': 'Future Fixture Unseen Model $suffix',
          'type': type,
          'engine': '',
          'fuel': 'Diesel',
          'payload_kg': payload,
          'seating_capacity': seats,
          if (payload != null)
            'payload_kg_source': 'https://example.invalid/fixture',
          if (seats != null)
            'seating_capacity_source': 'https://example.invalid/fixture',
        });
      }
      data['total'] = rows.length;
    });
    final result = await validateCatalog(raw);
    expect(result.eligibility[VehicleTaxEligibility.eligibleCar],
        baseline.eligibility[VehicleTaxEligibility.eligibleCar]! + 1);
    expect(result.eligibility[VehicleTaxEligibility.nonCar],
        baseline.eligibility[VehicleTaxEligibility.nonCar]! + 2);
    expect(result.eligibility[VehicleTaxEligibility.needsCapacity],
        baseline.eligibility[VehicleTaxEligibility.needsCapacity]! + 1);
    expect(result.unknownBody, baseline.unknownBody + 1);
  });

  test('changed proposals must increment version and retain known coverage',
      () async {
    final previousVersion =
        (jsonDecode(canonical) as Map<String, dynamic>)['version'] as String;
    final updated = mutate((data, _) {
      data['version'] = '$previousVersion.1';
      data['updated_at'] = '2099-01-01';
    });
    await validateCatalogUpdate(canonical, updated);
    for (final rejected in [
      mutate((data, _) => data['updated_at'] = '2099-01-01'),
      mutate((data, _) {
        data['version'] = '$previousVersion.0';
        data['updated_at'] = '2099-01-01';
      }),
      mutate((data, _) => data['version'] = '0'),
      mutate((data, rows) {
        data['version'] = '$previousVersion.1';
        final known = rows.firstWhere((r) => r['seating_capacity'] != null);
        known.remove('seating_capacity');
        known.remove('seating_capacity_source');
      }),
    ]) {
      await expectLater(
          validateCatalogUpdate(canonical, rejected), throwsFormatException);
    }
  });

  test('reject malformed catalogs and supplied invalid capacity facts',
      () async {
    for (final raw in [
      mutate((data, _) => data['version'] = 'unknown'),
      mutate((data, _) => data['total'] = 0),
      mutate((_, rows) => rows[1] = rows[0]),
      mutate((_, rows) => rows.first.remove('make')),
      for (final payload in [-1, 0, '999'])
        mutate((_, rows) => rows.first['payload_kg'] = payload),
      for (final seats in [0, -1, 8.5, '8'])
        mutate((_, rows) => rows.first['seating_capacity'] = seats),
      mutate((_, rows) => rows.first['payload_kg'] = 999),
      mutate((_, rows) {
        rows.first['seating_capacity'] = 8;
        rows.first['seating_capacity_source'] = 'not a URL';
      }),
      mutate((_, rows) =>
          rows.first['payload_kg_source'] = 'https://example.invalid/fixture'),
    ]) {
      await expectLater(validateCatalog(raw), throwsFormatException);
    }
  });
}
