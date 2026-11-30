import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/tracking/trip_boundary_fusion.dart';

void main() {
  group('TripBoundaryFusion', () {
    test('high-confidence sources auto-approve without review', () {
      for (final source in [
        DetectionSource.manual,
        DetectionSource.carPlayAudioRoute,
        DetectionSource.bluetoothCarAudio,
        DetectionSource.bluetoothHfpWithMotion,
      ]) {
        final score = TripBoundaryFusion.confidenceFor(source);
        expect(score, greaterThanOrEqualTo(TripBoundaryFusion.autoApproveThreshold));
        expect(TripBoundaryFusion.requiresReview(score), isFalse);
      }
    });

    test('motionAutomotiveOnly fallback routes to review queue', () {
      final score =
          TripBoundaryFusion.confidenceFor(DetectionSource.motionAutomotiveOnly);
      expect(score, lessThan(TripBoundaryFusion.autoApproveThreshold));
      expect(TripBoundaryFusion.requiresReview(score), isTrue);
    });

    test('hysteresis window bridges brief disconnects under 90s', () {
      final disconnectedAt = DateTime(2026, 11, 30, 9, 0, 0);
      final beforeWindow = DateTime(2026, 11, 30, 9, 1, 29);
      final atWindow = DateTime(2026, 11, 30, 9, 1, 30);

      expect(
        TripBoundaryFusion.shouldEndTrip(
          disconnectedAt: disconnectedAt,
          now: beforeWindow,
        ),
        isFalse,
      );
      expect(
        TripBoundaryFusion.shouldEndTrip(
          disconnectedAt: disconnectedAt,
          now: atWindow,
        ),
        isTrue,
      );
    });
  });
}
