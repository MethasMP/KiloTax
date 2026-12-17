import 'dart:io';
import 'package:image/image.dart' as img;

enum ReceiptClarityStatus { sharp, acceptable, blurry }

class ReceiptClarityAssessment {
  final double edgeVariance;
  final ReceiptClarityStatus status;
  final bool isBlurry;

  const ReceiptClarityAssessment({
    required this.edgeVariance,
    required this.status,
    required this.isBlurry,
  });
}

class PreprocessedReceiptResult {
  final String enhancedPath;
  final ReceiptClarityAssessment clarity;

  const PreprocessedReceiptResult({
    required this.enhancedPath,
    required this.clarity,
  });
}

/// Pre-processing filter designed specifically for faded thermal receipt paper,
/// in-cab glare environments, and blur pre-assessment.
class ThermalReceiptImagePreprocessor {
  const ThermalReceiptImagePreprocessor();

  /// Assesses image sharpness using high-frequency edge variance (Laplacian gradient proxy).
  /// Fast computation (<20ms) using downsampled grayscale window.
  Future<ReceiptClarityAssessment> assessClarity(String inputPath) async {
    try {
      final inputFile = File(inputPath);
      if (!await inputFile.exists()) {
        return const ReceiptClarityAssessment(
          edgeVariance: 0.0,
          status: ReceiptClarityStatus.blurry,
          isBlurry: true,
        );
      }

      final bytes = await inputFile.readAsBytes();
      if (bytes.isEmpty) {
        return const ReceiptClarityAssessment(
          edgeVariance: 0.0,
          status: ReceiptClarityStatus.blurry,
          isBlurry: true,
        );
      }

      final original = img.decodeImage(bytes);
      if (original == null) {
        return const ReceiptClarityAssessment(
          edgeVariance: 0.0,
          status: ReceiptClarityStatus.blurry,
          isBlurry: true,
        );
      }

      // Focus on the central 65% where receipt text resides to avoid blank
      // margins/tables diluting edge variance, and preserve aspect ratio.
      final region = (original.width >= 200 && original.height >= 200)
          ? img.copyCrop(
              original,
              x: (original.width * 0.175).round(),
              y: (original.height * 0.175).round(),
              width: (original.width * 0.65).round(),
              height: (original.height * 0.65).round(),
            )
          : original;
      const maxCheckDim = 384;
      final small = (region.width > maxCheckDim || region.height > maxCheckDim)
          ? (region.width >= region.height
              ? img.copyResize(region, width: maxCheckDim)
              : img.copyResize(region, height: maxCheckDim))
          : region;
      final gray = img.grayscale(small);

      double sum = 0.0;
      double sumSq = 0.0;
      int count = 0;

      for (int y = 1; y < gray.height - 1; y++) {
        for (int x = 1; x < gray.width - 1; x++) {
          final center = gray.getPixel(x, y).r;
          final top = gray.getPixel(x, y - 1).r;
          final bottom = gray.getPixel(x, y + 1).r;
          final left = gray.getPixel(x - 1, y).r;
          final right = gray.getPixel(x + 1, y).r;

          final laplacian = (top + bottom + left + right - (4 * center)).toDouble();
          sum += laplacian;
          sumSq += laplacian * laplacian;
          count++;
        }
      }

      if (count == 0) {
        return const ReceiptClarityAssessment(
          edgeVariance: 0.0,
          status: ReceiptClarityStatus.blurry,
          isBlurry: true,
        );
      }

      final mean = sum / count;
      final variance = (sumSq / count) - (mean * mean);

      final isBlurry = variance < 100.0;
      final status = variance >= 180.0
          ? ReceiptClarityStatus.sharp
          : (variance >= 100.0
              ? ReceiptClarityStatus.acceptable
              : ReceiptClarityStatus.blurry);

      return ReceiptClarityAssessment(
        edgeVariance: variance,
        status: status,
        isBlurry: isBlurry,
      );
    } catch (_) {
      return const ReceiptClarityAssessment(
        edgeVariance: 0.0,
        status: ReceiptClarityStatus.blurry,
        isBlurry: true,
      );
    }
  }

  /// Full pre-processing pipeline: assesses clarity and enhances faded thermal contrast.
  Future<PreprocessedReceiptResult> preprocessReceipt({
    required String inputPath,
    required String outputPath,
  }) async {
    final clarity = await assessClarity(inputPath);
    final enhanced = await enhanceThermalReceipt(
      inputPath: inputPath,
      outputPath: outputPath,
    );

    return PreprocessedReceiptResult(
      enhancedPath: enhanced,
      clarity: clarity,
    );
  }

  /// Processes the image at [inputPath] to enhance faint thermal ink,
  /// normalize exposure, and write an optimized copy to [outputPath].
  ///
  /// If processing fails or input cannot be decoded, returns [inputPath] unchanged.
  Future<String> enhanceThermalReceipt({
    required String inputPath,
    required String outputPath,
  }) async {
    try {
      final inputFile = File(inputPath);
      if (!await inputFile.exists()) return inputPath;

      final bytes = await inputFile.readAsBytes();
      if (bytes.isEmpty) return inputPath;

      final original = img.decodeImage(bytes);
      if (original == null) return inputPath;

      var processed = original;
      const maxDim = 1800;
      if (processed.width > maxDim || processed.height > maxDim) {
        if (processed.width > processed.height) {
          processed = img.copyResize(processed, width: maxDim);
        } else {
          processed = img.copyResize(processed, height: maxDim);
        }
      }

      processed = img.grayscale(processed);

      processed = img.adjustColor(
        processed,
        contrast: 1.35,
        gamma: 0.85,
      );

      final outputBytes = img.encodeJpg(processed, quality: 88);
      final outputFile = File(outputPath);
      await outputFile.parent.create(recursive: true);
      await outputFile.writeAsBytes(outputBytes);

      return outputPath;
    } catch (_) {
      return inputPath;
    }
  }
}
