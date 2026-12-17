import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/scanner/document_scanner_service.dart';
import 'package:kiloclaim/services/scanner/receipt_camera_warmup.dart';
import 'package:kiloclaim/ui/screens/expenses/receipt_camera_screen.dart';

class _FakeCameraController extends Fake implements CameraController {
  int initializeCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  bool _initialized = false;
  bool _disposed = false;
  final Duration disposeDelay;

  _FakeCameraController({this.disposeDelay = Duration.zero});

  @override
  CameraValue get value => CameraValue(
        isInitialized: _initialized,
        isRecordingVideo: false,
        isTakingPicture: false,
        isStreamingImages: false,
        isRecordingPaused: false,
        flashMode: FlashMode.off,
        exposureMode: ExposureMode.auto,
        focusMode: FocusMode.auto,
        exposurePointSupported: true,
        focusPointSupported: true,
        deviceOrientation: DeviceOrientation.portraitUp,
        description: const CameraDescription(
          name: 'back',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 90,
        ),
        previewSize: const Size(1920, 1080),
      );

  @override
  Future<void> initialize() async {
    initializeCalls++;
    _initialized = true;
  }

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  Widget buildPreview() {
    if (_disposed) {
      throw CameraException(
        'Disposed CameraController',
        'buildPreview() was called on a disposed CameraController.',
      );
    }
    return const SizedBox.expand(
      child: ColoredBox(color: Colors.black54),
    );
  }

  @override
  Future<void> pausePreview() async {
    pauseCalls++;
  }

  @override
  Future<void> resumePreview() async {
    resumeCalls++;
  }

  @override
  Future<void> dispose() async {
    if (disposeDelay > Duration.zero) {
      await Future<void>.delayed(disposeDelay);
    }
    _disposed = true;
  }
}

void main() {
  const backCam = CameraDescription(
    name: 'back',
    lensDirection: CameraLensDirection.back,
    sensorOrientation: 90,
  );
  const frontCam = CameraDescription(
    name: 'front',
    lensDirection: CameraLensDirection.front,
    sensorOrientation: 270,
  );

  tearDown(ReceiptCameraWarmup.resetForTesting);

  test('preDiscover caches back camera across repeated opens', () async {
    var discoverCalls = 0;
    final created = <_FakeCameraController>[];
    ReceiptCameraWarmup.configureForTesting(
      camerasProvider: () async {
        discoverCalls++;
        return const [frontCam, backCam];
      },
      controllerFactory: (desc, preset) {
        expect(desc.lensDirection, CameraLensDirection.back);
        expect(preset, ResolutionPreset.high);
        final c = _FakeCameraController();
        created.add(c);
        return c;
      },
    );

    final first = await ReceiptCameraWarmup.preDiscover();
    expect(first, backCam);
    expect(discoverCalls, 1);

    final c1 = await ReceiptCameraWarmup.createAndInitialize();
    final c2 = await ReceiptCameraWarmup.createAndInitialize();
    expect(c1, isNotNull);
    expect(c2, isNotNull);
    expect(discoverCalls, 1);
    expect(created.length, 2);
  });

  testWidgets(
    'ReceiptCameraScreen renders camera chrome on frame 1 while warming up',
    (tester) async {
      final completer = Completer<CameraController?>();
      await tester.pumpWidget(
        MaterialApp(
          home: ReceiptCameraScreen(
            scanner: DocumentScannerService(),
            prewarmedController: completer.future,
          ),
        ),
      );

      // Frame 1: camera hardware is still initializing, yet all controls are visible.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.bySemanticsLabel('Close camera'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Auto-crop document scanner'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Turn flash on'), findsOneWidget);
      expect(find.bySemanticsLabel('Choose from photos'), findsOneWidget);

      completer.complete(_FakeCameraController()..initialize());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'ReceiptCameraScreen does not reuse disposed prewarmedController on resume',
    (tester) async {
      final created = <_FakeCameraController>[];
      ReceiptCameraWarmup.configureForTesting(
        camerasProvider: () async => const [backCam],
        controllerFactory: (_, __) {
          final c = _FakeCameraController();
          created.add(c);
          return c;
        },
      );

      final prewarmed = ReceiptCameraWarmup.createAndInitialize();
      await tester.pumpWidget(
        MaterialApp(
          home: ReceiptCameraScreen(
            scanner: DocumentScannerService(),
            prewarmedController: prewarmed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(created.length, 1);
      final first = created.first;

      // Simulate transient Android overlay (e.g. photo picker): inactive -> resumed
      // must pause/resume preview without disposing or blacking out.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(first._disposed, isFalse);
      expect(first.pauseCalls, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(first.resumeCalls, 1);
      expect(created.length, 1);

      // Simulate full backgrounding: paused -> resumed must dispose old controller
      // cleanly and create a fresh one without reusing disposed prewarmedController.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(first._disposed, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(created.length, 2);
      expect(created.last._disposed, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  test('createAndInitialize waits for pending disposeController to finish', () async {
    final events = <String>[];
    final first = _FakeCameraController(
      disposeDelay: const Duration(milliseconds: 40),
    );
    ReceiptCameraWarmup.configureForTesting(
      camerasProvider: () async => const [backCam],
      controllerFactory: (_, __) {
        events.add('create_second');
        return _FakeCameraController();
      },
    );

    final disposeFuture = ReceiptCameraWarmup.disposeController(first).then((_) {
      events.add('dispose_first_done');
    });
    final second = await ReceiptCameraWarmup.createAndInitialize();
    await disposeFuture;

    expect(second, isNotNull);
    expect(events, ['dispose_first_done', 'create_second']);
  });
}
