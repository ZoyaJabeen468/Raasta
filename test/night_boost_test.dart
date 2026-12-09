import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:raasta/data/services/yolo_frame_worker.dart';
import 'package:raasta/data/services/yolo_m2_interpreter.dart';

const _size = 64;

/// Grey YUV frame (no colour) with every pixel at brightness [luma].
YoloCameraFrame _flatFrame(int luma, {int sensorOrientation = 90}) {
  const w = 160, h = 120;
  final yPlane = Uint8List(w * h)..fillRange(0, w * h, luma);
  final uv = Uint8List((w ~/ 2) * (h ~/ 2))
    ..fillRange(0, (w ~/ 2) * (h ~/ 2), 128);
  return YoloCameraFrame(
    width: w,
    height: h,
    isBgra: false,
    plane0: yPlane,
    rowStride0: w,
    plane1: uv,
    plane2: Uint8List.fromList(uv),
    uvRowStride: w ~/ 2,
    uvPixelStride: 1,
    sensorOrientation: sensorOrientation,
  );
}

/// Red value (0-255) at the centre of an NCHW model input.
int _centreRed(Float32List t) =>
    (t[(_size ~/ 2) * _size + _size ~/ 2] * 255).round();

void main() {
  group('T5 night boost: the curve', () {
    test('bright frames are left unchanged', () {
      expect(NightBoost.gammaFor(90), 1.0);
      expect(NightBoost.gammaFor(160), 1.0);
      expect(NightBoost.tableFor(1.0), isNull);
    });

    test('dark frames are brightened toward the target', () {
      final g = NightBoost.gammaFor(40);
      expect(g, lessThan(1.0));
      final t = NightBoost.tableFor(g)!;
      // The frame's average moves up to the target brightness.
      expect(t[40], closeTo(NightBoost.targetLuma, 2));
    });

    test('the boost grows smoothly as the frame gets darker', () {
      var last = 1.0;
      for (var luma = 89; luma >= 10; luma -= 4) {
        final g = NightBoost.gammaFor(luma.toDouble());
        expect(g, lessThanOrEqualTo(last));
        expect(last - g, lessThan(0.12), reason: 'jump at luma $luma');
        last = g;
      }
    });

    test('a near-black frame gets at most the maximum boost', () {
      expect(NightBoost.gammaFor(0), NightBoost.minGamma);
      expect(NightBoost.gammaFor(5), NightBoost.minGamma);
    });

    test('black stays black, white stays white, order is kept', () {
      final t = NightBoost.tableFor(0.6)!;
      expect(t[0], 0);
      expect(t[255], 255);
      for (var i = 1; i < 256; i++) {
        expect(t[i], greaterThanOrEqualTo(t[i - 1]));
      }
    });
  });

  group('T5 night boost: Android camera path', () {
    test('a daytime frame reaches the model unchanged', () {
      final pre = debugYuvToTensor(_flatFrame(150), _size, true)!;
      expect(pre.meanLuma, closeTo(150, 0.5));
      expect(pre.gamma, 1.0);
      expect(_centreRed(pre.flatIn), 150);
    });

    test('a dark frame is measured and brightened', () {
      final pre = debugYuvToTensor(_flatFrame(30), _size, true)!;
      expect(pre.meanLuma, closeTo(30, 0.5));
      expect(pre.gamma, lessThan(1.0));
      expect(_centreRed(pre.flatIn), greaterThan(70));
    });

    test('the brightness is measured on the road area only', () {
      // Bright sky on top, dark road below (upright picture, no rotation).
      const w = 160, h = 120;
      final f = _flatFrame(30, sensorOrientation: 0);
      for (var y = 0; y < h * 0.35; y++) {
        f.plane0.fillRange(y * w, (y + 1) * w, 250);
      }
      final pre = debugYuvToTensor(f, _size, true, topCut: 0.4)!;
      expect(pre.meanLuma, closeTo(30, 0.5));
      expect(pre.gamma, lessThan(1.0));
    });
  });

  group('T5 night boost: image path', () {
    test('dark image is brightened, bright image is not', () {
      final dark = img.Image(width: 80, height: 60)
        ..clear(img.ColorRgb8(30, 30, 30));
      final bright = img.Image(width: 80, height: 60)
        ..clear(img.ColorRgb8(150, 150, 150));

      final d = YoloM2Interpreter.preprocessStatic(dark, _size, true);
      final b = YoloM2Interpreter.preprocessStatic(bright, _size, true);

      expect(d.gamma, lessThan(1.0));
      expect(_centreRed(d.flatIn), greaterThan(70));
      expect(b.gamma, 1.0);
      expect(_centreRed(b.flatIn), 150);
    });
  });
}
