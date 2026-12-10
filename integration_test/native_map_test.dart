import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kiloclaim/ui/screens/trips/widgets/native_route_map_view.dart';
import 'package:latlong2/latlong.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS native MapKit platform view registers without unregistered_view_type',
      (tester) async {
    final caughtErrors = <Object>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      caughtErrors.add(details.exception);
      previousOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    final previousPlatformOnError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      caughtErrors.add(error);
      return previousPlatformOnError?.call(error, stack) ?? false;
    };
    addTearDown(() => PlatformDispatcher.instance.onError = previousPlatformOnError);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 240,
            child: NativeRouteMapView(
              points: [
                LatLng(-33.879163, 151.197150),
                LatLng(-33.901350, 151.178339),
              ],
              start: LatLng(-33.879163, 151.197150),
              end: LatLng(-33.901350, 151.178339),
            ),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(seconds: 2));

    expect(find.byType(UiKitView), findsOneWidget);
    expect(
      caughtErrors.where((e) => e.toString().contains('unregistered_view_type')),
      isEmpty,
      reason: 'NativeRouteMapView must be registered on the active iOS FlutterEngine.',
    );
    expect(caughtErrors, isEmpty);
  });
}
