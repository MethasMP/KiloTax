import 'dart:io';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';

class ReceiptDocumentIntegrity {
  static Future<List<String>> inspect(List<String> paths,
      {List<String>? expectedHashes}) async {
    if (paths.isEmpty) {
      throw const FormatException(
          'Attach the receipt pages before confirming.');
    }
    final hashes = <String>[];
    for (var i = 0; i < paths.length; i++) {
      final bytes = await File(paths[i]).readAsBytes();
      final hash = sha256.convert(bytes).toString();
      if (expectedHashes != null &&
          i < expectedHashes.length &&
          expectedHashes[i] != hash) {
        throw const FormatException(
            'A receipt page changed after reading. Read and review it again.');
      }
      if (_looksLikePdf(paths[i], bytes)) {
        if (!_hasPdfHeader(bytes)) {
          throw const FormatException('A receipt PDF cannot be read.');
        }
      } else {
        final codec = await ui.instantiateImageCodec(bytes);
        try {
          final frame = await codec.getNextFrame();
          final valid = frame.image.width > 0 && frame.image.height > 0;
          frame.image.dispose();
          if (!valid) {
            throw const FormatException('A receipt page cannot be read.');
          }
        } finally {
          codec.dispose();
        }
      }
      hashes.add(hash);
    }
    return hashes;
  }

  static bool _looksLikePdf(String path, List<int> bytes) =>
      path.toLowerCase().endsWith('.pdf') || _hasPdfHeader(bytes);

  static bool _hasPdfHeader(List<int> bytes) =>
      bytes.length >= 10 &&
      bytes[0] == 0x25 && // %
      bytes[1] == 0x50 && // P
      bytes[2] == 0x44 && // D
      bytes[3] == 0x46 && // F
      bytes[4] == 0x2D; // -
}
