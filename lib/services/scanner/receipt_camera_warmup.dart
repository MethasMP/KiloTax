import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

typedef AvailableCamerasProvider = Future<List<CameraDescription>> Function();
typedef CameraControllerFactory = CameraController Function(
  CameraDescription description,
  ResolutionPreset resolutionPreset,
);

/// Caches the back [CameraDescription] and serializes [CameraController]
/// disposal and initialization so hardware sessions never collide.
class ReceiptCameraWarmup {
  ReceiptCameraWarmup._();

  static AvailableCamerasProvider _camerasProvider = availableCameras;
  static CameraControllerFactory _controllerFactory = (description, preset) =>
      CameraController(
        description,
        preset,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

  static CameraDescription? _cachedBackCamera;
  static Future<CameraDescription?>? _discoverFuture;
  static Future<void> _pendingDispose = Future<void>.value();

  @visibleForTesting
  static void configureForTesting({
    AvailableCamerasProvider? camerasProvider,
    CameraControllerFactory? controllerFactory,
  }) {
    if (camerasProvider != null) _camerasProvider = camerasProvider;
    if (controllerFactory != null) _controllerFactory = controllerFactory;
  }

  @visibleForTesting
  static Future<void> resetForTesting() async {
    await _pendingDispose;
    _pendingDispose = Future<void>.value();
    _discoverFuture = null;
    _cachedBackCamera = null;
    _camerasProvider = availableCameras;
    _controllerFactory = (description, preset) => CameraController(
          description,
          preset,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.jpeg,
        );
  }

  /// Resolves and caches the back [CameraDescription] without starting the
  /// camera sensor or requesting camera permissions.
  static Future<CameraDescription?> preDiscover() {
    final cached = _cachedBackCamera;
    if (cached != null) return Future.value(cached);
    final existing = _discoverFuture;
    if (existing != null) return existing;

    final future = () async {
      try {
        final cameras = await _camerasProvider();
        for (final camera in cameras) {
          if (camera.lensDirection == CameraLensDirection.back) {
            _cachedBackCamera = camera;
            return camera;
          }
        }
        return null;
      } catch (e) {
        debugPrint('[ReceiptCameraWarmup] preDiscover failed: $e');
        return null;
      } finally {
        _discoverFuture = null;
      }
    }();
    _discoverFuture = future;
    return future;
  }

  /// Disposes [controller] and queues its completion so the next
  /// [createAndInitialize] waits for the hardware session to finish closing.
  static Future<void> disposeController(CameraController? controller) {
    if (controller == null) return _pendingDispose;
    final next = _pendingDispose.then((_) async {
      try {
        await controller.dispose();
      } catch (_) {}
    });
    _pendingDispose = next;
    return next;
  }

  /// Creates and initializes a back [CameraController] after any pending
  /// hardware disposal completes.
  static Future<CameraController?> createAndInitialize() async {
    CameraController? controller;
    try {
      await _pendingDispose;
      final back = await preDiscover();
      if (back == null) {
        throw CameraException('none', 'No back camera available.');
      }
      controller = _controllerFactory(back, ResolutionPreset.high);
      await controller.initialize();
      return controller;
    } catch (e) {
      debugPrint('[ReceiptCameraWarmup] init failed: $e');
      await disposeController(controller);
      return null;
    }
  }
}
