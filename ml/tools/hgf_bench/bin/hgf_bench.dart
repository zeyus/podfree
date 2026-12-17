// Train a deep HGF head on exchange files written by
// `ml/scripts/hostread_bench.py hgf-export` and write its per-step p(ad):
//
//   dart run bin/hgf_bench.dart train --dir <exchange> --tag <name> [options]
//
//   dart run bin/hgf_bench.dart adapt --dir <exchange> --net <dir>/<run>.json
//       --tag <name> [options]
//
// train writes `<dir>/<tag>_e<k>.f32` (p(ad) for every `eval_x` row after epoch k,
// for each k in --save), `<dir>/<tag>.jsonl` (per-epoch log: time, monitor AUC
// and cross-entropy) and `<dir>/<tag>.json` (the network after the last epoch).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:args/args.dart';
import 'package:hgf_bench/hgf_bench.dart';
import 'package:hgf_deep/hgf_deep.dart';

const chunk = 20000;

void main(List<String> argv) => switch (argv.first) {
  'adapt' => adapt(argv.sublist(1)),
  _ => train(argv),
};

void train(List<String> argv) {
  final p = ArgParser()
    ..addOption('dir', mandatory: true)
    ..addOption('tag', mandatory: true)
    ..addOption('hidden', defaultsTo: '32', help: 'widths from the output up')
    ..addOption('epochs', defaultsTo: '10')
    ..addOption('save', defaultsTo: '1,2,3,5,10')
    ..addOption('lr', defaultsTo: '1e-3')
    ..addOption('mode', allowed: ['fit', 'batch'], defaultsTo: 'fit')
    ..addOption('batch', defaultsTo: '256')
    ..addOption('pos-fraction', defaultsTo: '0.5')
    ..addOption('learning', allowed: ['pw', 'synaptic'], defaultsTo: 'pw')
    ..addOption('seed', defaultsTo: '1')
    ..addOption('window', defaultsTo: '2000', help: 'synaptic memory window')
    ..addFlag('hidden-volatility', defaultsTo: false);
  final a = p.parse(argv.first == 'train' ? argv.sublist(1) : argv);
  final dir = a['dir'] as String, tag = a['tag'] as String;
  final meta = readMeta(dir);
  final cols = meta['cols']! as int;
  final trainX = F32Rows.read('$dir/train_x.f32', cols);
  final trainY = readLabels('$dir/train_y.u8');
  final monX = F32Rows.read('$dir/mon_x.f32', cols);
  final monY = readLabels('$dir/mon_y.u8');
  final evalX = F32Rows.read('$dir/eval_x.f32', cols);
  final hidden = [
    for (final h in (a['hidden'] as String).split(','))
      if (h.isNotEmpty) int.parse(h),
  ];
  final seed = int.parse(a['seed'] as String);
  final net = DeepNetwork()..addLayer(1, kind: LayerKind.binary);
  for (final h in hidden) {
    net.addLayer(
      h,
      coupling: CouplingFn.tanh,
      volatilityParent: a['hidden-volatility'] as bool,
    );
  }
  net
    ..addLayer(cols)
    ..weightInitialisation(const XavierInit(), seed: seed);
  final synaptic = a['learning'] == 'synaptic';
  final adam = Adam(double.parse(a['lr'] as String));
  final kind = synaptic
      ? LearningKind.synapticUncertainty
      : LearningKind.precisionWeighted;
  final su = synaptic
      ? SynapticUncertainty(window: double.parse(a['window'] as String))
      : null;
  final saves = {
    for (final s in (a['save'] as String).split(',')) int.parse(s),
  };
  final epochs = int.parse(a['epochs'] as String);
  final rng = math.Random(seed);
  final batch = int.parse(a['batch'] as String);
  final posFraction = double.parse(a['pos-fraction'] as String);
  final log = File('$dir/$tag.jsonl').openWrite();
  stdout.writeln(
    '$tag: ${trainX.rows} train rows x $cols, net 1 <- $hidden <- $cols, '
    '${a['mode']} ${a['learning']}',
  );
  for (var e = 1; e <= epochs; e++) {
    final sw = Stopwatch()..start();
    var seen = 0;
    if (a['mode'] == 'fit') {
      final order = balancedOrder(trainY, posFraction, rng);
      for (var s = 0; s < order.length; s += chunk) {
        final idx = order.sublist(s, math.min(s + chunk, order.length));
        net.fit(
          trainX.gather(idx),
          labelColumn(trainY, idx),
          optimiser: synaptic ? null : adam,
          learningKind: kind,
          synapticUncertainty: su,
        );
        seen += idx.length;
      }
    } else {
      // every row once, the classes weighted to [posFraction] : 1 - posFraction
      final order = List<int>.generate(trainY.length, (i) => i)..shuffle(rng);
      final nPos = trainY.where((v) => v == 1).length;
      final wPos = posFraction * trainY.length / nPos;
      final wNeg = (1 - posFraction) * trainY.length / (trainY.length - nPos);
      for (var s = 0; s < order.length; s += batch) {
        final idx = order.sublist(s, math.min(s + batch, order.length));
        net.batchUpdate(
          trainX.gather(idx),
          labelColumn(trainY, idx),
          optimiser: synaptic ? null : adam,
          learningKind: kind,
          synapticUncertainty: su,
          sampleWeight: [for (final i in idx) trainY[i] == 1 ? wPos : wNeg],
        );
        seen += idx.length;
      }
    }
    final ms = sw.elapsedMilliseconds;
    final pm = predictAll(net, monX);
    final my = [for (final v in monY) v.toInt()];
    final rec = {
      'epoch': e,
      'samples': seen,
      'ms': ms,
      'mon_auc': auc(pm, my),
      'mon_ce': binaryCrossEntropy(pm, my),
      'finite': pm.every((v) => v.isFinite),
    };
    log.writeln(jsonEncode(rec));
    stdout.writeln(rec);
    if (saves.contains(e) || e == epochs) {
      writeF32('$dir/${tag}_e$e.f32', predictAll(net, evalX));
    }
    if (rec['finite'] == false) break;
  }
  File('$dir/$tag.json').writeAsStringSync(jsonEncode(net.toJson()));
  log.close();
}

List<double> predictAll(DeepNetwork net, F32Rows x) {
  final out = <double>[];
  for (var s = 0; s < x.rows; s += chunk) {
    final m = net.predict(x.slice(s, math.min(s + chunk, x.rows)));
    out.addAll(m.data);
  }
  return out;
}

/// Per-show online adaptation, as a device would do it: for each show in
/// `shows.json` (episodes in publication order), a copy of the global network
/// predicts the next episode and then learns from the listener's feedback on
/// it. Writes `<dir>/<tag>_e0.f32`: p(ad) for every eval row (each show
/// episode predicted before learning from it; other rows by the global net).
void adapt(List<String> argv) {
  final p = ArgParser()
    ..addOption('dir', mandatory: true)
    ..addOption('net', mandatory: true)
    ..addOption('tag', mandatory: true)
    ..addOption(
      'feedback',
      allowed: ['full', 'corrections'],
      defaultsTo: 'corrections',
    )
    ..addOption('hi', defaultsTo: '0.7')
    ..addOption('mark-missed', defaultsTo: '0.5')
    ..addOption('lr', defaultsTo: '1e-3')
    ..addOption('passes', defaultsTo: '2')
    ..addOption('stride', defaultsTo: '2')
    ..addOption('pos-fraction', defaultsTo: '0.5', help: 'for full feedback')
    ..addOption('learning', allowed: ['pw', 'synaptic'], defaultsTo: 'pw')
    ..addOption('window', defaultsTo: '2000')
    ..addOption(
      'labels',
      defaultsTo: 'eval_y.u8',
      help:
          "the listener's truth, in <dir> (eval_y_clean.u8: text-found ads marked)",
    )
    ..addOption('seed', defaultsTo: '1');
  final a = p.parse(argv);
  final dir = a['dir'] as String, tag = a['tag'] as String;
  final cols = readMeta(dir)['cols']! as int;
  final evalX = F32Rows.read('$dir/eval_x.f32', cols);
  final evalY = readLabels('$dir/${a['labels']}');
  final rows = jsonDecode(File('$dir/eval.json').readAsStringSync()) as List;
  final offset = <String, (int, int)>{};
  var o = 0;
  for (final r in rows) {
    final n = (r as List)[2] as int;
    offset[r[1] as String] = (o, n);
    o += n;
  }
  final shows = [
    for (final s
        in jsonDecode(File('$dir/shows.json').readAsStringSync()) as List)
      [for (final e in s as List) e as String],
  ];
  final netJson =
      jsonDecode(File(a['net'] as String).readAsStringSync())
          as Map<String, Object?>;
  final global = DeepNetwork.fromJson(netJson);
  final preds = predictAll(global, evalX);
  final hi = double.parse(a['hi'] as String);
  final markMissed = double.parse(a['mark-missed'] as String);
  final lr = double.parse(a['lr'] as String);
  final passes = int.parse(a['passes'] as String);
  final stride = int.parse(a['stride'] as String);
  final posFraction = double.parse(a['pos-fraction'] as String);
  final synaptic = a['learning'] == 'synaptic';
  final rng = math.Random(int.parse(a['seed'] as String));
  final full = a['feedback'] == 'full';
  final log = File('$dir/${tag}_adapt.jsonl').openWrite();
  final sw = Stopwatch()..start();
  var fitSamples = 0;
  for (final show in shows) {
    final net = DeepNetwork.fromJson(netJson);
    final adam = Adam(lr);
    final su = synaptic
        ? SynapticUncertainty(window: double.parse(a['window'] as String))
        : null;
    for (final id in show) {
      final (start, n) = offset[id]!;
      final idx = [for (var t = start; t < start + n; t++) t];
      final pe = net.predict(evalX.gather(idx)).data;
      for (var t = 0; t < n; t++) {
        preds[start + t] = pe[t];
      }
      final y = [for (var t = 0; t < n; t++) evalY[start + t].toInt()];
      // the listener's feedback on this episode -> training rows
      List<int> fb;
      if (full) {
        final sub = Uint8List.fromList([
          for (var t = 0; t < n; t += stride) y[t],
        ]);
        final order = balancedOrder(sub, posFraction, rng);
        fb = [for (final k in order) start + k * stride];
      } else {
        final spans = skipSpans(pe.toList(), hi: hi);
        final labels = correctionFeedback(y, spans, markMissed, rng);
        fb = [
          for (final t in labels.keys)
            if (t % stride == 0) start + t,
        ];
      }
      var nPos = 0;
      for (final r in fb) {
        nPos += evalY[r];
      }
      log.writeln(
        jsonEncode({
          'episode': id,
          'feedback': fb.length,
          'feedback_ads': nPos,
        }),
      );
      if (fb.isEmpty) continue;
      for (var k = 0; k < passes; k++) {
        fb.shuffle(rng);
        net.fit(
          evalX.gather(fb),
          labelColumn(evalY, fb),
          optimiser: synaptic ? null : adam,
          learningKind: synaptic
              ? LearningKind.synapticUncertainty
              : LearningKind.precisionWeighted,
          synapticUncertainty: su,
        );
        fitSamples += fb.length;
      }
    }
  }
  log.close();
  writeF32('$dir/${tag}_e0.f32', preds);
  stdout.writeln(
    '$tag: ${shows.length} shows, $fitSamples samples fitted in '
    '${sw.elapsedMilliseconds} ms '
    '(${(sw.elapsedMicroseconds / math.max(fitSamples, 1)).toStringAsFixed(1)} µs/sample)',
  );
}
