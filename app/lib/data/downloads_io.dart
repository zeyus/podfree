import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';

import '../domain/models.dart';
import '../domain/tracker_links.dart';
import 'database.dart';
import 'download_shared.dart';

export 'download_shared.dart';

/// Episode downloads (resumable, continue in the background on mobile).
class DownloadService {
  /// With [background] (the closed-app refresh), downloads are only handed
  /// to the system and not awaited; the app records them when it next starts
  /// ([start]).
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

  final bool background;

  final AppDatabase _db;

  /// At most this many downloads run at once from one server (more just
  /// split its bandwidth, and some hosts throttle or refuse).
  final HostLimiter _limit;

  /// Called with the stored episode after each completed download.
  final void Function(Episode)? onDownloaded;
  final _progress = <String, double>{};
  final _controller = StreamController<DownloadProgress>.broadcast();

  /// Progress of running downloads, keyed by [key].
  Stream<DownloadProgress> get progress => _controller.stream;
  DownloadProgress get current => Map.unmodifiable(_progress);

  static String key(Episode e) => downloadKey(e);

  final _titles = <String, String>{};
  final _tasks = <String, Task>{};

  /// Downloads stopped while still waiting for their server.
  final _cancelled = <String>{};

  /// The episode title of a running or waiting download.
  String? titleOf(String k) => _titles[k];

  /// Whether download [k] has started (and isn't waiting for its server).
  bool hasStarted(String k) => _tasks.containsKey(k);

  /// Stops download [k]. The episode stays as it was (not downloaded).
  Future<void> cancel(String k) async {
    final task = _tasks[k];
    if (task != null) {
      await FileDownloader().cancelTaskWithId(task.taskId);
      return;
    }
    if (_progress.remove(k) == null) return;
    _cancelled.add(k);
    _titles.remove(k);
    _controller.add(current);
  }

  /// Downloads [e] from [url]. With [wifiOnly], the download waits for an
  /// unmetered network (where the platform can tell).
  static DownloadTask _task(
    Episode e, {
    required String url,
    required bool wifiOnly,
  }) => DownloadTask(
    url: url,
    filename: episodeFileName(e),
    directory: 'episodes',
    baseDirectory: BaseDirectory.applicationSupport,
    updates: Updates.statusAndProgress,
    retries: 3,
    allowPause: true,
    requiresWiFi: wifiOnly,
    displayName: e.title,
    group: group,
    // Which episode, for downloads that finish while the app is closed.
    metaData: key(e),
  );

  static const group = 'episodes';

  /// Picks up downloads that finished (or are still running) while the app
  /// was closed, and keeps listening for them. Call once at startup.
  Future<void> start() async {
    final d = FileDownloader();
    d.configureNotificationForGroup(
      group,
      running: const TaskNotification('{displayName}', 'Downloading'),
      error: const TaskNotification('{displayName}', 'Download failed'),
      progressBar: true,
    );
    _updates = d.updates.listen(_onUpdate);
    await d.start(autoCleanDatabase: true);
    // Finished downloads whose news went elsewhere (e.g. the background
    // refresh saw them finish).
    for (final r in await d.database.allRecordsWithStatus(
      TaskStatus.complete,
      group: group,
    )) {
      await _onUpdate(TaskStatusUpdate(r.task, TaskStatus.complete));
      await d.database.deleteRecordWithId(r.taskId);
    }
    // Failed ones, which may work from another address.
    for (final status in [TaskStatus.failed, TaskStatus.notFound]) {
      for (final r in await d.database.allRecordsWithStatus(
        status,
        group: group,
      )) {
        await d.database.deleteRecordWithId(r.taskId);
        await _tryNext(r.task);
      }
    }
  }

  /// A download the app didn't wait for (an automatic one, perhaps while it
  /// was closed) failed: starts it again from the next address, if any.
  Future<void> _tryNext(Task task) async {
    final k = task.metaData, at = k.indexOf('\n');
    if (at < 0 || _progress.containsKey(k)) return;
    final row = await _db.episode(k.substring(0, at), k.substring(at + 1));
    if (row == null || row.localPath != null) return;
    final links = linksToTry(row.audioUrl, _trackerLinks());
    final i = links.indexOf(task.url);
    if (i < 0 || i + 1 >= links.length) return;
    await FileDownloader().enqueue(
      _task(row.toEpisode(), url: links[i + 1], wifiOnly: task.requiresWiFi),
    );
  }

  StreamSubscription<TaskUpdate>? _updates;

  /// Updates for downloads this run isn't awaiting (started before a restart,
  /// or by the background refresh).
  Future<void> _onUpdate(TaskUpdate u) async {
    final k = u.task.metaData;
    final at = k.indexOf('\n');
    if (u.task.group != group || at < 0) return;
    final (feed, guid) = (k.substring(0, at), k.substring(at + 1));
    switch (u) {
      case TaskProgressUpdate(:final progress) when progress >= 0:
        _tasks[k] ??= u.task;
        _titles[k] ??= u.task.displayName;
        _emit(k, progress.clamp(0, 1));
      case TaskStatusUpdate(status: TaskStatus.complete):
        final path = await u.task.filePath();
        final row = await _db.episode(feed, guid);
        if (row == null || row.localPath == path) return;
        if (!File(path).existsSync()) return;
        await _db.setLocalPath(feed, guid, path);
        _forget(k);
        _controller.add(current);
        final done = await _db.episode(feed, guid);
        if (done != null) onDownloaded?.call(done.toEpisode());
      case TaskStatusUpdate(:final status) when status.isFinalState:
        _forget(k);
        _controller.add(current);
        if (status case TaskStatus.failed || TaskStatus.notFound) {
          await _tryNext(u.task);
        }
      default:
    }
  }

  /// Asks (once) to show download notifications, where that needs asking.
  Future<void> askNotifications() async {
    if (_asked) return;
    _asked = true;
    try {
      final p = FileDownloader().permissions;
      final s = await p.status(PermissionType.notifications);
      if (s == PermissionStatus.undetermined) {
        await p.request(PermissionType.notifications);
      }
    } on Object {
      // Not on this platform.
    }
  }

  static bool _asked = false;
  Future<void>? _tracking;

  Future<void> download(Episode e, {bool wifiOnly = false}) async {
    final k = key(e);
    if (_progress.containsKey(k)) return;
    final links = linksToTry(e.audioUrl, _trackerLinks());
    if (background) {
      // Recorded, so the app finds it even if it missed the news (and can
      // try the next address if it failed).
      _tracking ??= FileDownloader().trackTasksInGroup(group);
      await _tracking;
      await FileDownloader().enqueue(
        _task(e, url: links.first, wifiOnly: wifiOnly),
      );
      return;
    }
    _cancelled.remove(k);
    _titles[k] = e.title;
    _emit(k, 0); // shows as waiting until its server has a free slot
    final host = Uri.tryParse(e.audioUrl)?.host ?? '';
    await _limit.acquire(host);
    if (_cancelled.remove(k)) {
      _limit.release(host);
      return;
    }
    try {
      for (final (i, url) in links.indexed) {
        final task = _tasks[k] = _task(e, url: url, wifiOnly: wifiOnly);
        final result = await FileDownloader().download(
          task,
          onProgress: (p) => _emit(k, p.clamp(0, 1)),
        );
        if (result.status == TaskStatus.complete) {
          await _db.setLocalPath(e.feedUrl, e.guid, await task.filePath());
          final row = await _db.episode(e.feedUrl, e.guid);
          if (row != null) onDownloaded?.call(row.toEpisode());
          return;
        }
        if (result.status == TaskStatus.canceled) return;
        if (i + 1 < links.length) continue; // from the other address
        throw HttpException(
          'Download ${result.status.name}: ${result.exception?.description ?? ''}',
        );
      }
    } finally {
      _limit.release(host);
      _tasks.remove(k);
      _titles.remove(k);
      _progress.remove(k);
      _controller.add(current);
    }
  }

  Future<void> delete(Episode e) async {
    final path = e.localPath;
    if (path != null) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    }
    await _db.setLocalPath(e.feedUrl, e.guid, null);
    // Model segments describe that file; a stream or a new download may carry
    // different inserted ads.
    await _db.saveAnalysis(e.feedUrl, e.guid, modelId: null);
  }

  void _forget(String k) {
    _progress.remove(k);
    _tasks.remove(k);
    _titles.remove(k);
  }

  void _emit(String k, double p) {
    _progress[k] = p;
    _controller.add(current);
  }

  Future<void> dispose() async {
    await _updates?.cancel();
    await _controller.close();
  }
}
