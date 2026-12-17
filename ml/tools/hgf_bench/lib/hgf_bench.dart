/// Exchange files with `ml/scripts/hostread_bench.py` and the small helpers the
/// bench needs: row blocks of float32 features as hgf_deep `Matrix`es, and AUC.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:hgf_deep/hgf_deep.dart';

/// A row-major float32 matrix read from `<name>.f32` (shape in `meta.json`).
final class F32Rows {
  F32Rows(this.rows, this.cols, this.data)
    : assert(data.length == rows * cols, 'data does not match the shape');

  factory F32Rows.read(String path, int cols) {
    final bytes = File(path).readAsBytesSync();
    final data = bytes.buffer.asFloat32List(
      bytes.offsetInBytes,
      bytes.lengthInBytes ~/ 4,
    );
    return F32Rows(data.length ~/ cols, cols, data);
  }

  final int rows;
  final int cols;
  final Float32List data;

  /// The rows at [index] as a float64 `Matrix`.
  Matrix gather(List<int> index) {
    final m = Matrix(index.length, cols);
    for (var r = 0; r < index.length; r++) {
      final src = index[r] * cols;
      final dst = r * cols;
      for (var c = 0; c < cols; c++) {
        m.data[dst + c] = data[src + c];
      }
    }
    return m;
  }

  /// Rows `[start, end)` as a float64 `Matrix`.
  Matrix slice(int start, int end) =>
      gather([for (var r = start; r < end; r++) r]);
}

/// 0/1 labels from `<name>.u8`.
Uint8List readLabels(String path) => File(path).readAsBytesSync();

/// `meta.json` of an exchange directory.
Map<String, Object?> readMeta(String dir) =>
    jsonDecode(File('$dir/meta.json').readAsStringSync())
        as Map<String, Object?>;

/// Write [values] as float32 to [path].
void writeF32(String path, List<double> values) {
  File(
    path,
  ).writeAsBytesSync(Float32List.fromList(values).buffer.asUint8List());
}

/// The `y` matrix (one column) for labels at [index].
Matrix labelColumn(Uint8List y, List<int> index) => Matrix(
  index.length,
  1,
  Float64List.fromList([for (final i in index) y[i].toDouble()]),
);

/// Area under the ROC curve of [score] for [label] (ties count half).
double auc(List<double> score, List<int> label) {
  final order = List<int>.generate(score.length, (i) => i)
    ..sort((a, b) => score[a].compareTo(score[b]));
  final rank = Float64List(score.length);
  var i = 0;
  while (i < order.length) {
    var j = i;
    while (j + 1 < order.length && score[order[j + 1]] == score[order[i]]) {
      j++;
    }
    final r = (i + j) / 2 + 1;
    for (var k = i; k <= j; k++) {
      rank[order[k]] = r;
    }
    i = j + 1;
  }
  var nPos = 0;
  var sumPos = 0.0;
  for (var k = 0; k < label.length; k++) {
    if (label[k] == 1) {
      nPos++;
      sumPos += rank[k];
    }
  }
  final nNeg = label.length - nPos;
  if (nPos == 0 || nNeg == 0) return double.nan;
  return (sumPos - nPos * (nPos + 1) / 2) / (nPos * nNeg);
}

/// Mean binary cross-entropy of probabilities [p] for [label].
double binaryCrossEntropy(List<double> p, List<int> label) {
  var s = 0.0;
  for (var k = 0; k < p.length; k++) {
    final q = p[k].clamp(1e-7, 1 - 1e-7);
    s -= label[k] == 1 ? math.log(q) : math.log(1 - q);
  }
  return s / p.length;
}

/// One epoch's sample order for sequential fitting: every positive once and as
/// many negatives (drawn without replacement while they last) as make the
/// positives a [posFraction] share, shuffled.
List<int> balancedOrder(Uint8List y, double posFraction, math.Random rng) {
  final pos = <int>[], neg = <int>[];
  for (var i = 0; i < y.length; i++) {
    (y[i] == 1 ? pos : neg).add(i);
  }
  neg.shuffle(rng);
  final nNeg = math.min(
    neg.length,
    (pos.length * (1 - posFraction) / posFraction).round(),
  );
  return [...pos, ...neg.take(nNeg)]..shuffle(rng);
}

/// Skip spans `[start, end)` in steps from per-step p(ad), as
/// `podfree_ml.postprocess.segments` without boundary snapping: runs above
/// [lo] that reach [hi], merged across gaps under [mergeGap] steps, at least
/// [minLen] steps long.
List<(int, int)> skipSpans(
  List<double> p, {
  double hi = 0.7,
  double lo = 0.4,
  int mergeGap = 6,
  int minLen = 16,
}) {
  final runs = <(int, int)>[];
  var t = 0;
  while (t < p.length) {
    if (p[t] > lo) {
      final a = t;
      var peak = false;
      while (t < p.length && p[t] > lo) {
        if (p[t] > hi) peak = true;
        t++;
      }
      if (peak) runs.add((a, t));
    } else {
      t++;
    }
  }
  final merged = <List<int>>[];
  for (final (a, b) in runs) {
    if (merged.isNotEmpty && a - merged.last[1] < mergeGap) {
      merged.last[1] = b;
    } else {
      merged.add([a, b]);
    }
  }
  return [
    for (final m in merged)
      if (m[1] - m[0] >= minLen) (m[0], m[1]),
  ];
}

/// Runs of 1 in [y] as `[start, end)` spans.
List<(int, int)> labelSpans(List<int> y) {
  final out = <(int, int)>[];
  var t = 0;
  while (t < y.length) {
    if (y[t] == 1) {
      final a = t;
      while (t < y.length && y[t] == 1) {
        t++;
      }
      out.add((a, t));
    } else {
      t++;
    }
  }
  return out;
}

/// The steps a listener labels after hearing an episode with skips [spans]:
/// every skipped step, by its true label (going back over content marks it
/// "not an ad"; a skip left alone confirms the ad), plus each true ad span
/// that the skips cover less than half of, marked "ad" with probability
/// [markMissed]. Returns step → label.
Map<int, int> correctionFeedback(
  List<int> y,
  List<(int, int)> spans,
  double markMissed,
  math.Random rng,
) {
  final out = <int, int>{};
  final skipped = List<bool>.filled(y.length, false);
  for (final (a, b) in spans) {
    for (var t = a; t < b; t++) {
      skipped[t] = true;
      out[t] = y[t];
    }
  }
  for (final (a, b) in labelSpans(y)) {
    var covered = 0;
    for (var t = a; t < b; t++) {
      if (skipped[t]) covered++;
    }
    if (covered * 2 < b - a && rng.nextDouble() < markMissed) {
      for (var t = a; t < b; t++) {
        out[t] = 1;
      }
    }
  }
  return out;
}
