import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/ocr/receipt_document_classifier.dart';
import '../../../services/ocr/receipt_intelligence_service.dart';
import '../../../services/ocr/receipt_ocr_engine.dart';
import '../../../services/ocr/thermal_receipt_image_preprocessor.dart';
import '../../../services/receipts/receipt_workflow_policy.dart';
import '../../../services/scanner/document_scanner_service.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_toast.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'expense_detail_screen.dart';
import 'receipt_camera_screen.dart';
import 'receipt_inbox_screen.dart';

/// Launches [ReceiptCameraScreen] directly and routes captured receipt photos
/// through OCR and expense review without an intermediate landing screen.
class ReceiptCaptureCoordinator {
  ReceiptCaptureCoordinator._();

  static Future<void> openCamera(
    BuildContext context,
    AppState appState, {
    bool batchMode = false,
  }) async {
    if (appState.primaryVehicle == null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (ctx) => VehicleSetupFlow(
            allowDeferredTaxMethod: true,
            onVehicleCreated: (v) async {
              await appState.addVehicle(v);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            onCancel: () => Navigator.of(ctx).pop(),
          ),
        ),
      );
      if (!context.mounted || appState.primaryVehicle == null) return;
    }

    final scanner = DocumentScannerService(reportCaptureErrors: true);
    final result = await ReceiptCameraScreen.show(
      context,
      scanner: scanner,
      initialBatchMode: batchMode,
    );
    if (!context.mounted || result == null) return;

    if (result.enterManual) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ExpenseDetailScreen(
            appState: appState,
            merchant: '',
            amount: 0.0,
            categoryName: 'Materials',
            receiptDate: DateTime.now(),
          ),
        ),
      );
      return;
    }

    final List<String> imagePaths;
    if (result.useNativeScanner) {
      try {
        imagePaths = await scanner.scanBatchDocuments(
          maxPages: 20,
          allowFallbackToCamera: true,
        );
      } catch (e) {
        debugPrint('[ReceiptCaptureCoordinator] Native scan failed: $e');
        if (context.mounted) {
          AppToast.show(
            context,
            'Could not open scanner. Choose a photo or enter manually.',
            isError: true,
          );
        }
        return;
      }
    } else {
      imagePaths = result.paths;
    }
    if (!context.mounted || imagePaths.isEmpty) return;

    HapticFeedback.heavyImpact();
    if (imagePaths.length == 1) {
      final imagePath = imagePaths.first;
      var reviewOpen = true;
      final asyncOcr = runSingleShotOcr(
        context: context,
        appState: appState,
        imagePath: imagePath,
        canShowBanner: () => reviewOpen && context.mounted,
      );
      try {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ExpenseDetailScreen(
              appState: appState,
              merchant: '',
              amount: 0.0,
              categoryName: 'Materials',
              receiptDate: DateTime.now(),
              receiptImagePath: imagePath,
              purchaseDateUnknown: true,
              asyncOcrFuture: asyncOcr,
            ),
          ),
        );
      } finally {
        reviewOpen = false;
      }
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReceiptInboxScreen(
          appState: appState,
          imagePaths: imagePaths,
        ),
      ),
    );
  }

  /// Preprocesses a captured receipt image, runs OCR, and warns if the image
  /// does not look like a receipt.
  static Future<ReceiptOcrResult?> runSingleShotOcr({
    required BuildContext context,
    required AppState appState,
    required String imagePath,
    ReceiptOcrEngine? ocrEngine,
    ReceiptIntelligenceService intelligence =
        const ReceiptIntelligenceService(),
    ThermalReceiptImagePreprocessor? preprocessor =
        const ThermalReceiptImagePreprocessor(),
    bool Function()? canShowBanner,
  }) async {
    final enhancedPath = '${imagePath}_enhanced.jpg';
    String? enhancedTempPath;
    try {
      var targetPath = imagePath;
      if (preprocessor != null) {
        final preprocessed = await preprocessor.preprocessReceipt(
          inputPath: imagePath,
          outputPath: enhancedPath,
        );
        targetPath = preprocessed.enhancedPath;
        if (targetPath != imagePath) {
          enhancedTempPath = targetPath;
        }
      }

      final engine = ocrEngine ?? ReceiptOcrEngineFactory.create();
      final extraction = await engine.recognizeFile(targetPath);
      final ocr = const ReceiptWorkflowPolicy().analyseWithContext(
        extraction.text,
        blocks: extraction.blocks,
        trips: appState.trips,
        existingExpenses: appState.expenses,
        intelligence: intelligence,
      );

      final classification = const ReceiptDocumentClassifier().classify(
        rawText: extraction.text,
        parsedAmount: ocr.amount,
        parsedMerchant: ocr.merchant,
      );
      if (!classification.isReceipt) {
        debugPrint(
            '[ReceiptCaptureCoordinator] Non-receipt detected: ${classification.rejectionReason}');
        final showBanner = canShowBanner?.call() ?? context.mounted;
        if (showBanner) {
          HapticFeedback.lightImpact();
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(
              content: Text(
                  'This photo may not be a receipt. Check the details, or go back and retake it.'),
              duration: Duration(seconds: 6),
            ));
        }
      }
      return ocr;
    } catch (e, stack) {
      debugPrint(
          '[ReceiptCaptureCoordinator] Async single-shot OCR failed: $e\n$stack');
      return null;
    } finally {
      if (preprocessor != null) {
        for (final candidate in {enhancedPath, enhancedTempPath}) {
          if (candidate == null || candidate == imagePath) continue;
          try {
            final tempFile = File(candidate);
            if (await tempFile.exists()) {
              await tempFile.delete();
            }
          } catch (_) {}
        }
      }
    }
  }
}
