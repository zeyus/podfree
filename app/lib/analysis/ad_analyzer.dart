import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show AssetBundle;

import '../domain/models.dart';
import '../src/rust/api/detector.dart' as native;

/// Progress of an analysis; the last update carries the segments.
class AnalyzerUpdate {
  const AnalyzerUpdate(
    this.progress, [
    this.segments,
    this.loudness,
    this.questions = const [],
  ]);

  /// `0..1`.
  final double progress;
  final List<SkipSegment>? segments;

  /// Stretches the model is unsure about ([SegmentSource.question]), with the
  /// segments.
  final List<SkipSegment> questions;

  /// Integrated loudness (LUFS), with the segments; null if unknown.
  final double? loudness;
}

/// Finds ad segments in an audio file.
abstract interface class AdAnalyzer {
  /// Identifies the model, so results of an older model can be redone.
  String get modelId;

  /// Progress updates, then one with the segments. Cancelling the subscription
  /// stops the analysis; the stream then ends without segments.
  Stream<AnalyzerUpdate> analyze(String path);
}

/// The on-device model, run by the Rust core.
class NativeAdAnalyzer implements AdAnalyzer {
  NativeAdAnalyzer._(this._detector, this.modelId);

  final native.AdDetector _detector;

  @override
  final String modelId;

  static const _dir = 'assets/models';

  /// Loads the model bundled with the app. Needs `RustLib.init()` first.
  static Future<NativeAdAnalyzer> load(AssetBundle bundle) async {
    final encoder = (await bundle.load('$_dir/encoder.onnx')).buffer
        .asUint8List();
    final sequence = (await bundle.load('$_dir/sequence.onnx')).buffer
        .asUint8List();
    final meta = await bundle.loadString('$_dir/model.json');
    // The thresholds in model.json change the results too.
    final id = sha1
        .convert([...encoder, ...sequence, ...utf8.encode(meta)])
        .toString()
        .substring(0, 12);
    final detector = await native.AdDetector.load(
      encoder: encoder,
      sequence: sequence,
      metaJson: meta,
    );
    return NativeAdAnalyzer._(detector, id);
  }

  @override
  Stream<AnalyzerUpdate> analyze(String path) {
    final cancel = native.CancelToken();
    late final StreamController<AnalyzerUpdate> out;
    StreamSubscription<native.AnalysisEvent>? sub;
    out = StreamController<AnalyzerUpdate>(
      onListen: () {
        sub = _detector
            .analyze(path: path, cancel: cancel)
            .listen(
              (e) => out.add(
                AnalyzerUpdate(
                  e.progress,
                  e.result == null
                      ? null
                      : _segments(e.result!.segments, SegmentSource.model),
                  e.result?.loudnessLufs,
                  e.result == null
                      ? const []
                      : _segments(e.result!.questions, SegmentSource.question),
                ),
              ),
              onError: out.addError,
              onDone: out.close,
            );
      },
      onCancel: () async {
        cancel.cancel();
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  static List<SkipSegment> _segments(
    List<native.DetectedSegment> segs,
    SegmentSource source,
  ) => [
    for (final s in segs)
      if (SegmentCategory.fromModel(s.category) case final category?)
        SkipSegment(
          start: Duration(milliseconds: (s.startSeconds * 1000).round()),
          end: Duration(milliseconds: (s.endSeconds * 1000).round()),
          category: category,
          source: source,
        ),
  ];
}
