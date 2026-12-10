import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';

const ValueKey<String> kAdaptiveScrollBottomAffordanceKey =
    ValueKey<String>('adaptive-scroll-bottom-affordance');

@immutable
class DeviceProfile {
  const DeviceProfile({
    required this.id,
    required this.logicalSize,
    this.viewPadding = FakeViewPadding.zero,
    this.textScaler = TextScaler.noScaling,
    bool? isPortrait,
  }) : _isPortraitOverride = isPortrait;

  final String id;
  final Size logicalSize;
  final FakeViewPadding viewPadding;
  final TextScaler textScaler;
  final bool? _isPortraitOverride;

  bool get isPortrait =>
      _isPortraitOverride ?? (logicalSize.height >= logicalSize.width);

  double get effectiveScale => textScaler.scale(14.0) / 14.0;

  EdgeInsets get viewPaddingInsets =>
      EdgeInsets.fromViewPadding(viewPadding, 1.0);

  @override
  String toString() =>
      '$id (${logicalSize.width.toInt()}x${logicalSize.height.toInt()}, '
      'scale: ${effectiveScale.toStringAsFixed(2)}x, '
      'insets: top=${viewPadding.top.toInt()}/bottom=${viewPadding.bottom.toInt()})';

  static const DeviceProfile oppoColorOs3Button_100 = DeviceProfile(
    id: 'oppoColorOs3Button_100',
    logicalSize: Size(360, 780),
    viewPadding: FakeViewPadding(top: 38, bottom: 48),
    textScaler: TextScaler.linear(1.0),
  );

  static const DeviceProfile oppoColorOs3Button_115 = DeviceProfile(
    id: 'oppoColorOs3Button_115',
    logicalSize: Size(360, 780),
    viewPadding: FakeViewPadding(top: 38, bottom: 48),
    textScaler: TextScaler.linear(1.15),
  );

  static const DeviceProfile budgetAndroidCompact3Button_130 = DeviceProfile(
    id: 'budgetAndroidCompact3Button_130',
    logicalSize: Size(360, 740),
    viewPadding: FakeViewPadding(top: 36, bottom: 48),
    textScaler: TextScaler.linear(1.30),
  );

  static const DeviceProfile androidAccessibility200 = DeviceProfile(
    id: 'androidAccessibility200',
    logicalSize: Size(360, 780),
    viewPadding: FakeViewPadding(top: 38, bottom: 48),
    textScaler: TextScaler.linear(2.0),
  );

  static const DeviceProfile iphoneSe3_100 = DeviceProfile(
    id: 'iphoneSe3_100',
    logicalSize: Size(375, 667),
    viewPadding: FakeViewPadding(top: 20, bottom: 0),
    textScaler: TextScaler.linear(1.0),
  );

  static const DeviceProfile iphoneSe3_135 = DeviceProfile(
    id: 'iphoneSe3_135',
    logicalSize: Size(375, 667),
    viewPadding: FakeViewPadding(top: 20, bottom: 0),
    textScaler: TextScaler.linear(1.35),
  );

  static const DeviceProfile redmiHyperOsGesture = DeviceProfile(
    id: 'redmiHyperOsGesture',
    logicalSize: Size(393, 873),
    viewPadding: FakeViewPadding(top: 34, bottom: 16),
    textScaler: TextScaler.linear(1.0),
  );

  static const DeviceProfile iphoneProMax = DeviceProfile(
    id: 'iphoneProMax',
    logicalSize: Size(430, 932),
    viewPadding: FakeViewPadding(top: 59, bottom: 34),
    textScaler: TextScaler.linear(1.0),
  );

  static const DeviceProfile landscapePhone = DeviceProfile(
    id: 'landscapePhone',
    logicalSize: Size(780, 360),
    viewPadding: FakeViewPadding(top: 24, bottom: 24),
    textScaler: TextScaler.linear(1.0),
  );

  static const DeviceProfile foldableUnfolded = DeviceProfile(
    id: 'foldableUnfolded',
    logicalSize: Size(673, 841),
    viewPadding: FakeViewPadding(top: 24, bottom: 24),
    textScaler: TextScaler.linear(1.0),
  );

  static const DeviceProfile tabletLandscape = DeviceProfile(
    id: 'tabletLandscape',
    logicalSize: Size(1024, 768),
    viewPadding: FakeViewPadding(top: 24, bottom: 20),
    textScaler: TextScaler.linear(1.0),
  );
}

const List<DeviceProfile> kStandardDeviceProfiles = <DeviceProfile>[
  DeviceProfile.oppoColorOs3Button_100,
  DeviceProfile.oppoColorOs3Button_115,
  DeviceProfile.budgetAndroidCompact3Button_130,
  DeviceProfile.androidAccessibility200,
  DeviceProfile.iphoneSe3_100,
  DeviceProfile.iphoneSe3_135,
  DeviceProfile.redmiHyperOsGesture,
  DeviceProfile.iphoneProMax,
  DeviceProfile.landscapePhone,
  DeviceProfile.foldableUnfolded,
  DeviceProfile.tabletLandscape,
];

const List<String> _kBundledInterAssetPaths = <String>[
  'assets/fonts/Inter-Regular.ttf',
  'assets/fonts/Inter-Medium.ttf',
  'assets/fonts/Inter-SemiBold.ttf',
  'assets/fonts/Inter-Bold.ttf',
  'assets/fonts/Inter-ExtraBold.ttf',
  'assets/fonts/Inter-Black.ttf',
];

bool _fontsLoaded = false;
Future<void>? _inFlightFontLoad;

/// Loads bundled Inter weights (400..900) and icon fonts so widget tests
/// measure real glyph advances and line heights instead of the Ahem test font.
Future<void> loadKiloClaimTestFonts() async {
  if (_fontsLoaded) {
    return;
  }
  final inFlight = _inFlightFontLoad;
  if (inFlight != null) {
    return inFlight;
  }
  final future = _doLoadKiloClaimTestFonts().then((_) {
    _fontsLoaded = true;
  }).whenComplete(() {
    _inFlightFontLoad = null;
  });
  _inFlightFontLoad = future;
  return future;
}

Future<void> _doLoadKiloClaimTestFonts() async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> loadAll() async {
    final interLoader = FontLoader('Inter');
    for (final assetPath in _kBundledInterAssetPaths) {
      interLoader.addFont(_readFontByteData(assetPath));
    }
    await interLoader.load();

    await _tryLoadBundleFont(
      family: 'MaterialIcons',
      assetPath: 'fonts/MaterialIcons-Regular.otf',
    );
    await _tryLoadBundleFont(
      family: 'packages/lucide_icons_flutter/Lucide',
      assetPath: 'packages/lucide_icons_flutter/assets/lucide.ttf',
    );
  }

  if (binding.inTest) {
    await binding.runAsync(loadAll);
  } else {
    await loadAll();
  }
}

Future<ByteData> _readFontByteData(String assetPath) {
  final diskFile = File(assetPath);
  if (diskFile.existsSync()) {
    final bytes = diskFile.readAsBytesSync();
    return Future<ByteData>.value(ByteData.sublistView(bytes));
  }
  return rootBundle.load(assetPath);
}

Future<void> _tryLoadBundleFont({
  required String family,
  required String assetPath,
}) async {
  try {
    final data = await rootBundle.load(assetPath);
    final loader = FontLoader(family)..addFont(Future<ByteData>.value(data));
    await loader.load();
  } on FlutterError {
    // Non-fatal if an isolated test environment omits SDK/package icon assets.
  }
}

/// Pumps [build] across [profiles] under real Inter font metrics and
/// [AppTheme.light], verifying zero exceptions, primary CTA reachability,
/// above-the-fold fit on standard portrait viewports, and visible scroll
/// affordances whenever vertical overflow exists.
Future<void> pumpDeviceMatrix(
  WidgetTester tester, {
  required WidgetBuilder build,
  Finder? primaryCtaFinder,
  Finder? lastAboveFoldElementFinder,
  bool requireAboveFoldAtStandardScale = false,
  bool requireScrollAffordanceOnOverflow = true,
  List<DeviceProfile> profiles = kStandardDeviceProfiles,
  Future<void> Function(DeviceProfile profile)? onProfileVerified,
}) async {
  await loadKiloClaimTestFonts();
  addTearDown(tester.view.reset);

  try {
    for (var index = 0; index < profiles.length; index++) {
      final profile = profiles[index];
      final edgeInsets = profile.viewPaddingInsets;

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = profile.logicalSize;
      tester.view.viewPadding = profile.viewPadding;
      tester.view.padding = profile.viewPadding;
      tester.view.viewInsets = FakeViewPadding.zero;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey<String>('device-matrix-$index-${profile.id}'),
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
      );

      expect(
        tester.takeException(),
        isNull,
        reason: '[${profile.id}] Unexpected exception on initial pump ($profile)',
      );

      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason: '[${profile.id}] Unexpected exception on pumpAndSettle ($profile)',
      );

      Rect? ctaRect;
      if (primaryCtaFinder != null) {
        expect(
          primaryCtaFinder,
          findsOneWidget,
          reason: '[${profile.id}] Primary CTA must exist ($profile)',
        );
        expect(
          primaryCtaFinder.hitTestable(),
          findsOneWidget,
          reason:
              '[${profile.id}] Primary CTA must be hit-testable ($profile)',
        );
        ctaRect = tester.getRect(primaryCtaFinder);
        expect(
          ctaRect.height,
          greaterThanOrEqualTo(48.0),
          reason:
              '[${profile.id}] Primary CTA height (${ctaRect.height}) must be >= 48.0dp ($profile)',
        );
        final safeBottom =
            profile.logicalSize.height - profile.viewPadding.bottom;
        expect(
          ctaRect.bottom,
          lessThanOrEqualTo(safeBottom + 0.5),
          reason:
              '[${profile.id}] Primary CTA bottom (${ctaRect.bottom}) exceeds safe bottom ($safeBottom) ($profile)',
        );
      }

      final shouldFitAboveFold = requireAboveFoldAtStandardScale &&
          profile.isPortrait &&
          profile.effectiveScale <= 1.15 + 1e-6 &&
          profile.logicalSize.height >= 667.0;

      final primaryScrollable = _findPrimaryVerticalScrollable(tester);
      if (primaryScrollable != null) {
        final maxScrollExtent = primaryScrollable.position.maxScrollExtent;
        if (shouldFitAboveFold) {
          expect(
            maxScrollExtent,
            lessThanOrEqualTo(1.0),
            reason:
                '[${profile.id}] Expected zero vertical scroll overflow above the fold at standard portrait scale, but maxScrollExtent was $maxScrollExtent ($profile)',
          );
        }
        if (requireScrollAffordanceOnOverflow && maxScrollExtent > 1.0) {
          final affordanceFinder =
              find.byKey(const ValueKey('adaptive-scroll-bottom-affordance'));
          expect(
            affordanceFinder,
            findsOneWidget,
            reason:
                '[${profile.id}] Scrollable content overflows vertically (maxScrollExtent=$maxScrollExtent) without rendering ValueKey(\'adaptive-scroll-bottom-affordance\') ($profile)',
          );
        }
      }

      if (shouldFitAboveFold &&
          lastAboveFoldElementFinder != null &&
          ctaRect != null) {
        expect(
          lastAboveFoldElementFinder,
          findsOneWidget,
          reason:
              '[${profile.id}] Last above-the-fold element must be present ($profile)',
        );
        final lastRect = tester.getRect(lastAboveFoldElementFinder);
        expect(
          lastRect.bottom,
          lessThanOrEqualTo(ctaRect.top + 0.5),
          reason:
              '[${profile.id}] Last above-the-fold element bottom (${lastRect.bottom}) clips behind primary CTA top (${ctaRect.top}) ($profile)',
        );
      }

      if (onProfileVerified != null) {
        await onProfileVerified(profile);
        expect(
          tester.takeException(),
          isNull,
          reason:
              '[${profile.id}] Unexpected exception inside onProfileVerified ($profile)',
        );
      }
    }
  } finally {
    tester.view.reset();
  }
}

/// Selects the outermost non-EditableText vertical [ScrollableState] so
/// internal [TextField] scrollables or horizontal carousels do not mask the
/// page scroll view.
ScrollableState? _findPrimaryVerticalScrollable(WidgetTester tester) {
  final allScrollables = find.byType(Scrollable);
  if (allScrollables.evaluate().isEmpty) {
    return null;
  }

  final editableScrollableElements = find
      .descendant(
        of: find.byType(EditableText),
        matching: find.byType(Scrollable),
      )
      .evaluate()
      .toSet();

  for (final element in allScrollables.evaluate()) {
    if (editableScrollableElements.contains(element)) {
      continue;
    }
    if (element is StatefulElement && element.state is ScrollableState) {
      final state = element.state as ScrollableState;
      if (state.position.axis == Axis.vertical) {
        return state;
      }
    }
  }
  return null;
}
