import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';

import 'device_matrix_harness.dart';

/// Default pixel-diff tolerance (0.5%) so cross-OS font anti-aliasing
/// differences (macOS vs Linux CI) do not cause false negatives while real
/// layout shifts, overlaps, or clipping still fail CI.
const double kDefaultGoldenPrecisionTolerance = 0.005;

/// Canonical compact phone profile (OPPO 3-button insets, 1.0x text scale).
const DeviceProfile kGoldenCompactProfile = DeviceProfile(
  id: 'compact_360x780_1x',
  logicalSize: Size(360, 780),
  viewPadding: FakeViewPadding(top: 38, bottom: 48),
  textScaler: TextScaler.linear(1.0),
);

/// Canonical accessibility profile (360x780, 3-button insets, 2.0x text scale).
const DeviceProfile kGoldenAccessibilityProfile = DeviceProfile(
  id: 'a11y_360x780_2x',
  logicalSize: Size(360, 780),
  viewPadding: FakeViewPadding(top: 38, bottom: 48),
  textScaler: TextScaler.linear(2.0),
);

/// Canonical unfolded foldable / expanded profile (673x841, 1.0x text scale).
const DeviceProfile kGoldenFoldableProfile = DeviceProfile(
  id: 'foldable_673x841_1x',
  logicalSize: Size(673, 841),
  viewPadding: FakeViewPadding(top: 24, bottom: 24),
  textScaler: TextScaler.linear(1.0),
);

/// The 3 canonical responsive scenarios captured by [pumpResponsiveGoldenMatrix].
const List<DeviceProfile> kCanonicalGoldenProfiles = <DeviceProfile>[
  kGoldenCompactProfile,
  kGoldenAccessibilityProfile,
  kGoldenFoldableProfile,
];

/// A [LocalFileComparator] that tolerates small sub-pixel font anti-aliasing
/// variance up to [precisionTolerance] (default `0.005`, i.e. 0.5%).
class TolerantGoldenFileComparator extends LocalFileComparator {
  TolerantGoldenFileComparator(
    super.testFile, {
    this.precisionTolerance = kDefaultGoldenPrecisionTolerance,
  }) : assert(
          precisionTolerance >= 0.0 && precisionTolerance <= 1.0,
          'precisionTolerance must be between 0.0 and 1.0.',
        );

  /// Maximum fraction of differing pixels allowed before failing the test.
  final double precisionTolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final ComparisonResult result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );

    if (result.passed) {
      result.dispose();
      return true;
    }

    if (result.diffPercent <= precisionTolerance) {
      debugPrint(
        'Golden "$golden" matched within tolerance: '
        '${(result.diffPercent * 100).toStringAsFixed(3)}% <= '
        '${(precisionTolerance * 100).toStringAsFixed(3)}%.',
      );
      result.dispose();
      return true;
    }

    final String error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

/// Installs [TolerantGoldenFileComparator] for the current test using the
/// active [LocalFileComparator]'s base directory and restores the previous
/// comparator on teardown.
void installTolerantGoldenComparator({
  double precisionTolerance = kDefaultGoldenPrecisionTolerance,
}) {
  final GoldenFileComparator previousComparator = goldenFileComparator;
  if (previousComparator is LocalFileComparator) {
    final Uri syntheticTestFile =
        previousComparator.basedir.resolve('_golden_matrix_test.dart');
    goldenFileComparator = TolerantGoldenFileComparator(
      syntheticTestFile,
      precisionTolerance: precisionTolerance,
    );
    addTearDown(() {
      goldenFileComparator = previousComparator;
    });
  }
}

/// Renders [build] across [profiles] (defaulting to [kCanonicalGoldenProfiles])
/// using bundled Inter fonts, [AppTheme.light], `disableAnimations: true`, and
/// [TolerantGoldenFileComparator].
///
/// Captures a deterministic golden per profile at
/// `<goldenDirectory>/<name>_<profile.id>.png`.
Future<void> pumpResponsiveGoldenMatrix(
  WidgetTester tester, {
  required String name,
  required WidgetBuilder build,
  List<DeviceProfile> profiles = kCanonicalGoldenProfiles,
  double precisionTolerance = kDefaultGoldenPrecisionTolerance,
  String goldenDirectory = 'goldens',
  Future<void> Function(DeviceProfile profile)? onProfilePumped,
}) async {
  await loadKiloClaimTestFonts();
  installTolerantGoldenComparator(precisionTolerance: precisionTolerance);
  addTearDown(tester.view.reset);

  try {
    for (var index = 0; index < profiles.length; index++) {
      final DeviceProfile profile = profiles[index];
      final EdgeInsets edgeInsets = profile.viewPaddingInsets;
      final ValueKey<String> boundaryKey =
          ValueKey<String>('golden-matrix-boundary-$name-$index-${profile.id}');

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = profile.logicalSize;
      tester.view.viewPadding = profile.viewPadding;
      tester.view.padding = profile.viewPadding;
      tester.view.viewInsets = FakeViewPadding.zero;

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            key: ValueKey<String>('golden-matrix-app-$name-$index-${profile.id}'),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            builder: (context, child) {
              final mediaQuery = MediaQuery.of(context);
              final viewInsets = mediaQuery.viewInsets;
              final effectivePadding = EdgeInsets.only(
                left: math.max(0.0, edgeInsets.left - viewInsets.left),
                top: math.max(0.0, edgeInsets.top - viewInsets.top),
                right: math.max(0.0, edgeInsets.right - viewInsets.right),
                bottom: math.max(0.0, edgeInsets.bottom - viewInsets.bottom),
              );
              return MediaQuery(
                data: mediaQuery.copyWith(
                  size: profile.logicalSize,
                  padding: effectivePadding,
                  viewPadding: edgeInsets,
                  textScaler: profile.textScaler,
                  disableAnimations: true,
                ),
                child: child!,
              );
            },
            home: Builder(builder: build),
          ),
        ),
      );

      expect(
        tester.takeException(),
        isNull,
        reason: '[$name / ${profile.id}] Unexpected exception on initial pump',
      );

      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason: '[$name / ${profile.id}] Unexpected exception on pumpAndSettle',
      );

      if (onProfilePumped != null) {
        await onProfilePumped(profile);
        expect(
          tester.takeException(),
          isNull,
          reason:
              '[$name / ${profile.id}] Unexpected exception in onProfilePumped',
        );
      }

      final String goldenPath = '$goldenDirectory/${name}_${profile.id}.png';
      await expectLater(
        find.byKey(boundaryKey),
        matchesGoldenFile(goldenPath),
      );
    }
  } finally {
    tester.view.reset();
  }
}
