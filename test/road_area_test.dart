import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/services/yolo_frame_worker.dart';
import 'package:raasta/data/services/yolo_m2_interpreter.dart';
import 'package:raasta/presentation/screens/drive/widgets/drive_viewfinder.dart';

const _size = 64;

/// Black YUV frame (camera sensor layout) with one white square placed at
/// [x0, x1) x [y0, y1) of the UPRIGHT picture the driver sees.
YoloCameraFrame _frame({
  required int sensorOrientation,
  required int x0,
  required int x1,
  required int y0,
  required int y1,
}) {
  const w = 160, h = 120; // landscape sensor, like ResolutionPreset.medium
  final yPlane = Uint8List(w * h);
  for (var ry = y0; ry < y1; ry++) {
    for (var rx = x0; rx < x1; rx++) {
      // Inverse of the rotation in the worker's fast path.
      final (sx, sy) = sensorOrientation == 90 ? (ry, h - 1 - rx) : (rx, ry);
      yPlane[sy * w + sx] = 255;
    }
  }
  final uv = Uint8List((w ~/ 2) * (h ~/ 2))..fillRange(0, (w ~/ 2) * (h ~/ 2), 128);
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

/// Bounding box of the white pixels in the model input (red channel, NCHW).
({double x0, double y0, double x1, double y1}) _whiteBox(Float32List t) {
  var minX = _size, minY = _size, maxX = -1, maxY = -1;
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      if (t[y * _size + x] > 0.9) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  expect(maxX, greaterThanOrEqualTo(0), reason: 'square not in the model input');
  return (
    x0: minX.toDouble(),
    y0: minY.toDouble(),
    x1: maxX + 1.0,
    y1: maxY + 1.0,
  );
}

/// Pretends the model found a pothole exactly on the white square and
/// returns the box the app would draw (normalised to the full frame).
({double left, double top, double right, double bottom}) _appBox(
  YoloPreProcessResult pre,
) {
  final b = _whiteBox(pre.flatIn);
  const channels = 4 + YoloM2Interpreter.numClasses;
  final out = Float32List(channels);
  out[0] = (b.x0 + b.x1) / 2;
  out[1] = (b.y0 + b.y1) / 2;
  out[2] = b.x1 - b.x0;
  out[3] = b.y1 - b.y0;
  out[4] = 0.9; // class 0 = pothole
  final r = YoloM2Interpreter.postprocessStatic(
    YoloPostProcessData(
      output: out,
      outShape: const [1, channels, 1],
      frameW: pre.frameW,
      frameH: pre.frameH,
      roiOffsetY: pre.roiOffsetY,
      gain: pre.gain,
      padX: pre.padX,
      padY: pre.padY,
      inputSize: _size,
    ),
  );
  expect(r.hits, hasLength(1));
  final h = r.hits.single;
  expect(h.type, HazardType.pothole);
  return (left: h.left!, top: h.top!, right: h.right!, bottom: h.bottom!);
}

void main() {
  group('B5: road-area crop keeps boxes in the right place', () {
    for (final orientation in [90, 0]) {
      test('sensor $orientation degrees', () {
        // Upright frame is 120x160 for 90, 160x120 for 0.
        final upW = orientation == 90 ? 120 : 160;
        final upH = orientation == 90 ? 160 : 120;
        final y0 = (upH * 0.65).round(), y1 = y0 + 25;
        final frame = _frame(
          sensorOrientation: orientation,
          x0: 40,
          x1: 70,
          y0: y0,
          y1: y1,
        );
        final pre = debugYuvToTensor(
          frame,
          _size,
          true,
          topCut: YoloM2Interpreter.roadTopCut,
        )!;
        expect(pre.frameW, upW);
        expect(pre.frameH, upH, reason: 'boxes stay in full-frame terms');
        expect(pre.roiOffsetY, (upH * YoloM2Interpreter.roadTopCut).round());

        final box = _appBox(pre);
        const tol = 0.03;
        expect(box.left, closeTo(40 / upW, tol));
        expect(box.right, closeTo(70 / upW, tol));
        expect(box.top, closeTo(y0 / upH, tol));
        expect(box.bottom, closeTo(y1 / upH, tol));
      });
    }

    test('the crop makes hazards bigger in the model input', () {
      final frame = _frame(sensorOrientation: 90, x0: 40, x1: 70, y0: 110, y1: 135);
      final full = _whiteBox(debugYuvToTensor(frame, _size, true)!.flatIn);
      final cut = _whiteBox(
        debugYuvToTensor(frame, _size, true, topCut: YoloM2Interpreter.roadTopCut)!
            .flatIn,
      );
      expect(cut.x1 - cut.x0, greaterThan(full.x1 - full.x0));
    });

    test('no cut gives the old full-frame mapping', () {
      final frame = _frame(sensorOrientation: 90, x0: 20, x1: 50, y0: 20, y1: 50);
      final pre = debugYuvToTensor(frame, _size, true)!;
      expect(pre.roiOffsetY, 0);
      final box = _appBox(pre);
      expect(box.top, closeTo(20 / 160, 0.03));
    });
  });

  group('A4: camera lens', () {
    CameraDescription cam(String name, [CameraLensDirection d = CameraLensDirection.back]) =>
        CameraDescription(name: name, lensDirection: d, sensorOrientation: 90);

    test('main rear lens is chosen over ultra-wide', () {
      final picked = pickMainBackCamera([
        cam('uw'),
        cam('2'),
        cam('0'),
        cam('1', CameraLensDirection.front),
      ]);
      expect(picked.name, '0');
    });

    test('ultra-wide is used only if nothing else exists', () {
      expect(pickMainBackCamera([cam('uw'), cam('macro')]).name, 'uw');
    });
  });
}
