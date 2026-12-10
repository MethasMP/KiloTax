import 'package:flutter_map/flutter_map.dart';

/// Single source of truth for map tile configuration across KiloClaim.
///
/// Public OpenStreetMap tile servers (`tile.openstreetmap.org`, `tile.osm.org`)
/// are prohibited by OSM's Tile Usage Policy for commercial apps and trigger
/// `[flutter_map]` runtime warnings. Configure a commercial/self-hosted tile
/// server via `--dart-define=KILOCLAIM_MAP_TILES=https://.../{z}/{x}/{y}.png`.
/// When unconfigured, maps render an offline-safe vector route/marker canvas
/// without making external tile requests.
class MapTileConfig {
  MapTileConfig._();

  static const String _kiloclaimTiles =
      String.fromEnvironment('KILOCLAIM_MAP_TILES');
  static const String _legacyDrivelogTiles =
      String.fromEnvironment('DRIVELOG_MAP_TILES');

  static const List<String> disallowedPublicOsmHosts = [
    'tile.openstreetmap.org',
    'tile.osm.org',
  ];

  /// Returns `true` if [url] points to a public OpenStreetMap tile server.
  static bool isDisallowedPublicOsmUrl(String url) {
    final lower = url.toLowerCase();
    return disallowedPublicOsmHosts.any(lower.contains);
  }

  /// Resolves the configured tile URL template, or returns `''` when
  /// unconfigured or when [overrideUrl] / env points to a disallowed OSM host.
  static String resolveUrlTemplate([String? overrideUrl]) {
    final raw = (overrideUrl ??
            (_kiloclaimTiles.isNotEmpty
                ? _kiloclaimTiles
                : _legacyDrivelogTiles))
        .trim();
    if (raw.isEmpty) return '';
    if (isDisallowedPublicOsmUrl(raw)) {
      assert(
        false,
        'Public OpenStreetMap tile servers ($raw) are not permitted. '
        'Configure KILOCLAIM_MAP_TILES with a commercial/self-hosted provider.',
      );
      return '';
    }
    return raw;
  }

  /// Builds a [TileLayer] only when a compliant tile server is configured.
  static TileLayer? buildTileLayer({String? overrideUrl}) {
    final urlTemplate = resolveUrlTemplate(overrideUrl);
    if (urlTemplate.isEmpty) return null;
    return TileLayer(
      urlTemplate: urlTemplate,
      userAgentPackageName: 'com.kiloclaim.kiloclaim',
    );
  }
}
