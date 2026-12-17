import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../domain/models.dart';
import '../platform/local_files_web.dart';
import 'ad_analyzer.dart';
import 'detector_download.dart';

({Future<AdAnalyzer?> analyzer, DetectorDownload? download}) loadDetector() {
  final d = WebDetector();
  return (analyzer: d.analyzer, download: d);
}

/// The detector in browser storage, run by `web/detector/worker.js`.
class WebDetector implements DetectorDownload {
  WebDetector() {
    unawaited(_check());
  }

  static const _prefix = 'podfree-detector-';

  final _changes = StreamController<DetectorStatus>.broadcast();
  final _analyzer = Completer<AdAnalyzer?>();

  /// Completes once the detector runs; null if this site doesn't have one.
  Future<AdAnalyzer?> get analyzer => _analyzer.future;

  @override
  DetectorStatus status = const DetectorStatus(DetectorPhase.checking);

  @override
  Stream<DetectorStatus> get changes => _changes.stream;

  _Manifest? _manifest;

  void _set(DetectorStatus s) {
    status = s;
    _changes.add(s);
  }

  Future<void> _check() async {
    try {
      final m = await _Manifest.fetch();
      if (m == null) {
        _analyzer.complete(null);
        _set(const DetectorStatus(DetectorPhase.absent));
        return;
      }
      _manifest = m;
      final stored = [
        for (final k in (await web.window.caches.keys().toDart).toDart)
          if (k.toDart.startsWith(_prefix)) k.toDart,
      ];
      if (stored.isEmpty) {
        _set(DetectorStatus(DetectorPhase.missing, total: m.total));
        return;
      }
      // Asked for before: start it, fetching a newer version if there is one.
      await fetch();
      if (status.phase != DetectorPhase.ready) return;
      for (final old in stored) {
        if (old != _prefix + m.id) {
          await web.window.caches.delete(old).toDart;
        }
      }
    } on Object catch (e) {
      _set(DetectorStatus(DetectorPhase.failed, error: '$e'));
    }
  }

  @override
  Future<void> fetch() async {
    if (status.phase
        case DetectorPhase.fetching ||
            DetectorPhase.starting ||
            DetectorPhase.ready) {
      return;
    }
    _set(const DetectorStatus(DetectorPhase.starting));
    try {
      final m = _manifest ??= await _Manifest.fetch();
      if (m == null) throw Exception('This site doesn\'t include ad detection');
      final a = WebAdAnalyzer._(m.model, _prefix + m.id, m.files);
      await a._start(
        onFetch: (done, total) => _set(
          done < total
              ? DetectorStatus(DetectorPhase.fetching, done: done, total: total)
              : const DetectorStatus(DetectorPhase.starting),
        ),
      );
      if (!_analyzer.isCompleted) _analyzer.complete(a);
      _set(const DetectorStatus(DetectorPhase.ready));
    } on Object catch (e) {
      _set(DetectorStatus(DetectorPhase.failed, error: '$e'));
    }
  }
}

/// What to fetch (`detector/manifest.json`, written by `tool/web_detector.py`).
class _Manifest {
  _Manifest(this.id, this.model, this.files, this.total);

  /// Changes whenever any file does.
  final String id;

  /// The model's id, as [NativeAdAnalyzer] computes it.
  final String model;
  final JSAny files;
  final int total;

  static Future<_Manifest?> fetch() async {
    final res = await web.window.fetch('detector/manifest.json'.toJS).toDart;
    if (res.status == 404) return null;
    if (!res.ok) throw Exception('HTTP ${res.status}');
    final Object? json;
    try {
      json = jsonDecode((await res.text().toDart).toDart);
    } on FormatException {
      return null; // a host that answers everything with the page itself
    }
    final map = json! as Map<String, dynamic>;
    final files = (map['files'] as List).cast<Map<String, dynamic>>();
    return _Manifest(
      map['id'] as String,
      map['model'] as String,
      [
        // Full addresses: the worker's own folder is another one.
        for (final f in files)
          {...f, 'url': '${Uri.base.resolve(f['url'] as String)}'},
      ].jsify()!,
      files.fold(0, (sum, f) => sum + (f['size'] as int)),
    );
  }
}

extension type _Message._(JSObject _) implements JSObject {
  external String get type;
  external int get done;
  external int get total;
  external double get value;
  external String get json;
  external String get message;
}

/// Runs the detector in a web worker, one episode at a time.
class WebAdAnalyzer implements AdAnalyzer {
  WebAdAnalyzer._(this.modelId, this._cache, this._files);

  @override
  final String modelId;
  final String _cache;
  final JSAny _files;

  /// The running worker, once its model has loaded.
  Future<web.Worker>? _worker;

  Future<web.Worker> _start({void Function(int, int)? onFetch}) {
    final w = web.Worker('detector/worker.js'.toJS);
    final ready = Completer<web.Worker>();
    _listen(
      w,
      (m) {
        switch (m.type) {
          case 'fetching':
            onFetch?.call(m.done, m.total);
          case 'ready':
            ready.complete(w);
          case 'error':
            w.terminate();
            _worker = null;
            ready.completeError(Exception(m.message));
        }
      },
      onCrash: (e) {
        _worker = null;
        if (!ready.isCompleted) ready.completeError(Exception(e));
      },
    );
    w.postMessage({'cmd': 'load', 'cache': _cache, 'files': _files}.jsify());
    return _worker = ready.future;
  }

  static void _listen(
    web.Worker w,
    void Function(_Message) onMessage, {
    required void Function(String) onCrash,
  }) {
    w.onmessage = ((web.MessageEvent e) => onMessage(e.data! as _Message)).toJS;
    w.onerror = ((web.Event e) {
      onCrash(
        e.isA<web.ErrorEvent>()
            ? (e as web.ErrorEvent).message
            : 'The ad detector stopped',
      );
    }).toJS;
  }

  @override
  Stream<AnalyzerUpdate> analyze(String path) {
    late final StreamController<AnalyzerUpdate> out;
    var over = false;
    web.Worker? busy;

    void finish([Object? error]) {
      if (over) return;
      over = true;
      if (error != null) out.addError(error);
      unawaited(out.close());
    }

    // The analysis blocks its worker: ending that is the only way to stop it.
    void stop() {
      busy?.terminate();
      _worker = null;
    }

    Future<void> run() async {
      final blob = await localBlob(path);
      if (blob == null) throw Exception('The download is gone');
      final w = await (_worker ?? _start());
      if (over) return;
      busy = w;
      _listen(
        w,
        (m) {
          switch (m.type) {
            case 'progress':
              if (!over) out.add(AnalyzerUpdate(m.value));
            case 'result':
              if (!over) out.add(_result(m.json));
              finish();
            case 'error':
              // After an error the core may be in any state: start afresh.
              stop();
              finish(Exception(m.message));
          }
        },
        onCrash: (e) {
          stop();
          finish(Exception(e));
        },
      );
      w.postMessage(
        {'cmd': 'analyze', 'blob': blob, 'ext': path.split('.').last}.jsify(),
      );
    }

    out = StreamController<AnalyzerUpdate>(
      onListen: () => run().catchError(finish),
      onCancel: () {
        if (over) return;
        over = true;
        if (busy != null) stop();
      },
    );
    return out.stream;
  }

  static AnalyzerUpdate _result(String json) {
    final r = jsonDecode(json) as Map<String, dynamic>;
    return AnalyzerUpdate(
      1,
      _segments(r['segments'], SegmentSource.model),
      (r['loudness'] as num?)?.toDouble(),
      _segments(r['questions'], SegmentSource.question),
    );
  }

  static List<SkipSegment> _segments(Object? json, SegmentSource source) => [
    for (final s in (json! as List).cast<Map<String, dynamic>>())
      if (SegmentCategory.fromModel(s['category'] as String)
          case final category?)
        SkipSegment(
          start: _seconds(s['start']),
          end: _seconds(s['end']),
          category: category,
          source: source,
        ),
  ];

  static Duration _seconds(Object? s) =>
      Duration(milliseconds: ((s! as num) * 1000).round());
}
