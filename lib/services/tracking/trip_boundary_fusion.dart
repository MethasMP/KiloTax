/// Represents how a trip boundary (start/stop) was detected.
enum DetectionSource {
  bluetoothCarAudio,
  carPlayAudioRoute,
  bluetoothHfpWithMotion,
  motionAutomotiveOnly,
  manual,
}

/// Evaluates sensor fusion signals for trip boundary detection and review routing.
class TripBoundaryFusion {
  static const double autoApproveThreshold = 0.70;
  static const Duration defaultHysteresisWindow = Duration(seconds: 90);

  /// Returns a confidence score in [0.0, 1.0] for the given [source].
  static double confidenceFor(DetectionSource source) {
    switch (source) {
      case DetectionSource.manual:
        return 1.0;
      case DetectionSource.carPlayAudioRoute:
        return 0.95;
      case DetectionSource.bluetoothCarAudio:
        return 0.92;
      case DetectionSource.bluetoothHfpWithMotion:
        return 0.85;
      case DetectionSource.motionAutomotiveOnly:
        return 0.55;
    }
  }

  /// Whether a trip with [confidence] should be routed to the Review queue.
  static bool requiresReview(double confidence) =>
      confidence < autoApproveThreshold;

  /// Returns true if a signal loss has lasted at least [hysteresisWindow],
  /// meaning the trip should be finalized rather than bridged.
  static bool shouldEndTrip({
    required DateTime disconnectedAt,
    required DateTime now,
    Duration hysteresisWindow = defaultHysteresisWindow,
  }) {
    return now.difference(disconnectedAt) >= hysteresisWindow;
  }
}
