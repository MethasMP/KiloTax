import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/map_tile_config.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';

/// Single owner for rendering trip route maps across KiloClaim.
///
/// Renders a native iOS Apple MapKit (`MKMapView`) route preview when running
/// on a real iOS device or simulator, and falls back to `FlutterMap` +
/// [MapTileConfig.buildTileLayer] (with [MapGridPainter] when unconfigured)
/// on Android, Web, macOS, and `flutter test`.
class NativeRouteMapView extends StatelessWidget {
  const NativeRouteMapView({
    super.key,
    required this.points,
    this.start,
    this.end,
    this.compact = false,
    this.cameraPadding,
    this.showAttributionWhenTiled = false,
  });

  static const String viewType = 'kiloclaim/native_map';

  final List<LatLng> points;
  final LatLng? start;
  final LatLng? end;
  final bool compact;
  final EdgeInsets? cameraPadding;
  final bool showAttributionWhenTiled;

  static bool get isSupported {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    return !Platform.environment.containsKey('FLUTTER_TEST');
  }

  List<LatLng> get _cameraPoints {
    if (points.length >= 2) return points;
    return [
      if (start != null) start!,
      if (end != null && end != start) end!,
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (isSupported) {
      return UiKitView(
        key: ValueKey((
          points.isNotEmpty ? points.first : null,
          points.isNotEmpty ? points.last : null,
          points.length,
          start,
          end,
          compact,
        )),
        viewType: viewType,
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        creationParams: <String, Object?>{
          'points': [
            for (final p in points) [p.latitude, p.longitude],
          ],
          if (start != null) 'start': [start!.latitude, start!.longitude],
          if (end != null) 'end': [end!.latitude, end!.longitude],
          'compact': compact,
        },
        creationParamsCodec: const StandardMessageCodec(),
      );
    }

    final fitPoints = _cameraPoints;
    if (fitPoints.isEmpty) {
      return const CustomPaint(painter: MapGridPainter());
    }

    final tileLayer = MapTileConfig.buildTileLayer();
    final fitPadding = cameraPadding ?? EdgeInsets.all(compact ? 15 : 32);

    return FlutterMap(
      key: ValueKey((fitPoints.first, fitPoints.last, fitPoints.length, compact)),
      options: MapOptions(
        backgroundColor: AppColor.surfaceMuted,
        initialCenter: fitPoints.first,
        initialZoom: 14,
        initialCameraFit: fitPoints.any((p) => p != fitPoints.first)
            ? CameraFit.coordinates(
                coordinates: fitPoints,
                padding: fitPadding,
                maxZoom: 16,
              )
            : null,
        interactionOptions:
            const InteractionOptions(flags: InteractiveFlag.none),
      ),
      children: [
        if (tileLayer != null)
          tileLayer
        else
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: MapGridPainter()),
            ),
          ),
        if (points.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: points,
                color: AppColor.brand,
                strokeWidth: compact ? 3 : 5.5,
                borderColor: Colors.white,
                borderStrokeWidth: 2,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (start != null && start != end)
              _endpointMarker(start!, AppColor.positiveStrong),
            if (end != null) _endpointMarker(end!, AppColor.brand),
          ],
        ),
        if (showAttributionWhenTiled && tileLayer != null)
          Align(
            alignment: Alignment.bottomRight,
            child: GestureDetector(
              onTap: () =>
                  launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
              child: ColoredBox(
                color: Colors.white,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                  child: Text(
                    '© OpenStreetMap',
                    textScaler: TextScaler.noScaling,
                    style: AppType.navLabel.copyWith(
                      fontWeight: FontWeight.w400,
                      color: AppColor.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Marker _endpointMarker(LatLng point, Color color) {
    final size = compact ? 9.0 : 15.0;
    return Marker(
      point: point,
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Colors.white, width: 2),
        ),
      ),
    );
  }
}

/// Subtle offline-safe vector grid painted behind route previews when no
/// external map tile server is configured.
class MapGridPainter extends CustomPainter {
  const MapGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColor.line.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    const step = 28.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
