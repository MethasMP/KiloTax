import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class OdometerOcrResult {
  final double? readingKm;
  final double confidence;
  final String rawText;
  final List<double> candidates;

  const OdometerOcrResult({
    required this.readingKm,
    required this.confidence,
    required this.rawText,
    this.candidates = const [],
  });

  bool get hasReading => readingKm != null;
}

/// On-device dashboard odometer OCR extractor powered by Google ML Kit.
/// Filters out clocks, temperatures, trip meters (decimals), years, and RPMs,
/// then ranks plausible 4-7 digit odometer readings against [lastKnownOdometerKm].
class OdometerOcrService {
  static final RegExp _timePattern = RegExp(r'\b\d{1,2}:\d{2}\b');
  static final RegExp _tempPattern = RegExp(r'-?\d+\s*°?\s*[cCfF]\b');
  static final RegExp _decimalPattern = RegExp(r'\b\d+\.\d+\b');
  static final RegExp _odoTokenPattern = RegExp(r'(?<!\d)(\d{1,3}(?:[,\s]\d{3})+|\d{4,7})(?!\d)');

  /// Recognizes dashboard digits from an image file on device.
  static Future<OdometerOcrResult> extractFromImage(
    File imageFile, {
    double? lastKnownOdometerKm,
  }) async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) {
      return const OdometerOcrResult(
        readingKm: null,
        confidence: 0.0,
        rawText: '',
      );
    }

    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFile(imageFile);
      final recognized = await recognizer.processImage(inputImage);
      return extractFromText(
        recognized.text,
        lastKnownOdometerKm: lastKnownOdometerKm,
      );
    } catch (e) {
      debugPrint('[OdometerOcrService] On-device OCR skipped: $e');
      return const OdometerOcrResult(
        readingKm: null,
        confidence: 0.0,
        rawText: '',
      );
    } finally {
      await recognizer.close();
    }
  }

  /// Pure deterministic parser for dashboard OCR text (100% unit-testable).
  static OdometerOcrResult extractFromText(
    String rawText, {
    double? lastKnownOdometerKm,
  }) {
    if (rawText.trim().isEmpty) {
      return const OdometerOcrResult(
        readingKm: null,
        confidence: 0.0,
        rawText: '',
      );
    }

    final cleanedLines = rawText.split('\n').map((line) {
      var l = line
          .replaceAll(_timePattern, ' ')
          .replaceAll(_tempPattern, ' ')
          .replaceAll(_decimalPattern, ' ');
      return l;
    }).toList();

    final scored = <(double value, double score)>[];
    final seen = <double>{};

    for (final line in cleanedLines) {
      final lower = line.toLowerCase();
      final hasOdoCue = lower.contains('odo') || lower.contains('km');
      final hasNoiseCue = lower.contains('trip') ||
          lower.contains('range') ||
          lower.contains('rpm') ||
          lower.contains('avg');

      for (final match in _odoTokenPattern.allMatches(line)) {
        final digitsOnly = match.group(1)!.replaceAll(RegExp(r'[^0-9]'), '');
        if (digitsOnly.length < 4 || digitsOnly.length > 7) continue;

        final parsed = double.tryParse(digitsOnly);
        if (parsed == null || parsed < 1000 || parsed > 1500000) continue;

        if (!hasOdoCue && parsed >= 2000 && parsed <= 2035 && digitsOnly.length == 4) {
          continue;
        }

        if (!seen.add(parsed)) continue;

        double score = 0.50;
        if (hasOdoCue) score += 0.25;
        if (hasNoiseCue) score -= 0.25;
        if (digitsOnly.length >= 5 && digitsOnly.length <= 6) score += 0.15;

        if (lastKnownOdometerKm != null && lastKnownOdometerKm > 0) {
          final delta = parsed - lastKnownOdometerKm;
          if (delta >= 0 && delta <= 50000) {
            score += 0.30;
          } else if (delta >= -50 && delta < 0) {
            score += 0.10;
          } else if (delta < -500) {
            score -= 0.35;
          }
        }

        scored.add((parsed, score.clamp(0.0, 1.0)));
      }
    }

    if (scored.isEmpty) {
      return OdometerOcrResult(
        readingKm: null,
        confidence: 0.0,
        rawText: rawText,
      );
    }

    scored.sort((a, b) => b.$2.compareTo(a.$2));
    final best = scored.first;

    return OdometerOcrResult(
      readingKm: best.$1,
      confidence: best.$2,
      rawText: rawText,
      candidates: scored.map((e) => e.$1).toList(),
    );
  }
}
