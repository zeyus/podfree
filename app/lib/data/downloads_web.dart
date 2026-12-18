import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../domain/models.dart';
import '../domain/tracker_links.dart';
import '../platform/browser.dart';
import '../platform/local_files_web.dart';
import 'database.dart';
import 'download_shared.dart';

export 'download_shared.dart';

/// Episode downloads into browser storage. They run while the page is open,
/// and only from hosts that let web pages read their files.
class DownloadService {
  DownloadService(
    this._db, {
    this.onDownloaded,
    int Function()? perServer,
    TrackerLinks Function()? trackerLinks,
    this.background = false,
  }) : _limit = HostLimiter(perServer ?? () => 2),
       _trackerLinks = trackerLinks ?? (() => TrackerLinks.ifNeeded);

  /// Which addresses to try, in order ([linksToTry]).
  final TrackerLinks Function() _trackerLinks;

  /// Unused: there's no closed-app refresh on the web.
  final bool background;

  final AppDatabase _db;
  final HostLimiter _limit;

  /// Called with the stored episode after each completed download.
  final void Function(Episode)? onDownloaded;

  final _controller = StreamController<DownloadProgress>.broadcast();
  final _progress = <String, double>{};
  final _titles = <String, String>{};
  final _aborts = <String, web.AbortController>{};

  /// Downloads stopped while still waiting for their server.
  final _cancelled = <String>{};

  /// Progress of running downloads, keyed by [key].
  Stream<DownloadProgress> get progress => _controller.stream;
  DownloadProgress get current => Map.unmodifiable(_progress);

  static String key(Episode e) => downloadKey(e);

  /// The episode title of a running or waiting download.
  String? titleOf(String k) => _titles[k];

  /// Whether download [k] has started (and isn't waiting for its server).
  bool hasStarted(String k) => _aborts.containsKey(k);

  /// Stops download [k]. The episode stays as it was (not downloaded).
  Future<void> cancel(String k) async {
    final running = _aborts[k];
    if (running != null) {
      running.abort();
      return;
    }
    if (!_progress.containsKey(k)) return;
    _cancelled.add(k);
    _forget(k);
  }

  /// Browsers may clear storage when space runs out: episodes that are gone
  /// count as not downloaded again. Call once at startup.
  Future<void> start() async {
    for (final i in await _db.downloaded()) {
      final path = i.row.localPath;
      if (path == null || await localFileExists(path)) continue;
      await _db.setLocalPath(i.row.feedUrl, i.row.guid, null);
      await _db.saveAnalysis(i.row.feedUrl, i.row.guid, modelId: null);
    }
  }

  /// Nothing to ask: progress shows in the page.
  Future<void> askNotifications() async {}

  Future<void> download(Episode e, {bool wifiOnly = false}) async {
    final k = key(e);
    if (_progress.containsKey(k)) return;
    _cancelled.remove(k);
    _titles[k] = e.title;
    _emit(k, 0); // shows as waiting until its server has a free slot
    final links = linksToTry(e.audioUrl, _trackerLinks());
    final url = loadable(Uri.parse(links.first));
    await _limit.acquire(url.host);
    if (_cancelled.remove(k)) {
      _limit.release(url.host);
      return;
    }
    final abort = _aborts[k] = web.AbortController();
    try {
      final path = '/episodes/${episodeFileName(e)}';
      for (final (i, link) in links.indexed) {
        try {
          await _store(loadable(Uri.parse(link)), path, abort, (p) {
            _emit(k, p);
          });
          break;
        } on Object {
          // From the other address, unless stopped or there's none.
          if (abort.signal.aborted || i + 1 == links.length) rethrow;
        }
      }
      await _db.setLocalPath(e.feedUrl, e.guid, path);
      final row = await _db.episode(e.feedUrl, e.guid);
      if (row != null) onDownloaded?.call(row.toEpisode());
    } on Object {
      if (!abort.signal.aborted) rethrow;
    } finally {
      _limit.release(url.host);
      _forget(k);
    }
  }

  /// Streams [url] into storage as [path]; nothing is kept if it fails.
  Future<void> _store(
    Uri url,
    String path,
    web.AbortController abort,
    void Function(double) onProgress,
  ) async {
    final web.Response res;
    try {
      res = await web.window
          .fetch('$url'.toJS, web.RequestInit(signal: abort.signal))
          .toDart;
    } on Object {
      if (abort.signal.aborted) rethrow;
      throw const BlockedByBrowserException();
    }
    final body = res.body;
    if (!res.ok || body == null) {
      throw Exception('Download failed (HTTP ${res.status})');
    }
    // Asks the browser not to clear this site's storage on its own.
    unawaited(
      web.window.navigator.storage.persist().toDart.then(
        (_) {},
        onError: (_) {},
      ),
    );
    final total = int.tryParse(res.headers.get('content-length') ?? '') ?? 0;
    final reader = body.getReader() as web.ReadableStreamDefaultReader;
    var done = 0;
    Future<void> pull(web.ReadableStreamDefaultController out) async {
      final part = await reader.read().toDart;
      if (part.done) {
        out.close();
        return;
      }
      final bytes = part.value! as JSUint8Array;
      done += bytes.toDart.length;
      if (total > 0) onProgress((done / total).clamp(0, 1));
      out.enqueue(bytes);
    }

    // Passes the download through to storage, counting what goes by.
    final source = JSObject()
      ..['pull'] = ((web.ReadableStreamDefaultController out) => pull(
        out,
      ).toJS).toJS;
    final type = res.headers.get('content-type');
    final headers = web.Headers();
    if (type != null) headers.append('content-type', type);
    final copy = web.Response(
      web.ReadableStream(source),
      web.ResponseInit(headers: headers),
    );
    final cache = await openEpisodeCache();
    await cache.put(path.toJS, copy).toDart;
  }

  Future<void> delete(Episode e) async {
    final path = e.localPath;
    if (path != null) {
      final cache = await openEpisodeCache();
      await cache.delete(path.toJS).toDart;
    }
    await _db.setLocalPath(e.feedUrl, e.guid, null);
    // The segments describe that file; a stream or a new download may carry
    // different inserted ads.
    await _db.saveAnalysis(e.feedUrl, e.guid, modelId: null);
  }

  void _forget(String k) {
    _progress.remove(k);
    _aborts.remove(k);
    _titles.remove(k);
    _controller.add(current);
  }

  void _emit(String k, double p) {
    _progress[k] = p;
    _controller.add(current);
  }

  Future<void> dispose() async {
    for (final a in _aborts.values) {
      a.abort();
    }
    await _controller.close();
  }
}
