import 'package:flutter/material.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../state/app_state.dart';
import '../cpk/cpk_trip_entry_screen.dart';
import '../logbook/logbook_trip_entry_screen.dart';
import 'widgets/trip_evidence_badge.dart';

/// Screen 7 Polymorphic Router:
/// Routes to dedicated [CpkTripEntryScreen] or [LogbookTripEntryScreen] based on vehicle tax strategy.
/// Guarantees zero cross-method pollution and clean architecture separation.
class TripDetectionScreen extends StatelessWidget {
  final AppState appState;
  final Trip? detectedTrip;

  const TripDetectionScreen({
    super.key,
    required this.appState,
    this.detectedTrip,
  });

  static Future<void> show(BuildContext context, AppState appState,
      {Trip? trip}) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => entryFor(appState, trip)),
    );
  }

  // A vehicle switch during tracking must not change the captured method.
  static Widget entryFor(AppState state, Trip? trip) {
    final method = trip?.taxMethod ?? state.primaryVehicle?.taxMethod;
    if (method == TaxMethod.logbook) {
      return LogbookTripEntryScreen(
        appState: state,
        detectedTrip: trip,
        vehicleId: trip?.vehicleId,
      );
    }
    return CpkTripEntryScreen(
      appState: state,
      detectedTrip: trip,
      vehicleId: trip?.vehicleId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = entryFor(appState, detectedTrip);

    if (detectedTrip == null) {
      return content;
    }

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
            child: TripEvidenceBadge(detectedTrip!, appState: appState),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }
}
