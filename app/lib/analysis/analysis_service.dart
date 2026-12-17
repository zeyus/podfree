import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../domain/models.dart';
import '../platform/local_files.dart';
import 'ad_analyzer.dart';

/// Where on-device detection stands for one episode.
enum AnalysisState {
  /// The model isn't available on this device.
  unavailable,

  /// The model has to be fetched first (web only).
  notFetched,

  /// Detection needs the downloaded file.
  notDownloaded,
  queued,
  running,
  done,

  /// The listener stopped it; runs again only when asked.
  stopped,
  failed,
}

/// Runs on-device ad detection on downloaded episodes, one at a time (it is
/// CPU-heavy; one at a time keeps phones cool), and stores the segments.
class AnalysisService {
  AnalysisService({
    required this._db,
    required Future<AdAnalyzer?> analyzer,
    this.needsFetch,
  }) {
    unawaited(_init(analyzer));
  }

  final AppDatabase _db;

  /// Whether the model is a separate download that isn't here yet.
  final bool Function()? needsFetch;
  AdAnalyzer? _analyzer;
  bool _ready = false;
  bool _disposed = false;

  final _queue = Queue<Episode>();
  final _queued = <String>{};
  final _pendingBeforeReady = <Episode>[];
  String? _runningKey;
  StreamSubscription<AnalyzerUpdate>? _running;
  Completer<AnalyzerUpdate?>? _runningResult;
  final _progress = <String, double>{};

  final _progressController = StreamController<Map<String, double>>.broadcast();
  final _completed = StreamController<String>.broadcast();

  static String key(Episode e) => '${e.feedUrl}\n${e.guid}';

  /// Progress (`0..1`) of queued and running analyses, by [key].
  Stream<Map<String, double>> get progress => _progressController.stream;
  Map<String, double> get current => Map.unmodifiable(_progress);

  /// Keys of episodes whose model segments were just stored.
  Stream<String> get completed => _completed.stream;

  /// Whether a model is loaded; `null` while it is still loading.
  bool? get available => _ready ? _analyzer != null : null;

  /// The episode being analysed now, if any.
  Episode? get running => _runningEpisode;
  Episode? _runningEpisode;

  /// The episodes waiting for analysis, in order.
  List<Episode> get waiting => List.unmodifiable(_queue);

  /// Stops the analysis and empties the queue; they stay stopped across
  /// restarts until [retry].
  Future<void> cancelAll() async {
    for (final e in [?_runningEpisode, ..._queue]) {
      await cancel(e, remember: true);
    }
  }

  String? get modelId => _analyzer?.modelId;

  Future<void> _init(Future<AdAnalyzer?> analyzer) async {
    try {
      _analyzer = await analyzer;
    } on Object catch (e) {
      debugPrint('On-device ad detection unavailable: $e');
    }
    _ready = true;
    final a = _analyzer;
    if (a == null) return;
    debugPrint('On-device ad detection ready (model ${a.modelId})');
    // Downloads that finished while the app was closed, or analysed by an older model.
    for (final row in await _db.episodesToAnalyze(a.modelId)) {
      enqueue(row.toEpisode());
    }
    for (final e in _pendingBeforeReady) {
      enqueue(e);
    }
    _pendingBeforeReady.clear();
  }

  /// Queues a downloaded episode for analysis.
  void enqueue(Episode e) {
    if (e.localPath == null) return;
    if (!_ready) {
      _pendingBeforeReady.add(e);
      return;
    }
    if (_analyzer == null) return;
    final k = key(e);
    if (_queued.contains(k) || _runningKey == k) return;
    _queue.add(e);
    _queued.add(k);
    _setProgress(k, 0);
    unawaited(_pump());
  }

  /// Runs detection again: after a failure or a stop, or to check once more.
  /// The segments found so far stay until the new ones are stored.
  Future<void> retry(Episode e) async {
    await _db.setAnalysisError(e.feedUrl, e.guid, null);
    enqueue(e);
  }

  /// Stops (or unqueues) the analysis of [e]. With [remember] (the listener
  /// asked), it stays stopped across restarts until [retry].
  Future<void> cancel(Episode e, {bool remember = false}) async {
    final k = key(e);
    if (_queued.remove(k)) {
      _queue.removeWhere((q) => key(q) == k);
      _progress.remove(k);
      _emit();
    }
    if (_runningKey == k) await _stopRunning();
    if (remember) {
      await _db.setAnalysisError(e.feedUrl, e.guid, analysisStopped);
    }
  }

  Future<void> _stopRunning() async {
    await _running?.cancel();
    final r = _runningResult;
    if (r != null && !r.isCompleted) r.complete(null);
  }

  Future<void> _pump() async {
    if (_disposed || _runningKey != null || _queue.isEmpty) return;
    final e = _queue.removeFirst();
    final k = key(e);
    _queued.remove(k);
    _runningKey = k;
    _runningEpisode = e;
    try {
      await _analyze(e, k);
    } finally {
      _runningKey = null;
      _runningEpisode = null;
      _running = null;
      _progress.remove(k);
      _emit();
      unawaited(_pump());
    }
  }

  Future<void> _analyze(Episode e, String k) async {
    final analyzer = _analyzer!;
    final path = e.localPath!;
    if (!await localFileExists(path)) return;
    final done = _runningResult = Completer<AnalyzerUpdate?>();
    _running = analyzer
        .analyze(path)
        .listen(
          (u) {
            _setProgress(k, u.progress);
            if (u.segments != null && !done.isCompleted) done.complete(u);
          },
          onError: (Object err) {
            if (!done.isCompleted) done.completeError(err);
          },
          onDone: () {
            if (!done.isCompleted) done.complete(null); // cancelled
          },
        );
    try {
      final result = await done.future;
      if (result == null) return; // cancelled
      // The download may have been deleted while it was being analysed.
      final row = await _db.episode(e.feedUrl, e.guid);
      if (row?.localPath != path) return;
      await _db.saveAnalysis(
        e.feedUrl,
        e.guid,
        modelId: analyzer.modelId,
        segments: result.segments!,
        questions: result.questions,
        loudness: result.loudness,
      );
      if (!_disposed) _completed.add(k);
    } on Object catch (err) {
      await _db.saveAnalysis(e.feedUrl, e.guid, modelId: null, error: '$err');
      if (!_disposed) _completed.add(k);
    }
  }

  void _setProgress(String k, double p) {
    _progress[k] = p;
    _emit();
  }

  void _emit() {
    if (!_disposed) _progressController.add(current);
  }

  /// The state to show for one episode.
  AnalysisState stateOf(EpisodeRow row) {
    final k = '${row.feedUrl}\n${row.guid}';
    if (_runningKey == k) return AnalysisState.running;
    if (_queued.contains(k)) return AnalysisState.queued;
    if (row.analysisError == analysisStopped) return AnalysisState.stopped;
    if (row.analysisError != null) return AnalysisState.failed;
    if (needsFetch?.call() ?? false) return AnalysisState.notFetched;
    if (row.localPath == null) return AnalysisState.notDownloaded;
    if (available == false) return AnalysisState.unavailable;
    if (row.analyzedModel != null) return AnalysisState.done;
    return AnalysisState.queued;
  }

  Future<void> dispose() async {
    _disposed = true;
    _queue.clear();
    await _stopRunning();
    await _progressController.close();
    await _completed.close();
  }
}
