import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../data/models/vehicle.dart';

/// Normalized Vehicle Lookup Model
/// Direct keys for zero confusion: id, make, model, variant, displayName, vehicleType, engineCapacity, fuelType
class VehicleLookupResult {
  final String id;
  final String make;
  final String model;
  final String variant;
  final String displayName;
  final VehicleType vehicleType;
  final bool hasKnownBodyType;
  final double? payloadKg;
  final int? seatingCapacity;
  final String engineCapacity;
  final String fuelType;

  VehicleLookupResult({
    required this.id,
    required this.make,
    required this.model,
    required this.variant,
    required this.displayName,
    required this.vehicleType,
    this.hasKnownBodyType = true,
    this.payloadKg,
    this.seatingCapacity,
    required this.engineCapacity,
    this.fuelType = 'Diesel',
  });

  String get atoCategoryLabel {
    switch (vehicleType) {
      case VehicleType.ute:
        return 'Ute';
      case VehicleType.van:
        return 'Delivery Van';
      case VehicleType.truck:
        return 'Light Truck';
      case VehicleType.suv:
        return 'SUV / 4WD';
      case VehicleType.car:
        return 'Passenger Car';
    }
  }

  factory VehicleLookupResult.fromJson(Map<String, dynamic> json) {
    final typeStr = (json['type'] ?? '').toString().trim().toLowerCase();
    final make = (json['make'] ?? '').toString();
    final model = (json['model'] ?? '').toString();
    final variant = (json['variant'] ?? '').toString();

    // EV describes propulsion, not body type. Resolve only the exact
    // known models in our directory (manufacturer AU specifications).
    final modelKey =
        '${make.trim().toLowerCase()} ${model.trim().toLowerCase()}';
    const knownElectricBodies = {
      'tesla model y': VehicleType.suv,
      'tesla model 3': VehicleType.car,
      'byd atto 3': VehicleType.suv,
      'byd seal': VehicleType.car,
      'mg mg4': VehicleType.car,
      'polestar polestar 2': VehicleType.car,
    };
    final explicitBody = switch (typeStr) {
      'van' => VehicleType.van,
      'ute' => VehicleType.ute,
      'suv' => VehicleType.suv,
      'truck' => VehicleType.truck,
      'car' || 'passenger' => VehicleType.car,
      _ => null,
    };
    final documentedBody = explicitBody ??
        knownElectricBodies[modelKey] ??
        (RegExp(r'\bsuv\b', caseSensitive: false).hasMatch(variant)
            ? VehicleType.suv
            : null);
    // Keep a compatible concrete value for callers, but never expose an
    // unknown category as a selectable search result.
    final vehicleType = documentedBody ?? VehicleType.car;
    final displayName = json['display_name'] ?? '$make $model $variant'.trim();

    return VehicleLookupResult(
      id: (json['id'] ?? '').toString(),
      make: make,
      model: model,
      variant: variant,
      displayName: displayName,
      vehicleType: vehicleType,
      hasKnownBodyType: documentedBody != null,
      payloadKg: json['payload_kg'] is num &&
              (json['payload_kg'] as num).isFinite &&
              (json['payload_kg'] as num) > 0
          ? (json['payload_kg'] as num).toDouble()
          : null,
      seatingCapacity: json['seating_capacity'] is int &&
              (json['seating_capacity'] as int) > 0
          ? json['seating_capacity'] as int
          : null,
      engineCapacity: (json['engine'] ?? '').toString(),
      fuelType: (json['fuel'] ?? 'Diesel').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'make': make,
        'model': model,
        'variant': variant,
        'display_name': displayName,
        'type': hasKnownBodyType ? vehicleType.name : null,
        if (payloadKg != null) 'payload_kg': payloadKg,
        if (seatingCapacity != null) 'seating_capacity': seatingCapacity,
        'engine': engineCapacity,
        'fuel': fuelType,
      };
}

/// Validated remote directory with a complete bundled offline snapshot.
typedef VehicleDirectoryFetch = Future<({int statusCode, String body})>
    Function(Uri);

class VehicleDirectoryLoader {
  VehicleDirectoryLoader({
    required this.fetch,
    required this.loadBundle,
    DateTime Function()? now,
    this.requestTimeout = const Duration(seconds: 3),
    this.remoteTtl = const Duration(minutes: 30),
    this.offlineRetry = const Duration(minutes: 5),
  }) : now = now ?? DateTime.now;

  final VehicleDirectoryFetch fetch;
  final Future<String> Function() loadBundle;
  final DateTime Function() now;
  final Duration requestTimeout, remoteTtl, offlineRetry;

  List<VehicleLookupResult>? _cached;
  DateTime? _expiresAt;
  String? _cachedVersion;
  Future<List<VehicleLookupResult>>? _loading;
  Future<({String version, List<VehicleLookupResult> vehicles})?>? _bundled;

  Future<List<VehicleLookupResult>> load() {
    if (_cached != null && now().isBefore(_expiresAt!)) {
      return Future.value(_cached!);
    }
    return _loading ??= _refresh().whenComplete(() => _loading = null);
  }

  /// Ordinary search is truly offline-first: await only bundled local
  /// data, never HTTP. The optional refresh carries no query text and only
  /// affects subsequent searches. Even a failed bundle leaves manual entry
  /// and the small explicit local catalog available without a network wait.
  Future<List<VehicleLookupResult>> loadForSearch() async {
    final local = _cached ?? (await _readBundle())?.vehicles;
    unawaited(load());
    return local ?? const [];
  }

  Future<({String version, List<VehicleLookupResult> vehicles})?>
      _readBundle() => _bundled ??= _validateBundle().then((bundle) {
            if (bundle == null) _bundled = null;
            return bundle;
          });

  Future<({String version, List<VehicleLookupResult> vehicles})?>
      _validateBundle() async {
    try {
      final data = _parse(await loadBundle());
      if (data.vehicles.length < VehicleLookupService.minimumRows) {
        throw const FormatException('Incomplete bundled vehicle directory');
      }
      return data;
    } catch (_) {
      debugPrint('[VehicleLookup] Bundled directory unavailable');
      return null;
    }
  }

  // A response is atomic: never silently discard malformed or duplicate rows.
  static ({String version, List<VehicleLookupResult> vehicles}) _parse(
      String raw) {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> ||
        data['version'] is! String ||
        (data['version'] as String).trim().isEmpty ||
        data['total'] is! int ||
        data['vehicles'] is! List) {
      throw const FormatException('Invalid vehicle directory envelope');
    }
    final rows = data['vehicles'] as List;
    if (rows.isEmpty || rows.length != data['total']) {
      throw const FormatException('Incomplete vehicle directory');
    }
    final ids = <String>{};
    final vehicles = <VehicleLookupResult>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic> ||
          ['id', 'make', 'model', 'display_name', 'type', 'fuel'].any((key) =>
              row[key] is! String || (row[key] as String).trim().isEmpty) ||
          ['variant', 'engine'].any((key) => row[key] is! String) ||
          !ids.add((row['id'] as String).trim())) {
        throw const FormatException('Invalid or duplicate vehicle record');
      }
      vehicles.add(VehicleLookupResult.fromJson(row));
    }
    return (
      version: data['version'] as String,
      vehicles: List.unmodifiable(vehicles)
    );
  }

  static int? _compareVersion(String a, String b) {
    final numeric = RegExp(r'^\d+(\.\d+)*$');
    if (!numeric.hasMatch(a) || !numeric.hasMatch(b)) return null;
    final left = a.split('.').map(int.parse).toList();
    final right = b.split('.').map(int.parse).toList();
    final n = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < n; i++) {
      final comparison = (i < left.length ? left[i] : 0)
          .compareTo(i < right.length ? right[i] : 0);
      if (comparison != 0) return comparison;
    }
    return 0;
  }

  static bool _preservesCoverage(
      ({String version, List<VehicleLookupResult> vehicles}) remote,
      String previousVersion,
      List<VehicleLookupResult> previous) {
    final order = _compareVersion(remote.version, previousVersion);
    if (order != null && order < 0) return false;
    final remoteById = {
      for (final vehicle in remote.vehicles) vehicle.id: vehicle
    };
    // A known identity cannot become unselectable merely because its body
    // metadata was lost in transit. Explicit unknown new rows are allowed.
    if (previous.any((vehicle) =>
        vehicle.hasKnownBodyType &&
        remoteById.containsKey(vehicle.id) &&
        !remoteById[vehicle.id]!.hasKnownBodyType)) {
      return false;
    }
    if (previous.any((vehicle) {
      final candidate = remoteById[vehicle.id];
      return candidate != null &&
          ((vehicle.payloadKg != null && candidate.payloadKg == null) ||
              (vehicle.seatingCapacity != null &&
                  candidate.seatingCapacity == null));
    })) return false;
    // Only a deliberately newer, fully declared directory may migrate IDs.
    if (order != null && order > 0) return true;
    return previous.every((vehicle) => remoteById.containsKey(vehicle.id));
  }

  Future<List<VehicleLookupResult>> _refresh() async {
    // Validate the trusted bundled snapshot first. Its actual row count is
    // the remote completeness floor; a corrupt bundle must not lower it.
    final bundle = await _readBundle();
    final minimumRows =
        bundle?.vehicles.length ?? VehicleLookupService.minimumRows;
    for (final url in [
      VehicleLookupService.primaryUrl,
      VehicleLookupService.cdnUrl
    ]) {
      try {
        final response = await fetch(Uri.parse(url)).timeout(requestTimeout);
        if (response.statusCode != 200) continue;
        final remote = _parse(response.body);
        if (remote.vehicles.length < minimumRows) continue;
        if (bundle != null &&
            !_preservesCoverage(remote, bundle.version, bundle.vehicles)) {
          continue;
        }
        if (_cached != null &&
            !_preservesCoverage(remote, _cachedVersion!, _cached!)) {
          continue;
        }
        return _remember(remote.vehicles, remote.version, remoteTtl);
      } catch (_) {
        debugPrint(
            '[VehicleLookup] Remote directory unavailable; try fallback');
      }
    }
    // Prefer previously validated remote data if a refresh fails rather
    // than losing models added since the bundled release.
    if (_cached != null)
      return _remember(_cached!, _cachedVersion!, offlineRetry);
    if (bundle != null)
      return _remember(bundle.vehicles, bundle.version, offlineRetry);
    // The legacy hardcoded local catalog remains available to searchAsync;
    // no broken empty list is remembered, so the next request can retry.
    return const [];
  }

  List<VehicleLookupResult> _remember(
      List<VehicleLookupResult> vehicles, String version, Duration ttl) {
    _cached = vehicles;
    _cachedVersion = version;
    _expiresAt = now().add(ttl);
    return vehicles;
  }
}

class VehicleLookupService {
  static const String primaryUrl =
      'https://raw.githubusercontent.com/MethasMP/KiloTax/main/australia_vehicles.json';

  static const String cdnUrl =
      'https://cdn.jsdelivr.net/gh/MethasMP/KiloTax@main/australia_vehicles.json';

  // The repository-root JSON is the single source: Flutter packages that
  // exact file and both remote endpoints serve it. Never maintain a second copy.
  static const String bundledAsset = 'australia_vehicles.json';
  // Emergency integrity floor only if the bundled snapshot itself fails.
  static const int minimumRows = 147;

  static final _loader = VehicleDirectoryLoader(
    fetch: _fetch,
    loadBundle: () => rootBundle.loadString(bundledAsset),
  );

  static Future<({int statusCode, String body})> _fetch(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      return await (() async {
        final request = await client.getUrl(uri);
        request.headers
            .set('User-Agent', 'KiloClaim-ATO/1.0 (Privacy-First Client)');
        final response = await request.close();
        if (response.statusCode != 200) {
          return (statusCode: response.statusCode, body: '');
        }
        return (
          statusCode: response.statusCode,
          body: await response.transform(utf8.decoder).join()
        );
      })()
          .timeout(const Duration(seconds: 3));
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<VehicleLookupResult>> getVehicleDirectory() =>
      _loader.loadForSearch();

  /// Multi-token Search across make, model, variant, and display_name
  static Future<List<VehicleLookupResult>> search(String query,
      {VehicleDirectoryLoader? directoryLoader}) async {
    return searchDirectory(
        await (directoryLoader ?? _loader).loadForSearch(), query);
  }

  @visibleForTesting
  static List<VehicleLookupResult> searchDirectory(
      List<VehicleLookupResult> list, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return list;

    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    return list.where((v) {
      final target =
          '${v.make} ${v.model} ${v.variant} ${v.engineCapacity} ${v.displayName}'
              .toLowerCase();
      return tokens.every((token) => target.contains(token));
    }).toList();
  }

  /// Lookup plate against directory (Requires official state/national Transport API key).
  /// In client without paid PlateAPI subscription, returns null gracefully so the user
  /// selects their vehicle instantly via the Australian Vehicle Catalog.
  static Future<VehicleLookupResult?> lookup({
    required String state,
    required String plate,
  }) async {
    return null;
  }
}
