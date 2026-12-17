import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:hgf_bench/hgf_bench.dart';
import 'package:hgf_deep/hgf_deep.dart';
import 'package:test/test.dart';

void main() {
  test('auc: perfect, reversed, ties', () {
    expect(auc([0.1, 0.2, 0.8, 0.9], [0, 0, 1, 1]), 1.0);
    expect(auc([0.9, 0.8, 0.2, 0.1], [0, 0, 1, 1]), 0.0);
    expect(auc([0.5, 0.5, 0.5, 0.5], [0, 1, 0, 1]), 0.5);
  });

  test('balancedOrder keeps every positive and the requested share', () {
    final y = Uint8List.fromList([
      for (var i = 0; i < 1000; i++) i % 10 == 0 ? 1 : 0,
    ]);
    final o = balancedOrder(y, 0.25, math.Random(1));
    final pos = o.where((i) => y[i] == 1).length;
    expect(pos, 100);
    expect(o.length, 400);
    expect(o.toSet().length, o.length);
  });

  test('float32 rows round-trip and gather', () {
    final dir = Directory.systemTemp.createTempSync('hgf_bench');
    addTearDown(() => dir.deleteSync(recursive: true));
    writeF32('${dir.path}/x.f32', [1, 2, 3, 4, 5, 6]);
    final x = F32Rows.read('${dir.path}/x.f32', 3);
    expect(x.rows, 2);
    expect(x.gather([1, 0]).data, [4, 5, 6, 1, 2, 3]);
  });

  test('a deep HGF head learns a separable problem', () {
    final rng = math.Random(3);
    const n = 2000, d = 8;
    final xs = Float32List(n * d);
    final y = Uint8List(n);
    for (var i = 0; i < n; i++) {
      var s = 0.0;
      for (var j = 0; j < d; j++) {
        final v = rng.nextDouble() * 2 - 1;
        xs[i * d + j] = v;
        s += j < 2 ? v : 0;
      }
      y[i] = s > 0.6 ? 1 : 0; // ~20% positives
    }
    final x = F32Rows(n, d, xs);
    final net = DeepNetwork()
      ..addLayer(1, kind: LayerKind.binary)
      ..addLayer(8, coupling: CouplingFn.tanh, volatilityParent: false)
      ..addLayer(d)
      ..weightInitialisation(const XavierInit(), seed: 1);
    final adam = Adam(5e-3);
    for (var e = 0; e < 3; e++) {
      final o = balancedOrder(y, 0.5, rng);
      net.fit(x.gather(o), labelColumn(y, o), optimiser: adam);
    }
    final p = net.predict(x.slice(0, n)).data.toList();
    expect(auc(p, [for (final v in y) v.toInt()]), greaterThan(0.95));
  });

  test('skipSpans: hysteresis, merging and the minimum length', () {
    final p = List<double>.filled(100, 0.0);
    for (var t = 10; t < 30; t++) {
      p[t] = 0.5; // above lo ...
    }
    p[20] = 0.9; // ... with one step above hi
    for (var t = 33; t < 40; t++) {
      p[t] = 0.8; // 3 steps later: merged into the first
    }
    for (var t = 60; t < 70; t++) {
      p[t] = 0.95; // 10 steps: too short alone
    }
    for (var t = 80; t < 99; t++) {
      p[t] = 0.5; // never reaches hi
    }
    expect(skipSpans(p), [(10, 40)]);
  });

  test('correctionFeedback: skipped steps by truth, missed spans marked', () {
    final y = [
      for (var t = 0; t < 40; t++) (t >= 5 && t < 15) || t >= 30 ? 1 : 0,
    ];
    final fb = correctionFeedback(y, [(10, 20)], 1.0, math.Random(1));
    expect(
      [for (var t = 10; t < 20; t++) fb[t]],
      [1, 1, 1, 1, 1, 0, 0, 0, 0, 0],
    );
    expect(fb.containsKey(5), isFalse); // span 5-15 is half covered: not marked
    expect([for (var t = 30; t < 40; t++) fb[t]], everyElement(1)); // missed
    expect(fb.containsKey(25), isFalse);
  });
}
