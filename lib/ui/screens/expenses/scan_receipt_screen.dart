import 'dart:async';
import '../../widgets/ledger_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/ocr/receipt_intelligence_service.dart';
import '../../../services/ocr/receipt_ocr_engine.dart';
import '../../../services/ocr/thermal_receipt_image_preprocessor.dart';
import '../../../services/receipts/receipt_inbox_service.dart';
import '../../../services/scanner/document_scanner_service.dart';
import '../../../state/app_state.dart';
import 'expense_detail_screen.dart';
import 'receipt_camera_screen.dart';
import 'receipt_capture_coordinator.dart';
import 'receipt_inbox_screen.dart';
import 'widgets/receipt_processing_view.dart';

/// Screen 9: Add Expense (Scan Receipt)
/// Mission-critical hardware-accelerated document scanning interface with
/// 4-point perspective de-skewing, contrast enhancement, resilient fallbacks,
/// and high-volume batch scanning support.
class ScanReceiptScreen extends StatefulWidget {
  final AppState appState;
  final bool autoStartScanner;
  final bool stayOnCancel;
  final DocumentScannerService? documentScanner;
  final ReceiptOcrEngine? ocrEngine;
  final ReceiptIntelligenceService? intelligenceService;
  final ReceiptInboxService? receiptInboxService;
  final ThermalReceiptImagePreprocessor? preprocessor;

  const ScanReceiptScreen({
    super.key,
    required this.appState,
    this.autoStartScanner = false,
    this.stayOnCancel = false,
    this.documentScanner,
    this.ocrEngine,
    this.intelligenceService,
    this.receiptInboxService,
    this.preprocessor,
  });

  static Future<void> show(BuildContext context, AppState appState,
      {bool openCamera = true, bool stayOnCancel = false}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScanReceiptScreen(
            appState: appState,
            autoStartScanner: openCamera,
            stayOnCancel: stayOnCancel),
      ),
    );
  }

  @override
  State<ScanReceiptScreen> createState() => _ScanReceiptScreenState();
}

class _ScanReceiptScreenState extends State<ScanReceiptScreen> {
  bool _isProcessing = false;
  bool _isAcquiring = false;
  String? _processingImagePath;
  String? _acquisitionError;
  double? _lastOcrConfidence;
  bool _lastOcrIsLowConfidence = false;
  bool get _isBusy => _isProcessing || _isAcquiring;
  String _processingStatus = 'Reading receipt details…';
  late final DocumentScannerService _scanner;
  late final ReceiptIntelligenceService _intelligence;
  late final ThermalReceiptImagePreprocessor? _preprocessor;

  @override
  void initState() {
    super.initState();
    _scanner = widget.documentScanner ??
        DocumentScannerService(reportCaptureErrors: true);
    _intelligence =
        widget.intelligenceService ?? const ReceiptIntelligenceService();
    _preprocessor = widget.preprocessor ??
        (widget.ocrEngine == null
            ? const ThermalReceiptImagePreprocessor()
            : null);
    if (widget.autoStartScanner) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scanReceipt(autoLaunch: true);
      });
    }
  }

  Future<void> _processBatchImages(List<String> imagePaths) async {
    if (!mounted || _isProcessing) return;

    if (imagePaths.length == 1) {
      final imagePath = imagePaths.first;
      final asyncOcr = _runSingleShotOcr(imagePath);
      await _openReview(ExpenseDetailScreen(
        appState: widget.appState,
        merchant: '',
        amount: 0.0,
        categoryName: 'Materials',
        receiptDate: DateTime.now(),
        receiptImagePath: imagePath,
        purchaseDateUnknown: true,
        asyncOcrFuture: asyncOcr,
      ));
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingStatus = 'Opening your receipt inbox…';
    });

    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReceiptInboxScreen(
        appState: widget.appState,
        imagePaths: imagePaths,
        inbox: widget.receiptInboxService,
        engine: widget.ocrEngine,
      ),
    ));
    if (mounted) setState(() => _isProcessing = false);
  }

  Future<ReceiptOcrResult?> _runSingleShotOcr(String imagePath) =>
      ReceiptCaptureCoordinator.runSingleShotOcr(
        context: context,
        appState: widget.appState,
        imagePath: imagePath,
        ocrEngine: widget.ocrEngine,
        intelligence: _intelligence,
        preprocessor: _preprocessor,
      );

  Future<void> _openReview(ExpenseDetailScreen screen) async {
    final route = MaterialPageRoute<void>(builder: (_) => screen);
    if (widget.autoStartScanner) {
      await Navigator.of(context).pushReplacement(route);
    } else {
      await Navigator.of(context).push(route);
    }
  }

  /// Production opens the in-app receipt camera (flash, batch tray). Tests
  /// and callers that inject a [DocumentScannerService] keep the scanner path.
  /// The camera can hand off to the native auto-crop scanner on request.
  Future<List<String>> _acquireImages() async {
    Future<List<String>> nativeScan() =>
        _scanner.scanBatchDocuments(maxPages: 20, allowFallbackToCamera: true);

    if (widget.documentScanner != null) return nativeScan();

    final result = await ReceiptCameraScreen.show(context, scanner: _scanner);
    if (result == null) return const [];
    if (result.enterManual) {
      if (mounted) _navigateToManual();
      return const [];
    }
    if (result.useNativeScanner) return nativeScan();
    return result.paths;
  }

  Future<void> _scanReceipt({bool autoLaunch = false}) async {
    if (_isBusy) return;
    setState(() {
      _isAcquiring = true;
      _acquisitionError = null;
    });
    HapticFeedback.mediumImpact();
    try {
      final imagePaths = await _acquireImages();
      if (!mounted) return;
      if (imagePaths.isNotEmpty) {
        HapticFeedback.heavyImpact();
        await _processBatchImages(imagePaths);
      } else if (autoLaunch &&
          !widget.stayOnCancel &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e, stack) {
      debugPrint('[ScanReceiptScreen] Camera scan failed: $e\n$stack');
      if (mounted) {
        setState(() => _acquisitionError =
            'Couldn’t open the camera. Try again, choose a photo, or enter details manually.');
      }
    } finally {
      if (mounted) setState(() => _isAcquiring = false);
    }
  }

  Future<void> _pickFromGallery() async {
    if (_isBusy) return;
    setState(() {
      _isAcquiring = true;
      _acquisitionError = null;
    });
    HapticFeedback.selectionClick();
    try {
      final imagePaths = await _scanner.pickMultipleFromGallery();
      if (!mounted) return;
      if (imagePaths.isNotEmpty) {
        HapticFeedback.heavyImpact();
        await _processBatchImages(imagePaths);
      }
    } catch (e, stack) {
      debugPrint('[ScanReceiptScreen] Gallery selection failed: $e\n$stack');
      if (mounted) {
        setState(() => _acquisitionError =
            'Couldn’t open your photos. Try again or enter details manually.');
      }
    } finally {
      if (mounted) setState(() => _isAcquiring = false);
    }
  }

  void _navigateToManual() {
    if (_isBusy) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ExpenseDetailScreen(
          appState: widget.appState,
          merchant: '',
          amount: 0.0,
          categoryName: 'Materials',
          receiptDate: DateTime.now(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        title: const Text('Scan receipt'),
        backgroundColor: AppColor.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
      ),
      body: SafeArea(
        child: _isProcessing
            ? ReceiptProcessingView(
                imagePath: _processingImagePath,
                status: _processingStatus,
                confidence: _lastOcrConfidence,
                isLowConfidence: _lastOcrIsLowConfidence,
              )
            : SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_acquisitionError != null) ...[
                      Semantics(
                          liveRegion: true,
                          child: Text(_acquisitionError!,
                              style: AppType.body
                                  .copyWith(color: AppColor.attentionInk))),
                      const SizedBox(height: 16),
                    ],
                    if (_isAcquiring) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 12),
                      const Text('Opening receipt capture…',
                          style: AppType.secondary),
                    ],
                    const LedgerSummary(
                        icon: Icons.document_scanner_outlined,
                        title: 'Scan a receipt or invoice',
                        heading: Text(
                            'Take a photo or choose one from your library, then check the details.')),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _isBusy ? null : () => _scanReceipt(),
                      icon: const Icon(LucideIcons.camera, size: 20),
                      label: const Text('Take a photo'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColor.brand,
                        foregroundColor: AppColor.onNavy,
                        elevation: 0,
                        minimumSize: const Size(double.infinity, 54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _pickFromGallery,
                      icon: const Icon(LucideIcons.image, size: 20),
                      label: const Text('Choose a photo'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColor.ink,
                        side: const BorderSide(color: AppColor.line, width: 1),
                        minimumSize: const Size(double.infinity, 52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _isBusy ? null : _navigateToManual,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColor.inkMuted,
                        minimumSize: const Size(double.infinity, 48),
                        textStyle: AppType.bodyStrong,
                      ),
                      child: const Text('Enter expense'),
                    ),
                    const Divider(color: AppColor.hairline),
                    TextButton.icon(
                      onPressed:
                          _isBusy ? null : () => _processBatchImages(const []),
                      icon: const Icon(Icons.inbox_outlined),
                      label: const Text('Open receipt drafts'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
