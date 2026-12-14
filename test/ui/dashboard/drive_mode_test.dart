import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/tracking/location_permission_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/auto_tracking_status_pill.dart';
import 'package:kiloclaim/ui/screens/onboarding/widgets/permission_preprompt_screen.dart';
import 'package:kiloclaim/ui/screens/tracking/tracking_setup_screen.dart';
import 'package:provider/provider.dart';

class _State extends AppState {
  _State(this.locationPermissionStatus, this.isPreciseLocationEnabled,
      this.isLowPowerModeActive);
  @override
  final AppLocationPermissionStatus locationPermissionStatus;
  @override
  final bool isPreciseLocationEnabled;
  @override
  final bool isLowPowerModeActive;
  @override
  Future<void> refreshLocationPermission() async {}
}

void main() {
  const bg = AppLocationPermissionStatus.grantedBackground;
  for (final (status, precise, power, label, prompt) in [
    (AppLocationPermissionStatus.denied, true, false, 'Manual mode', true),
    (
      AppLocationPermissionStatus.grantedForeground,
      true,
      false,
      'App open only',
      true
    ),
    (
      AppLocationPermissionStatus.deniedForever,
      true,
      false,
      'Location access blocked',
      false
    ),
    (
      AppLocationPermissionStatus.serviceDisabled,
      true,
      false,
      'Location is off',
      false
    ),
    (bg, false, false, 'Limited accuracy', false),
    (bg, true, true, 'Low Power Mode', false),
    (bg, true, false, 'Auto-tracking on', false),
  ]) {
    testWidgets('Drive mode opens the right setup for $label', (tester) async {
      final state = _State(status, precise, power);
      addTearDown(state.dispose);
      await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
              home: Scaffold(
                  body: AutoTrackingStatusPill(
                      appState: state, dashboard: true)))));
      expect(find.text(label), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
          find.byType(prompt ? PermissionPrepromptScreen : TrackingSetupScreen),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
