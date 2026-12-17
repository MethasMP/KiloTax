import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/ocr/thermal_receipt_image_preprocessor.dart';
import 'package:kiloclaim/services/scanner/document_scanner_service.dart';
import 'package:kiloclaim/ui/screens/expenses/receipt_camera_screen.dart';

class _FakeScanner extends DocumentScannerService {
  int retainCalls = 0;
  int singleGalleryCalls = 0;
  int multiGalleryCalls = 0;

  @override
  Future<String?> retainCapturedFile(String sourcePath) async {
    retainCalls++;
    return sourcePath;
  }

  @override
  Future<String?> pickFromGallery() async {
    singleGalleryCalls++;
    return '/tmp/gallery_single.jpg';
  }

  @override
  Future<List<String>> pickMultipleFromGallery() async {
    multiGalleryCalls++;
    return const ['/tmp/gallery_1.jpg', '/tmp/gallery_2.jpg'];
  }
}

class _FakeCameraController extends Fake implements CameraController {
  bool shouldFailCapture = false;
  int shotCounter = 0;
  final List<FlashMode> flashModes = [];

  @override
  CameraValue get value => const CameraValue(
        isInitialized: true,
        isRecordingVideo: false,
        isTakingPicture: false,
        isStreamingImages: false,
        isRecordingPaused: false,
        flashMode: FlashMode.auto,
        exposureMode: ExposureMode.auto,
        focusMode: FocusMode.auto,
        exposurePointSupported: true,
        focusPointSupported: true,
        deviceOrientation: DeviceOrientation.portraitUp,
        description: CameraDescription(
          name: 'back',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 90,
        ),
        previewSize: Size(1920, 1080),
      );

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  Future<void> setFlashMode(FlashMode mode) async {
    flashModes.add(mode);
  }

  @override
  Future<void> setFocusPoint(Offset? point) async {}

  @override
  Future<void> setExposurePoint(Offset? point) async {}

  @override
  Widget buildPreview() => const SizedBox.expand(
        child: ColoredBox(color: Colors.black54),
      );

  @override
  Future<XFile> takePicture() async {
    if (shouldFailCapture) {
      throw CameraException('capture_failed', 'Simulated capture failure');
    }
    shotCounter++;
    return XFile('/tmp/receipt_shot_$shotCounter.jpg');
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  Future<ReceiptCameraResult?> openCamera(
    WidgetTester tester, {
    required _FakeScanner scanner,
    CameraController? controller,
  }) async {
    ReceiptCameraResult? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    controllerOverride: controller,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return result;
  }

  testWidgets('Single mode returns immediately after 1-tap capture',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();
    ReceiptCameraResult? result;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    controllerOverride: controller,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Line up your receipt'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Capture receipt'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.useNativeScanner, isFalse);
    expect(result!.paths, ['/tmp/receipt_shot_1.jpg']);
    expect(find.byType(ReceiptCameraScreen), findsNothing);
  });

  testWidgets(
      'Batch mode accumulates shots, supports preview/delete, and hides hint',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();
    ReceiptCameraResult? result;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    controllerOverride: controller,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final semantics = tester.ensureSemantics();
    try {
      // Hidden Review button is excluded from semantics when no shots exist.
      expect(find.bySemanticsLabel('Review (0)'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Multiple capture mode'));
      await tester.pump();
      expect(find.text('Snap each receipt, then tap Review'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Capture receipt'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.bySemanticsLabel('Capture receipt'));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('Review (2)'), findsOneWidget);
      expect(find.text('Snap each receipt, then tap Review'), findsNothing);
      expect(find.bySemanticsLabel('Remove photo'), findsNWidgets(2));

      // Remove newest shot via thumbnail x badge.
      await tester.tap(find.bySemanticsLabel('Remove photo').first);
      await tester.pump();
      expect(find.text('Review (1)'), findsOneWidget);

      // Tap remaining thumbnail to preview, then close preview.
      await tester.tap(find.bySemanticsLabel('Preview captured photo').first);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Delete photo'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Close preview'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Review (1)'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.paths, ['/tmp/receipt_shot_1.jpg']);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Flash button toggles directly between off and filled on',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();

    await openCamera(tester, scanner: scanner, controller: controller);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Turn flash on'), findsOneWidget);
    expect(find.bySemanticsLabel('Auto-crop document scanner'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Turn flash on'));
    await tester.pump();
    expect(find.bySemanticsLabel('Turn flash off'), findsOneWidget);
    expect(controller.flashModes, [FlashMode.torch]);

    await tester.tap(find.bySemanticsLabel('Turn flash off'));
    await tester.pump();
    expect(find.bySemanticsLabel('Turn flash on'), findsOneWidget);
    expect(controller.flashModes, [FlashMode.torch, FlashMode.off]);
  });

  testWidgets('Capture failure shows SnackBar feedback instead of silent drop',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController()..shouldFailCapture = true;

    await openCamera(tester, scanner: scanner, controller: controller);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Capture receipt'));
    await tester.pumpAndSettle();

    expect(
      find.text("Couldn't take photo. Try again."),
      findsOneWidget,
    );
  });

  testWidgets('Error fallback uses accessible white text on black background',
      (tester) async {
    final scanner = _FakeScanner();

    await tester.pumpWidget(MaterialApp(
      home: ReceiptCameraScreen(
        scanner: scanner,
        initialErrorOverride: 'Camera unavailable.',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text("Can't open camera"), findsOneWidget);

    final scanBtn = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Try document scan'),
    );
    final manualBtn = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Enter manually'),
    );
    final closeBtn = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Close'),
    );
    expect(
      scanBtn.style?.foregroundColor?.resolve({}),
      Colors.white,
    );
    expect(
      manualBtn.style?.foregroundColor?.resolve({}),
      Colors.white70,
    );
    expect(
      closeBtn.style?.foregroundColor?.resolve({}),
      Colors.white70,
    );
  });

  testWidgets('Auto-crop button hands off to native document scanner',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();
    ReceiptCameraResult? result;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    controllerOverride: controller,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Auto-crop document scanner'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.useNativeScanner, isTrue);
    expect(result!.paths, isEmpty);
  });

  testWidgets(
      'Single mode blurry shot pauses with Retake and Use anyway actions',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();
    ReceiptCameraResult? result;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    controllerOverride: controller,
                    clarityAssessorOverride: (_) async =>
                        const ReceiptClarityAssessment(
                      edgeVariance: 12.0,
                      status: ReceiptClarityStatus.blurry,
                      isBlurry: true,
                    ),
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Capture receipt'));
    await tester.pumpAndSettle();

    expect(find.byType(ReceiptCameraScreen), findsOneWidget);
    expect(
      find.text('Photo looks blurry — text may be hard to read'),
      findsOneWidget,
    );

    // Retake dismisses banner and stays on camera
    await tester.tap(find.text('Retake'));
    await tester.pump();
    expect(
      find.text('Photo looks blurry — text may be hard to read'),
      findsNothing,
    );
    expect(result, isNull);

    // Second blurry capture + Use anyway retains the file and returns it
    expect(scanner.retainCalls, 0);
    await tester.tap(find.bySemanticsLabel('Capture receipt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use anyway'));
    await tester.pumpAndSettle();

    expect(scanner.retainCalls, 1);
    expect(result, isNotNull);
    expect(result!.paths, ['/tmp/receipt_shot_2.jpg']);
  });

  testWidgets('Batch mode blurry shot shows banner and Retake removes shot',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();

    await tester.pumpWidget(MaterialApp(
      home: ReceiptCameraScreen(
        scanner: scanner,
        initialBatchMode: true,
        controllerOverride: controller,
        clarityAssessorOverride: (_) async => const ReceiptClarityAssessment(
          edgeVariance: 10.0,
          status: ReceiptClarityStatus.blurry,
          isBlurry: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Capture receipt'));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Review (1)'), findsOneWidget);
    expect(
      find.text('Last photo looks blurry — retake for cleaner OCR'),
      findsOneWidget,
    );

    await tester.tap(find.text('Retake'));
    await tester.pump();

    expect(
      find.text('Last photo looks blurry — retake for cleaner OCR'),
      findsNothing,
    );
    expect(find.bySemanticsLabel('Remove photo'), findsNothing);
  });

  testWidgets('Gallery picker respects 1 receipt vs Multiple mode',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();
    ReceiptCameraResult? singleResult;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              singleResult =
                  await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    initialBatchMode: false,
                    controllerOverride: controller,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Choose from photos'));
    await tester.pumpAndSettle();

    expect(scanner.singleGalleryCalls, 1);
    expect(scanner.multiGalleryCalls, 0);
    expect(singleResult?.paths, ['/tmp/gallery_single.jpg']);
  });

  testWidgets(
      'Switching from Multiple to 1 receipt clears batch tray and blurry banner',
      (tester) async {
    final scanner = _FakeScanner();
    final controller = _FakeCameraController();
    ReceiptCameraResult? result;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ReceiptCameraResult>(
                MaterialPageRoute(
                  builder: (_) => ReceiptCameraScreen(
                    scanner: scanner,
                    initialBatchMode: true,
                    controllerOverride: controller,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Add 2 photos from gallery in Multiple mode -> stays in tray.
    await tester.tap(find.bySemanticsLabel('Choose from photos'));
    await tester.pumpAndSettle();
    expect(scanner.multiGalleryCalls, 1);
    expect(find.text('Review (2)'), findsOneWidget);

    // Switch back to 1 receipt -> clears tray and next capture returns 1 shot.
    await tester.tap(find.bySemanticsLabel('1 receipt capture mode'));
    await tester.pumpAndSettle();
    expect(find.text('Review (2)'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Capture receipt'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.paths, ['/tmp/receipt_shot_1.jpg']);
  });
}
