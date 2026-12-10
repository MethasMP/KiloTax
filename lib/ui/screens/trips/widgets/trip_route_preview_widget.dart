import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../services/tracking/road_snap_routing_service.dart';
import '../../../../data/models/trip.dart';
import 'native_route_map_view.dart';

class TripRoutePreviewWidget extends StatelessWidget {
  final String? routePolyline;
  final Trip? trip;
  final String origin;
  final String destination;
  final double distanceKm;
  final bool isEstimated;
  final Map<String, dynamic>? detectedPoi;

  const TripRoutePreviewWidget({
    super.key,
    this.routePolyline,
    this.trip,
    required this.origin,
    required this.destination,
    required this.distanceKm,
    this.isEstimated = false,
    this.detectedPoi,
  });

  @override
  Widget build(BuildContext context) {
    final route = _TripMapData(routePolyline, trip);
    final merchantName = detectedPoi?['merchantName'] as String?;
    if (route.points.isEmpty && merchantName == null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColor.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (route.points.isNotEmpty) ...[
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
              child: Semantics(
                label: 'Trip map from $origin to $destination',
                child: SizedBox(height: 248, child: _TripMap(data: route)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                route.line.length < 2
                    ? 'Recorded locations only'
                    : isEstimated
                        ? 'Reconstructed route'
                        : 'Saved route',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColor.inkMuted,
                    ),
              ),
            ),
          ],
          if (merchantName != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: const BoxDecoration(
                color: AppColor.brandTint,
                border: Border(
                  top: BorderSide(color: AppColor.line),
                ),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.store,
                      size: 16, color: AppColor.brand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          merchantName,
                          style: AppType.secondary.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColor.brand,
                          ),
                        ),
                        Text(
                          'Recognised Trade Supplier · Review purpose before claiming',
                          style: AppType.navLabel.copyWith(
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class TripRouteThumbnail extends StatelessWidget {
  const TripRouteThumbnail({super.key, required this.trip});
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final data = _TripMapData(trip.routePolyline, trip);
    if (data.points.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 100,
          height: 76,
          child: _TripMap(data: data, compact: true),
        ),
      ),
    );
  }
}

class _TripMapData {
  _TripMapData(String? encoded, Trip? trip)
      : line = _decode(encoded),
        origin = _location(trip?.startLat, trip?.startLng),
        destination = _location(trip?.endLat, trip?.endLng);

  final List<LatLng> line;
  final LatLng? origin;
  final LatLng? destination;

  List<LatLng> get points => line.length >= 2
      ? line
      : {if (origin != null) origin!, if (destination != null) destination!}
          .toList();

  static List<LatLng> _decode(String? encoded) {
    final points = [
      for (final point in RoadSnapRoutingService.decodePolyline(encoded ?? ''))
        if (_location(point.lat, point.lng) case final location?) location,
    ];
    return points.length >= 2 && points.any((point) => point != points.first)
        ? points
        : const [];
  }

  static LatLng? _location(double? lat, double? lng) {
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 85 ||
        lng.abs() > 180 ||
        (lat == 0 && lng == 0)) {
      return null;
    }
    return LatLng(lat, lng);
  }
}

class _TripMap extends StatelessWidget {
  const _TripMap({required this.data, this.compact = false});

  final _TripMapData data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final points = data.points;
    final first = data.line.length >= 2 ? points.first : data.origin;
    final last = data.line.length >= 2 ? points.last : data.destination;
    return NativeRouteMapView(
      points: data.line,
      start: first,
      end: last,
      compact: compact,
      showAttributionWhenTiled: true,
    );
  }
}
