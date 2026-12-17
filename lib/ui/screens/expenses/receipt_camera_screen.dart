import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/ocr/thermal_receipt_image_preprocessor.dart';
import '../../../services/scanner/document_scanner_service.dart';
import '../../../services/scanner/receipt_camera_warmup.dart';

/// What the camera returned: captured photos, or a request to use the
/// native auto-crop document scanner instead.
class ReceiptCameraResult {
  final List<String> paths;
  final bool useNativeScanner;
  final bool enterManual;

  const ReceiptCameraResult.photos(this.paths)
      : useNativeScanner = false,
        enterManual = false;
  const ReceiptCameraResult.native()
      : paths = const [],
        useNativeScanner = true,
        enterManual = false;
  const ReceiptCameraResult.manual()
      : paths = const [],
        useNativeScanner = false,
        enterManual = true;
}

/// In-app receipt camera: tall receipt frame, three-state flash (auto, torch,
/// off), tap to focus, batch tray, and an opt-in switch to the native
/// auto-crop scanner. Captured photos go to the evidence vault immediately.
class ReceiptCameraScreen extends StatefulWidget {
  final DocumentScannerService scanner;
  final bool initialBatchMode;
  final Future<CameraController?>? prewarmedController;
  @visibleForTesting
  final CameraController? controllerOverride;
  @visibleForTesting
  final String? initialErrorOverride;
  @visibleForTesting
  final Future<ReceiptClarityAssessment?> Function(String path)?
      clarityAssessorOverride;

  const ReceiptCameraScreen({
    super.key,
    required this.scanner,
    this.initialBatchMode = false,
    this.prewarmedController,
    this.controllerOverride,
    this.initialErrorOverride,
    this.clarityAssessorOverride,
  });

  static Future<ReceiptCameraResult?> show(
    BuildContext context, {
    required DocumentScannerService scanner,
    bool initialBatchMode = false,
  }) {
    final warmup = ReceiptCameraWarmup.createAndInitialize();
    return Navigator.of(context).push<ReceiptCameraResult>(
      PageRouteBuilder<ReceiptCameraResult>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 120),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, __, ___) => ReceiptCameraScreen(
          scanner: scanner,
          initialBatchMode: initialBatchMode,
          prewarmedController: warmup,
        ),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  State<ReceiptCameraScreen> createState() => _ReceiptCameraScreenState();
}

class _ReceiptCameraScreenState extends State<ReceiptCameraScreen>
    with WidgetsBindingObserver {

  CameraController? _controller;
  String? _error;
  bool _flashOn = false;
  bool _capturing = false;
  bool _pickingGallery = false;
  bool _shutterFlash = false;
  bool _batchMode = false;
  bool _consumedPrewarmed = false;
  bool _isInitializing = false;
  int _initGeneration = 0;
  Offset? _focusPoint;
  final List<String> _shots = [];
  final Set<String> _blurryShots = {};
  final Set<String> _unretainedBatchShots = {};
  String? _pendingBlurrySinglePath;
  bool _showBatchBlurBanner = false;

  @override
  void initState() {
    super.initState();
    _batchMode = widget.initialBatchMode;
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _initGeneration++;
    if (widget.controllerOverride == null) {
      final controller = _controller;
      _controller = null;
      unawaited(ReceiptCameraWarmup.disposeController(controller));
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.controllerOverride != null) return;
    if (state == AppLifecycleState.inactive) {
      final controller = _controller;
      if (controller != null && controller.value.isInitialized) {
        unawaited(controller.pausePreview().catchError((_) {}));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _initGeneration++;
      _isInitializing = false;
      final controller = _controller;
      if (controller != null) {
        if (mounted) {
          setState(() => _controller = null);
        } else {
          _controller = null;
        }
        unawaited(ReceiptCameraWarmup.disposeController(controller));
      }
    } else if (state == AppLifecycleState.resumed) {
      final controller = _controller;
      if (controller != null && controller.value.isInitialized) {
        unawaited(controller.resumePreview().catchError((_) {}));
      } else if (controller == null && !_isInitializing) {
        _initCamera();
      }
    }
  }

  Future<void> _initCamera() async {
    final errorOverride = widget.initialErrorOverride;
    if (errorOverride != null) {
      if (mounted) {
        setState(() => _error = errorOverride);
      }
      return;
    }
    final override = widget.controllerOverride;
    if (override != null) {
      if (mounted) {
        setState(() {
          _controller = override;
          _error = null;
        });
      }
      return;
    }
    final gen = ++_initGeneration;
    _isInitializing = true;
    try {
      final Future<CameraController?> controllerFuture;
      if (!_consumedPrewarmed && widget.prewarmedController != null) {
        _consumedPrewarmed = true;
        controllerFuture = widget.prewarmedController!;
      } else {
        controllerFuture = ReceiptCameraWarmup.createAndInitialize();
      }
      final controller = await controllerFuture;
      if (controller == null) {
        throw CameraException('none', 'No back camera available.');
      }
      if (!mounted || gen != _initGeneration) {
        await ReceiptCameraWarmup.disposeController(controller);
        return;
      }
      if (_flashOn) {
        await controller.setFlashMode(FlashMode.torch);
      }
      if (!mounted || gen != _initGeneration) {
        await ReceiptCameraWarmup.disposeController(controller);
        return;
      }
      setState(() {
        _controller = controller;
        _error = null;
      });
    } catch (e) {
      debugPrint('[ReceiptCameraScreen] init failed: $e');
      if (mounted && gen == _initGeneration) {
        setState(() => _error = 'Camera unavailable.');
      }
    } finally {
      if (gen == _initGeneration) {
        _isInitializing = false;
      }
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null) return;
    final next = !_flashOn;
    HapticFeedback.selectionClick();
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (!mounted) return;
      setState(() => _flashOn = next);
    } catch (e) {
      debugPrint('[ReceiptCameraScreen] flash change failed: $e');
    }
  }

  Future<ReceiptClarityAssessment?> _assessClarity(String path) async {
    final override = widget.clarityAssessorOverride;
    if (override != null) {
      return override(path);
    }
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      return await const ThermalReceiptImagePreprocessor().assessClarity(path);
    } catch (e) {
      debugPrint('[ReceiptCameraScreen] clarity check skipped: $e');
      return null;
    }
  }

  void _openNativeScanner() {
    if (_capturing || _pickingGallery) return;
    HapticFeedback.selectionClick();
    _discardPendingBlurrySingle();
    Navigator.of(context).pop(const ReceiptCameraResult.native());
  }

  void _setBatchMode(bool batch) {
    if (_batchMode == batch) return;
    HapticFeedback.selectionClick();
    _discardPendingBlurrySingle();
    setState(() {
      _batchMode = batch;
      _pendingBlurrySinglePath = null;
      _showBatchBlurBanner = false;
      if (!batch) {
        // Switching back to 1-receipt mode must reset any accumulated batch tray
        // so the next capture/pick returns a single receipt cleanly.
        _shots.clear();
        _blurryShots.clear();
        _unretainedBatchShots.clear();
      }
    });
  }

  void _discardPendingBlurrySingle() {
    final pending = _pendingBlurrySinglePath;
    if (pending == null) return;
    try {
      final f = File(pending);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  void _retakePendingBlurrySingle() {
    HapticFeedback.selectionClick();
    _discardPendingBlurrySingle();
    setState(() => _pendingBlurrySinglePath = null);
  }

  Future<void> _usePendingBlurrySingle() async {
    final path = _pendingBlurrySinglePath;
    if (path == null) return;
    HapticFeedback.heavyImpact();
    setState(() => _pendingBlurrySinglePath = null);
    final retained = await widget.scanner.retainCapturedFile(path);
    final finalPath =
        (retained != null && retained.isNotEmpty) ? retained : path;
    if (!mounted) return;
    Navigator.of(context).pop(ReceiptCameraResult.photos([finalPath]));
  }

  void _retakeLastBlurryBatchShot() {
    if (_shots.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      final removed = _shots.removeLast();
      _blurryShots.remove(removed);
      if (_unretainedBatchShots.remove(removed)) {
        try {
          final f = File(removed);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
      _showBatchBlurBanner = false;
    });
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || _capturing) return;
    _discardPendingBlurrySingle();
    setState(() {
      _capturing = true;
      _pendingBlurrySinglePath = null;
      _showBatchBlurBanner = false;
    });
    HapticFeedback.mediumImpact();
    try {
      final photo = await controller.takePicture();
      final clarity = await _assessClarity(photo.path);
      final isBlurry = clarity?.isBlurry ?? false;
      if (!mounted) return;

      if (isBlurry) {
        if (!_batchMode && _shots.isEmpty) {
          HapticFeedback.lightImpact();
          setState(() => _pendingBlurrySinglePath = photo.path);
          return;
        }
        // Keep unretained temp path in batch tray until user confirms via Review,
        // avoiding orphaned blurry files in the Evidence Vault on Retake.
        setState(() {
          _shots.add(photo.path);
          _blurryShots.add(photo.path);
          _unretainedBatchShots.add(photo.path);
          _showBatchBlurBanner = true;
          _shutterFlash = true;
        });
        Future.delayed(const Duration(milliseconds: 90), () {
          if (mounted) setState(() => _shutterFlash = false);
        });
        return;
      }

      final retained = await widget.scanner.retainCapturedFile(photo.path);
      if (retained != null && retained.isNotEmpty) {
        if (!_batchMode && _shots.isEmpty) {
          HapticFeedback.heavyImpact();
          if (mounted) {
            Navigator.of(context)
                .pop(ReceiptCameraResult.photos([retained]));
          }
          return;
        }
        if (!mounted) return;
        setState(() {
          _shots.add(retained);
          _shutterFlash = true;
        });
        Future.delayed(const Duration(milliseconds: 90), () {
          if (mounted) setState(() => _shutterFlash = false);
        });
      } else if (mounted) {
        _showCaptureError();
      }
    } catch (e) {
      debugPrint('[ReceiptCameraScreen] capture failed: $e');
      if (mounted) _showCaptureError();
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  void _showCaptureError() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text("Couldn't take photo. Try again."),
        duration: Duration(seconds: 3),
      ));
  }

  void _removeShotAt(int index) {
    if (index < 0 || index >= _shots.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      final removed = _shots.removeAt(index);
      _blurryShots.remove(removed);
      if (_unretainedBatchShots.remove(removed)) {
        try {
          final f = File(removed);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
      if (_shots.isEmpty || !_blurryShots.contains(_shots.last)) {
        _showBatchBlurBanner = false;
      }
    });
  }

  Future<void> _previewShotAt(int index) async {
    if (index < 0 || index >= _shots.length) return;
    final path = _shots[index];
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _GlassButton(
                      icon: LucideIcons.x,
                      semanticLabel: 'Close preview',
                      onTap: () => Navigator.of(dialogContext).pop(),
                    ),
                    _GlassButton(
                      icon: LucideIcons.trash2,
                      label: 'Delete',
                      semanticLabel: 'Delete photo',
                      onTap: () {
                        Navigator.of(dialogContext).pop();
                        _removeShotAt(index);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: InteractiveViewer(
                    child: Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Center(
                        child: Icon(LucideIcons.imageOff,
                            color: Colors.white54, size: 48),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _focusAt(TapDownDetails details, Size size) async {
    final controller = _controller;
    if (controller == null) return;
    final p = details.localPosition;
    setState(() => _focusPoint = p);
    try {
      final point = Offset(p.dx / size.width, p.dy / size.height);
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
    } catch (_) {}
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });
  }

  Future<void> _pickFromGallery() async {
    if (_pickingGallery || _capturing) return;
    _discardPendingBlurrySingle();
    setState(() {
      _pickingGallery = true;
      _pendingBlurrySinglePath = null;
      _showBatchBlurBanner = false;
    });
    try {
      if (_batchMode) {
        final paths = await widget.scanner.pickMultipleFromGallery();
        if (!mounted || paths.isEmpty) return;
        var anyBlurry = false;
        for (final p in paths) {
          final clarity = await _assessClarity(p);
          if (clarity?.isBlurry ?? false) {
            _blurryShots.add(p);
            anyBlurry = true;
          }
        }
        if (!mounted) return;
        setState(() {
          _shots.addAll(paths);
          if (anyBlurry) _showBatchBlurBanner = true;
        });
        return;
      }

      final single = await widget.scanner.pickFromGallery();
      if (!mounted || single == null || single.isEmpty) return;
      final clarity = await _assessClarity(single);
      if (!mounted) return;
      if (clarity?.isBlurry ?? false) {
        HapticFeedback.lightImpact();
        setState(() => _pendingBlurrySinglePath = single);
        return;
      }
      Navigator.of(context).pop(ReceiptCameraResult.photos([single]));
    } catch (e) {
      debugPrint('[ReceiptCameraScreen] gallery pick failed: $e');
      if (mounted) _showCaptureError();
    } finally {
      _pickingGallery = false;
    }
  }

  Future<void> _done() async {
    if (_shots.isEmpty || _capturing) return;
    HapticFeedback.heavyImpact();
    final finalized = <String>[];
    for (final p in _shots) {
      if (_unretainedBatchShots.contains(p)) {
        final retained = await widget.scanner.retainCapturedFile(p);
        finalized.add(
            (retained != null && retained.isNotEmpty) ? retained : p);
      } else {
        finalized.add(p);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(ReceiptCameraResult.photos(finalized));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null ? _buildError() : _buildCamera(),
    );
  }

  Widget _buildError() {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.cameraOff, color: Colors.white70, size: 40),
              const SizedBox(height: 16),
              Text(
                "Can't open camera",
                style: AppType.titleSmall.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 8),
              Text(
                'Allow camera access in Settings, or add a receipt from your photos or by hand.',
                textAlign: TextAlign.center,
                style: AppType.body.copyWith(color: Colors.white70),
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColor.brandBright,
                  foregroundColor: Colors.white,
                ),
                onPressed: _pickFromGallery,
                child: Text(_batchMode ? 'Choose photos' : 'Choose photo'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => Navigator.of(context)
                    .pop(const ReceiptCameraResult.native()),
                child: const Text('Try document scan'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: () => Navigator.of(context)
                    .pop(const ReceiptCameraResult.manual()),
                child: const Text('Enter manually'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCamera() {
    final controller = _controller;
    final isReady = controller != null && controller.value.isInitialized;
    final previewSize =
        controller?.value.previewSize ?? const Size(1920, 1080);
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      final frame = _frameRect(size);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _focusAt(d, size),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedOpacity(
              opacity: isReady ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: isReady
                  ? ClipRect(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: previewSize.height,
                          height: previewSize.width,
                          child: CameraPreview(controller),
                        ),
                      ),
                    )
                  : const ColoredBox(color: Colors.black),
            ),
            IgnorePointer(
              child: CustomPaint(painter: _FramePainter(frame: frame)),
            ),
            if (_focusPoint != null)
              Positioned(
                left: _focusPoint!.dx - 32,
                top: _focusPoint!.dy - 32,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 1.4, end: 1),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColor.brandBright, width: 2),
                      ),
                    ),
                  ),
                ),
              ),
            if (_shots.isEmpty)
              Positioned(
                left: 0,
                right: 0,
                top: frame.top - 52,
                child: IgnorePointer(
                  child: _HintPill(batchMode: _batchMode),
                ),
              ),
            Align(
              alignment: Alignment.topCenter,
              child: SafeArea(child: _buildTopBar()),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(child: _buildBottomBar()),
            ),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _shutterFlash ? 0.55 : 0,
                duration: const Duration(milliseconds: 90),
                child: const ColoredBox(color: Colors.white),
              ),
            ),
          ],
        ),
      );
    });
  }

  Rect _frameRect(Size size) {
    final width = size.width * 0.82;
    final height = (size.height * 0.56).clamp(0.0, width * 1.7);
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.46),
      width: width,
      height: height,
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          _GlassButton(
            icon: LucideIcons.x,
            semanticLabel: 'Close camera',
            onTap: () => Navigator.of(context).pop(),
          ),
          const Spacer(),
          _GlassButton(
            icon: LucideIcons.scanLine,
            label: 'Auto-crop',
            semanticLabel: 'Auto-crop document scanner',
            onTap: _openNativeScanner,
          ),
          const Spacer(),
          _GlassButton(
            icon: LucideIcons.zap,
            semanticLabel: _flashOn ? 'Turn flash off' : 'Turn flash on',
            highlighted: _flashOn,
            onTap: _toggleFlash,
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_pendingBlurrySinglePath != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: _BlurWarningBanner(
              message: 'Photo looks blurry — text may be hard to read',
              primaryLabel: 'Retake',
              onPrimary: _retakePendingBlurrySingle,
              secondaryLabel: 'Use anyway',
              onSecondary: _usePendingBlurrySingle,
            ),
          )
        else if (_showBatchBlurBanner && _shots.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: _BlurWarningBanner(
              message: 'Last photo looks blurry — retake for cleaner OCR',
              primaryLabel: 'Retake',
              onPrimary: _retakeLastBlurryBatchShot,
              secondaryLabel: 'Keep',
              onSecondary: () => setState(() => _showBatchBlurBanner = false),
            ),
          ),
        if (_shots.isNotEmpty)
          SizedBox(
            height: 72,
            child: ListView.separated(
              key: ValueKey(_shots.length),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              itemCount: _shots.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final actualIndex = _shots.length - 1 - i;
                final shotPath = _shots[actualIndex];
                return _ShotThumbnail(
                  path: shotPath,
                  isBlurry: _blurryShots.contains(shotPath),
                  onTap: () => _previewShotAt(actualIndex),
                  onDelete: () => _removeShotAt(actualIndex),
                );
              },
            ),
          ),
        const SizedBox(height: 8),
        _CaptureModeToggle(
          batchMode: _batchMode,
          onChanged: _setBatchMode,
        ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _GlassButton(
                      icon: LucideIcons.image,
                      semanticLabel: 'Choose from photos',
                      onTap: _pickFromGallery,
                    ),
                  ),
                ),
                _ShutterButton(busy: _capturing, onTap: _capture),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ExcludeSemantics(
                      excluding: _shots.isEmpty,
                      child: AnimatedOpacity(
                        opacity: _shots.isEmpty ? 0 : 1,
                        duration: const Duration(milliseconds: 180),
                        child: IgnorePointer(
                          ignoring: _shots.isEmpty,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColor.brandBright,
                              foregroundColor: Colors.white,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                            ),
                            onPressed: _done,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Review (${_shots.length})'),
                                const SizedBox(width: 4),
                                const Icon(LucideIcons.arrowRight, size: 16),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BlurWarningBanner extends StatelessWidget {
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;

  const _BlurWarningBanner({
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColor.attentionStrong.withValues(alpha: 0.85),
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.triangleAlert,
                color: AppColor.attentionStrong,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: AppType.secondary.copyWith(color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onPressed: onSecondary,
                child: Text(secondaryLabel),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                onPressed: onPrimary,
                child: Text(primaryLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShotThumbnail extends StatelessWidget {
  final String path;
  final bool isBlurry;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ShotThumbnail({
    required this.path,
    this.isBlurry = false,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: Semantics(
              button: true,
              label: 'Preview captured photo',
              child: GestureDetector(
                onTap: onTap,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.file(
                    File(path),
                    width: 48,
                    height: 64,
                    fit: BoxFit.cover,
                    cacheWidth: 144,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      width: 48,
                      height: 64,
                      child: ColoredBox(color: Colors.white24),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (isBlurry)
            Positioned(
              left: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  color: AppColor.attentionStrong,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.triangleAlert,
                  color: Colors.black,
                  size: 10,
                ),
              ),
            ),
          Positioned(
            top: 0,
            right: 0,
            child: Semantics(
              button: true,
              label: 'Remove photo',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDelete,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: const Icon(LucideIcons.x, color: Colors.white, size: 12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CaptureModeToggle extends StatelessWidget {
  final bool batchMode;
  final ValueChanged<bool> onChanged;

  const _CaptureModeToggle({
    required this.batchMode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeOption(
            label: '1 receipt',
            selected: !batchMode,
            onTap: () => onChanged(false),
          ),
          _ModeOption(
            label: 'Multiple',
            selected: batchMode,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label capture mode',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: AppType.secondary.copyWith(
              color: selected ? Colors.black : Colors.white70,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _HintPill extends StatelessWidget {
  final bool batchMode;

  const _HintPill({required this.batchMode});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          batchMode
              ? 'Snap each receipt, then tap Review'
              : 'Line up your receipt',
          style: AppType.secondary.copyWith(color: Colors.white),
        ),
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String semanticLabel;
  final bool highlighted;
  final VoidCallback onTap;

  const _GlassButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.label,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 14),
          decoration: BoxDecoration(
            color: highlighted
                ? Colors.white
                : Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: highlighted ? Colors.black : Colors.white,
                size: 20,
              ),
              if (label != null) ...[
                const SizedBox(width: 6),
                Text(
                  label!,
                  style: AppType.secondary.copyWith(
                    color: highlighted ? Colors.black : Colors.white,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ShutterButton extends StatefulWidget {
  final bool busy;
  final VoidCallback onTap;

  const _ShutterButton({required this.busy, required this.onTap});

  @override
  State<_ShutterButton> createState() => _ShutterButtonState();
}

class _ShutterButtonState extends State<_ShutterButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Capture receipt',
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: Container(
          width: 80,
          height: 80,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: AnimatedScale(
            scale: _down ? 0.86 : 1,
            duration: const Duration(milliseconds: 90),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.busy ? Colors.white54 : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  final Rect frame;

  const _FramePainter({required this.frame});

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(frame, const Radius.circular(20));
    final scrim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rrect);
    canvas.drawPath(
        scrim, Paint()..color = Colors.black.withValues(alpha: 0.45));

    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const arm = 28.0;
    const r = 20.0;
    for (final corner in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      final (o, sx, sy) = corner;
      final path = Path()
        ..moveTo(o.dx + sx * arm, o.dy)
        ..lineTo(o.dx + sx * r, o.dy)
        ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + sy * r)
        ..lineTo(o.dx, o.dy + sy * arm);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.frame != frame;
}
