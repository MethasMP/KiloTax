import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/config/map_tile_config.dart';

void main() {
  group('Map tile policy architecture', () {
    test('no file in lib/ outside MapTileConfig references public OSM tile servers',
        () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final violations = <String>[];
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalizedPath = entity.path.replaceAll('\\', '/');
        if (normalizedPath == 'lib/core/config/map_tile_config.dart') continue;

        final content = entity.readAsStringSync();
        for (final host in MapTileConfig.disallowedPublicOsmHosts) {
          if (content.contains(host)) {
            violations.add('$normalizedPath references disallowed host "$host"');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Use MapTileConfig.buildTileLayer() in '
            'lib/core/config/map_tile_config.dart instead of public OSM tile servers.',
      );
    });

    test('no file in lib/ outside MapTileConfig instantiates TileLayer directly',
        () {
      final libDir = Directory('lib');
      final violations = <String>[];
      final directTileLayer = RegExp(r'\bTileLayer\s*\(');

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalizedPath = entity.path.replaceAll('\\', '/');
        if (normalizedPath == 'lib/core/config/map_tile_config.dart') continue;

        final content = entity.readAsStringSync();
        if (directTileLayer.hasMatch(content)) {
          violations.add(
            '$normalizedPath instantiates TileLayer() directly; '
            'use MapTileConfig.buildTileLayer() instead.',
          );
        }
      }

      expect(violations, isEmpty);
    });

    test(
        'no file in lib/ outside NativeRouteMapView instantiates FlutterMap directly',
        () {
      final libDir = Directory('lib');
      final violations = <String>[];
      final directFlutterMap = RegExp(r'\bFlutterMap\s*\(');

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalizedPath = entity.path.replaceAll('\\', '/');
        if (normalizedPath ==
            'lib/ui/screens/trips/widgets/native_route_map_view.dart') {
          continue;
        }

        final content = entity.readAsStringSync();
        if (directFlutterMap.hasMatch(content)) {
          violations.add(
            '$normalizedPath instantiates FlutterMap() directly; '
            'use NativeRouteMapView instead.',
          );
        }
      }

      expect(violations, isEmpty);
    });
  });

  group('MapTileConfig behavior', () {
    test('defaults to offline-safe empty config with no TileLayer', () {
      expect(MapTileConfig.resolveUrlTemplate(), isEmpty);
      expect(MapTileConfig.buildTileLayer(), isNull);
    });

    test('detects and rejects public OpenStreetMap tile URLs', () {
      expect(
        MapTileConfig.isDisallowedPublicOsmUrl(
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        ),
        isTrue,
      );
      expect(
        MapTileConfig.isDisallowedPublicOsmUrl(
          'https://a.tile.osm.org/{z}/{x}/{y}.png',
        ),
        isTrue,
      );
      expect(
        () => MapTileConfig.resolveUrlTemplate(
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        ),
        throwsAssertionError,
      );
    });

    test('builds TileLayer when a custom non-OSM tile URL is provided', () {
      final layer = MapTileConfig.buildTileLayer(
        overrideUrl: 'https://tiles.kiloclaim.com.au/{z}/{x}/{y}.png',
      );
      expect(layer, isNotNull);
      expect(
        layer!.urlTemplate,
        'https://tiles.kiloclaim.com.au/{z}/{x}/{y}.png',
      );
    });
  });
}
