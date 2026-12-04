// Phone-only test bench for the rider rule (not part of the app).
//
// Runs the real YOLO model and post-processing on still frames pushed to
//   /sdcard/Android/data/com.raasta.raasta/files/bench/*.jpg
// and writes results.jsonl plus annotated *_out.jpg next to them:
//   red    = person the app keeps (would alert)
//   green  = person the app drops as a rider / on a vehicle
//   orange = two/three-wheeler box (score shown), from 0.10
//   blue   = rider box (Pass 8 models only), from riderThreshold
//
// Run: flutter run --profile -t tool/rider_bench.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:raasta/data/models/hazard_type.dart';
import 'package:raasta/data/services/yolo_m2_interpreter.dart';

const benchDir = '/sdcard/Android/data/com.raasta.raasta/files/bench';
const personClass = 3;
const openFirst = 11; // two_wheeler_front .. three_wheeler_rear = 11..14
const openLast = 14;

class _Box {
  _Box(this.x1, this.y1, this.x2, this.y2, this.score, this.cls);
  final double x1, y1, x2, y2, score;
  final int cls;
  double get area => math.max(0, x2 - x1) * math.max(0, y2 - y1);
}

double _iou(_Box a, _Box b) {
  final iw = math.min(a.x2, b.x2) - math.max(a.x1, b.x1);
  final ih = math.min(a.y2, b.y2) - math.max(a.y1, b.y1);
  if (iw <= 0 || ih <= 0) return 0;
  final i = iw * ih;
  return i / (a.area + b.area - i);
}

/// Share of [p] that lies inside [b].
double _share(_Box p, _Box b) {
  final iw = math.min(p.x2, b.x2) - math.max(p.x1, b.x1);
  final ih = math.min(p.y2, b.y2) - math.max(p.y1, b.y1);
  if (iw <= 0 || ih <= 0 || p.area <= 0) return 0;
  return iw * ih / p.area;
}

List<_Box> _nms(List<_Box> boxes) {
  boxes.sort((a, b) => b.score.compareTo(a.score));
  final kept = <_Box>[];
  for (final b in boxes) {
    if (kept.every((k) => _iou(k, b) < 0.5)) kept.add(b);
  }
  return kept;
}

String _r(double v) => v.toStringAsFixed(3);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final yolo = YoloM2Interpreter();
  if (!await yolo.load()) {
    debugPrint('BENCH model failed to load');
    return;
  }
  final dir = Directory(benchDir);
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.jpg') && !f.path.endsWith('_out.jpg'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  debugPrint('BENCH ${files.length} frames, out ${yolo.outShape}');
  final out = File('$benchDir/results.jsonl').openWrite();

  for (final f in files) {
    final rgb = img.decodeJpg(await f.readAsBytes());
    if (rgb == null) continue;
    final pre =
        YoloM2Interpreter.preprocessStatic(rgb, yolo.inputSize, yolo.isNchw);
    final raw = await yolo.runModelAsync(pre.flatIn);
    if (raw == null) continue;
    final shape = yolo.outShape;
    final res = YoloM2Interpreter.postprocessStatic(
      YoloPostProcessData(
        output: raw,
        outShape: List<int>.from(shape),
        frameW: pre.frameW,
        frameH: pre.frameH,
        roiOffsetY: pre.roiOffsetY,
        gain: pre.gain,
        padX: pre.padX,
        padY: pre.padY,
        inputSize: yolo.inputSize,
      ),
    );

    // Raw scan, channels-first [1, C, N].
    final channels = shape[1];
    final n = shape[2];
    final size = yolo.inputSize;
    double at(int c, int a) => raw[c * n + a];
    _Box toFrame(int a, double score, int cls) {
      var cx = at(0, a), cy = at(1, a), w = at(2, a), h = at(3, a);
      if (cx <= 1.5 && cy <= 1.5 && w <= 1.5 && h <= 1.5) {
        cx *= size;
        cy *= size;
        w *= size;
        h *= size;
      }
      double fx(double v) => ((v - pre.padX) / pre.gain);
      double fy(double v) => ((v - pre.padY) / pre.gain + pre.roiOffsetY);
      return _Box(fx(cx - w / 2), fy(cy - h / 2), fx(cx + w / 2),
          fy(cy + h / 2), score, cls);
    }

    final persons = <_Box>[];
    final bikes = <_Box>[];
    final riders = <_Box>[];
    final hasRider = channels - 4 > YoloM2Interpreter.riderClass;
    for (var a = 0; a < n; a++) {
      final ps = at(4 + personClass, a);
      if (ps >= 0.34) persons.add(toFrame(a, ps, personClass));
      if (hasRider) {
        final rs = at(4 + YoloM2Interpreter.riderClass, a);
        if (rs >= 0.10) {
          riders.add(toFrame(a, rs, YoloM2Interpreter.riderClass));
        }
      }
      if (channels - 4 > openLast) {
        var best = 0.0;
        var bc = -1;
        for (var c = openFirst; c <= openLast; c++) {
          final s = at(4 + c, a);
          if (s > best) {
            best = s;
            bc = c;
          }
        }
        if (best >= 0.10) bikes.add(toFrame(a, best, bc));
      }
    }
    final p = _nms(persons);
    final b = _nms(bikes);
    final riderAll = _nms(riders);
    final rd = riderAll
        .where((k) => k.score >= YoloM2Interpreter.riderThreshold)
        .toList();
    final keptPersons = res.hits
        .where((h) => h.type == HazardType.person && h.left != null)
        .toList();
    final fw = pre.frameW.toDouble();
    final fh = pre.frameH.toDouble();
    // Hits are 0-1 fractions of the frame.
    bool appKeeps(_Box q) => keptPersons.any((h) =>
        _iou(
          q,
          _Box(h.left! * fw, h.top! * fh, h.right! * fw, h.bottom! * fh, 0, 0),
        ) >
        0.5);

    final rows = <Map<String, Object>>[];
    for (final q in p) {
      _Box? bestBike;
      var bestShare = 0.0;
      for (final k in b) {
        final s = _share(q, k);
        if (s > bestShare) {
          bestShare = s;
          bestBike = k;
        }
      }
      rows.add({
        'score': _r(q.score),
        'box': [q.x1.round(), q.y1.round(), q.x2.round(), q.y2.round()],
        'kept': appKeeps(q),
        'bikeScore': bestBike == null ? 0 : _r(bestBike.score),
        'bikeCls': bestBike?.cls ?? -1,
        'share': _r(bestShare),
        // Rider check the other way: share of the bike inside the person.
        'bikeInPerson': bestBike == null ? 0 : _r(_share(bestBike, q)),
        // Best rider score (from 0.10) on a box overlapping this person.
        'riderNear': _r(riderAll
            .where((k) => _iou(k, q) > 0.3)
            .fold(0.0, (m, k) => math.max(m, k.score))),
      });
    }
    final name = f.uri.pathSegments.last;
    out.writeln(jsonEncode({
      'frame': name,
      'w': pre.frameW,
      'h': pre.frameH,
      'persons': rows,
      'bikes': [
        for (final k in b)
          {
            'score': _r(k.score),
            'cls': k.cls,
            'box': [k.x1.round(), k.y1.round(), k.x2.round(), k.y2.round()],
          },
      ],
      'riders': [
        for (final k in rd)
          {
            'score': _r(k.score),
            'box': [k.x1.round(), k.y1.round(), k.x2.round(), k.y2.round()],
          },
      ],
      'hits': [for (final h in res.hits) h.type.name],
      'vehicles': [
        for (final v in res.vehicles)
          {
            'facing': v.facing.name,
            'open': v.open,
            'conf': _r(v.confidence),
            'cx': _r(v.centerX),
            'area': _r(v.area),
          },
      ],
      'hitBoxes': [
        for (final h in res.hits)
          {
            'type': h.type.name,
            'conf': _r(h.confidence),
            'box': [
              for (final v in [h.left, h.top, h.right, h.bottom])
                v == null ? -1 : _r(v),
            ],
          },
      ],
      'classMax': [
        for (var c = 0; c < channels - 4; c++)
          _r(List.generate(n, (a) => at(4 + c, a)).reduce(math.max)),
      ],
    }));

    final canvas = rgb.clone();
    for (final k in b) {
      img.drawRect(canvas,
          x1: k.x1.round(),
          y1: k.y1.round(),
          x2: k.x2.round(),
          y2: k.y2.round(),
          color: img.ColorRgb8(255, 150, 0),
          thickness: 2);
      img.drawString(canvas, _r(k.score),
          font: img.arial14,
          x: k.x1.round(),
          y: math.max(0, k.y2.round() - 16),
          color: img.ColorRgb8(255, 150, 0));
    }
    for (final k in rd) {
      img.drawRect(canvas,
          x1: k.x1.round(),
          y1: k.y1.round(),
          x2: k.x2.round(),
          y2: k.y2.round(),
          color: img.ColorRgb8(60, 140, 255),
          thickness: 3);
      img.drawString(canvas, 'R ${_r(k.score)}',
          font: img.arial14,
          x: k.x1.round(),
          y: math.max(0, k.y2.round() - 16),
          color: img.ColorRgb8(60, 140, 255));
    }
    for (final q in p) {
      final kept = appKeeps(q);
      final c =
          kept ? img.ColorRgb8(255, 40, 40) : img.ColorRgb8(40, 220, 40);
      img.drawRect(canvas,
          x1: q.x1.round(),
          y1: q.y1.round(),
          x2: q.x2.round(),
          y2: q.y2.round(),
          color: c,
          thickness: 3);
      img.drawString(canvas, 'P ${_r(q.score)}',
          font: img.arial14, x: q.x1.round(), y: q.y1.round(), color: c);
    }
    await File('$benchDir/${name.replaceAll('.jpg', '_out.jpg')}')
        .writeAsBytes(img.encodeJpg(canvas, quality: 80));
    debugPrint('BENCH $name persons ${p.length} kept ${keptPersons.length} '
        'bikes ${b.length}');
  }
  await out.close();
  debugPrint('BENCH DONE');
}
