import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'device_matrix_harness.dart';

void main() {
  testWidgets(
      'loadKiloClaimTestFonts is idempotent and measures real Inter glyph widths across weights',
      (tester) async {
    await Future.wait(<Future<void>>[
      loadKiloClaimTestFonts(),
      loadKiloClaimTestFonts(),
    ]);
    await loadKiloClaimTestFonts();

    double measureWidth(String text, FontWeight weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 20,
            fontWeight: weight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final narrowGlyphs = measureWidth('iiiiii', FontWeight.w400);
    final wideGlyphs = measureWidth('WWWWWW', FontWeight.w400);
    final regularBrand = measureWidth('KiloClaim', FontWeight.w400);
    final blackBrand = measureWidth('KiloClaim', FontWeight.w900);

    expect(
      wideGlyphs,
      greaterThan(narrowGlyphs * 2.5),
      reason: 'Real Inter glyphs have proportional widths unlike square Ahem',
    );
    expect(
      blackBrand,
      greaterThan(regularBrand),
      reason: 'Bundled Inter w900 (Black) advances wider than w400 (Regular)',
    );
  });

  testWidgets(
      'kStandardDeviceProfiles covers all 11 cases across the canonical device groups',
      (tester) async {
    expect(
      kStandardDeviceProfiles.map((p) => p.id).toList(),
      equals(<String>[
        'oppoColorOs3Button_100',
        'oppoColorOs3Button_115',
        'budgetAndroidCompact3Button_130',
        'androidAccessibility200',
        'iphoneSe3_100',
        'iphoneSe3_135',
        'redmiHyperOsGesture',
        'iphoneProMax',
        'landscapePhone',
        'foldableUnfolded',
        'tabletLandscape',
      ]),
    );
    expect(DeviceProfile.oppoColorOs3Button_115.isPortrait, isTrue);
    expect(DeviceProfile.oppoColorOs3Button_115.effectiveScale,
        closeTo(1.15, 1e-6));
    expect(DeviceProfile.landscapePhone.isPortrait, isFalse);
    expect(DeviceProfile.tabletLandscape.isPortrait, isFalse);
  });

  testWidgets(
      'pumpDeviceMatrix passes across all standard profiles for an adaptive sticky-CTA layout',
      (tester) async {
    final visited = <String>[];

    await pumpDeviceMatrix(
      tester,
      requireAboveFoldAtStandardScale: true,
      requireScrollAffordanceOnOverflow: true,
      primaryCtaFinder: find.byKey(const ValueKey<String>('test-primary-cta')),
      lastAboveFoldElementFinder:
          find.byKey(const ValueKey<String>('test-trust-strip')),
      onProfileVerified: (profile) async {
        visited.add(profile.id);
      },
      build: (context) => const _AdaptiveHarnessFixture(),
    );

    expect(visited.length, equals(kStandardDeviceProfiles.length));
  });

  testWidgets(
      'pumpDeviceMatrix fails with profile id when content overflows above the fold on OPPO 1.15x',
      (tester) async {
    TestFailure? caught;
    try {
      await pumpDeviceMatrix(
        tester,
        profiles: const <DeviceProfile>[DeviceProfile.oppoColorOs3Button_115],
        requireAboveFoldAtStandardScale: true,
        requireScrollAffordanceOnOverflow: false,
        primaryCtaFinder:
            find.byKey(const ValueKey<String>('test-primary-cta')),
        build: (context) => const _AdaptiveHarnessFixture(
          forcedContentHeight: 900,
          showOverflowAffordance: false,
        ),
      );
    } on TestFailure catch (error) {
      caught = error;
    }

    expect(caught, isNotNull);
    expect(caught!.message, contains('oppoColorOs3Button_115'));
    expect(caught.message, contains('maxScrollExtent'));
  });

  testWidgets(
      'pumpDeviceMatrix fails with profile id when vertical overflow omits bottom scroll affordance',
      (tester) async {
    TestFailure? caught;
    try {
      await pumpDeviceMatrix(
        tester,
        profiles: const <DeviceProfile>[DeviceProfile.androidAccessibility200],
        requireAboveFoldAtStandardScale: true,
        requireScrollAffordanceOnOverflow: true,
        primaryCtaFinder:
            find.byKey(const ValueKey<String>('test-primary-cta')),
        build: (context) => const _AdaptiveHarnessFixture(
          forcedContentHeight: 900,
          showOverflowAffordance: false,
        ),
      );
    } on TestFailure catch (error) {
      caught = error;
    }

    expect(caught, isNotNull);
    expect(caught!.message, contains('androidAccessibility200'));
    expect(caught.message, contains('adaptive-scroll-bottom-affordance'));
  });

  testWidgets(
      'pumpDeviceMatrix fails when primary CTA overlaps bottom 3-button navigation bar inset',
      (tester) async {
    TestFailure? caught;
    try {
      await pumpDeviceMatrix(
        tester,
        profiles: const <DeviceProfile>[DeviceProfile.oppoColorOs3Button_100],
        primaryCtaFinder:
            find.byKey(const ValueKey<String>('test-primary-cta')),
        build: (context) => const _AdaptiveHarnessFixture(
          respectBottomSafeArea: false,
        ),
      );
    } on TestFailure catch (error) {
      caught = error;
    }

    expect(caught, isNotNull);
    expect(caught!.message, contains('oppoColorOs3Button_100'));
    expect(caught.message, contains('safe bottom'));
  });
}

class _AdaptiveHarnessFixture extends StatefulWidget {
  const _AdaptiveHarnessFixture({
    this.forcedContentHeight,
    this.showOverflowAffordance = true,
    this.respectBottomSafeArea = true,
  });

  final double? forcedContentHeight;
  final bool showOverflowAffordance;
  final bool respectBottomSafeArea;

  @override
  State<_AdaptiveHarnessFixture> createState() =>
      _AdaptiveHarnessFixtureState();
}

class _AdaptiveHarnessFixtureState extends State<_AdaptiveHarnessFixture> {
  final ScrollController _controller = ScrollController();
  bool _hasOverflowBelow = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
  }

  @override
  void didUpdateWidget(covariant _AdaptiveHarnessFixture oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncMetrics([ScrollMetrics? metrics]) {
    if (!mounted) return;
    final resolved =
        metrics ?? (_controller.hasClients ? _controller.position : null);
    if (resolved == null || !resolved.hasContentDimensions) return;
    final nextOverflow = resolved.extentAfter > 1.0;
    if (nextOverflow != _hasOverflowBelow) {
      setState(() {
        _hasOverflowBelow = nextOverflow;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final scale = MediaQuery.textScalerOf(context).scale(14.0) / 14.0;

    return Scaffold(
      body: Column(
        children: <Widget>[
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final effectiveHeight =
                    constraints.maxHeight / scale.clamp(1.0, 2.0);
                final heroHeight = widget.forcedContentHeight ??
                    (effectiveHeight < 520
                        ? 80.0
                        : effectiveHeight < 650
                            ? 140.0
                            : 220.0);

                return Stack(
                  children: <Widget>[
                    NotificationListener<ScrollMetricsNotification>(
                      onNotification: (notification) {
                        _syncMetrics(notification.metrics);
                        return false;
                      },
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          _syncMetrics(notification.metrics);
                          return false;
                        },
                        child: SingleChildScrollView(
                          controller: _controller,
                          padding: EdgeInsets.fromLTRB(
                            20,
                            topInset + 12,
                            20,
                            12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Container(
                                height: heroHeight,
                                color: const Color(0xFF102136),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Every km and receipt. Ready for tax time.',
                              ),
                              const SizedBox(height: 8),
                              // Include a TextField so _findPrimaryVerticalScrollable
                              // proves it ignores internal EditableText scrollables.
                              const SizedBox(
                                height: 48,
                                child: TextField(
                                  decoration: InputDecoration(
                                    hintText: 'Optional note',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Container(
                                key: const ValueKey<String>('test-trust-strip'),
                                padding: const EdgeInsets.all(8),
                                child: const Text('ATO-compliant'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (widget.showOverflowAffordance && _hasOverflowBelow)
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 24,
                        child: IgnorePointer(
                          key: kAdaptiveScrollBottomAffordanceKey,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: Color(0xFFE2E8F0)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            bottom: widget.respectBottomSafeArea,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey<String>('test-primary-cta'),
                  onPressed: () {},
                  child: const Text('Get started'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
