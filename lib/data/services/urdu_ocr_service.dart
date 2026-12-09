import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

/// M3 Urdu OCR, on the device, with Tesseract and Google's `urd` model
/// (`assets/tessdata/urd.traineddata`, from tessdata_fast, Apache-2.0).
///
/// ML Kit has no Urdu (Arabic-script) recognizer, so Urdu sign text is
/// read here. Tesseract is slower than ML Kit, so callers use it on sign
/// crops and on a slower whole-frame cadence. One call at a time: the
/// caller holds the shared OCR lock.
class UrduOcrService {
  UrduOcrService();

  /// Tesseract runs on Android in this app.
  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Tesseract page-segmentation mode 11 ("sparse text"): finds scattered
  /// lines of text in any order, which suits signboards better than the
  /// default full-page layout analysis.
  static const _sparseText = '11';

  /// Tesseract reads best when letters are at least about 30 px tall;
  /// small crops are scaled up to this short side first.
  static const _minShortSide = 240;

  var _fileSeq = 0;
  bool _failedOnce = false;

  /// Reads Urdu text in [image]. Never throws; returns null if Tesseract is
  /// unavailable or fails, and an empty string if no text was found.
  Future<String?> readUrdu(img.Image image) async {
    if (!isSupported) return null;
    final watch = Stopwatch()..start();
    File? file;
    try {
      final jpg = await Isolate.run(() => _encode(image));
      file = File(
        '${Directory.systemTemp.path}/raasta_urdu_${_fileSeq++ % 4}.jpg',
      );
      await file.writeAsBytes(jpg, flush: true);
      final text = await TesseractOcr.extractText(
        file.path,
        config: OCRConfig(
          language: 'urd',
          engine: OCREngine.tesseract,
          options: {'tessedit_pageseg_mode': _sparseText},
        ),
      );
      debugPrint(
        'RAASTA OCR urdu: chars=${text.length} '
        'ms=${watch.elapsedMilliseconds}',
      );
      return text.trim();
    } catch (e) {
      // Log the first failure in full (a missing model shows up here).
      if (!_failedOnce) {
        _failedOnce = true;
        debugPrint('RAASTA OCR urdu failed: $e');
      }
      return null;
    } finally {
      if (file != null) {
        unawaited(file.delete().then((_) {}, onError: (_) {}));
      }
    }
  }

  static Uint8List _encode(img.Image image) {
    var out = image;
    final shortSide = image.width < image.height ? image.width : image.height;
    if (shortSide > 0 && shortSide < _minShortSide) {
      final scale = _minShortSide / shortSide;
      out = img.copyResize(
        image,
        width: (image.width * scale).round(),
        height: (image.height * scale).round(),
        interpolation: img.Interpolation.cubic,
      );
    }
    return img.encodeJpg(out, quality: 92);
  }
}
