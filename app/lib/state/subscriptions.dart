import 'dart:async';

import '../data/database.dart';
import '../data/downloads.dart';
import '../data/repository.dart';
import '../domain/opml.dart';
import '../domain/podcast_prefs.dart';
import '../platform/background.dart';
import '../settings/app_settings.dart';

/// Keeps followed podcasts up to date: refreshes feeds (at startup and on an
/// interval while the app runs), then applies each podcast's settings in effect
/// to its new episodes: where they go (New, the queue, nowhere) and whether
/// they download.
class Subscriptions {
  Subscriptions({
    required this.db,
    required this.repo,
    required this.downloads,
    required this.settings,
  });

  final AppDatabase db;
  final PodcastRepository repo;
  final DownloadService downloads;
  final AppSettings settings;

  Timer? _timer;
  Future<void>? _running;

  /// Feeds fetched at once: enough to be quick, few enough not to hog the
  /// network or the UI isolate's event loop.
  static const parallel = 4;

  Future<EffectivePrefs> prefsOf(String feedUrl) async =>
      EffectivePrefs(settings, await db.prefs(feedUrl));

  /// Follows a podcast and applies its settings to its latest episode. With
  /// [quiet] (bulk imports), nothing goes to New or the queue; auto-download
  /// catches up at the next refresh.
  Future<void> follow(
    String feedUrl, {
    String? artworkFallback,
    bool quiet = false,
  }) async {
    final u = await repo.update(feedUrl, artworkFallback: artworkFallback);
    if (quiet) {
      await db.setNew([for (final g in u.newGuids) (feedUrl, g)], false);
      return;
    }
    await _apply(u);
  }

  /// Follows every feed of an OPML file that isn't followed yet ([parallel]
  /// at a time). [onProgress] gets (done, total). Returns the feeds that
  /// failed, with why.
  Future<ImportResult> importOpml(
    String opml, {
    void Function(int done, int total)? onProgress,
  }) async {
    final feeds = await _parseOpml(opml);
    final have = {for (final p in await db.podcastRows()) p.feedUrl};
    final todo = [
      for (final f in feeds)
        if (!have.contains(f.url)) f,
    ];
    final failed = <(OpmlFeed, Object)>[];
    var done = 0;
    onProgress?.call(0, todo.length);
    final pending = todo.reversed.toList();
    Future<void> worker() async {
      while (pending.isNotEmpty) {
        final f = pending.removeLast();
        try {
          await follow(f.url, quiet: true);
        } on Object catch (e) {
          failed.add((f, e));
        }
        onProgress?.call(++done, todo.length);
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    return ImportResult(
      found: feeds.length,
      added: todo.length - failed.length,
      failed: failed,
    );
  }

  /// The followed podcasts as OPML, alphabetically.
  Future<String> exportOpml() async {
    final rows = await db.podcastRows()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return buildOpml([
      for (final p in rows) OpmlFeed(p.feedUrl, title: p.title),
    ]);
  }

  /// Stops following a podcast: its downloads are deleted along with it.
  Future<void> unfollow(String feedUrl) async {
    for (final r in await db.watchEpisodes(feedUrl).first) {
      if (r.localPath != null) await downloads.delete(r.toEpisode());
    }
    await repo.unsubscribe(feedUrl);
  }

  /// Refreshes one podcast.
  Future<void> refresh(String feedUrl) async =>
      _apply(await repo.refresh(feedUrl));

  /// Refreshes every followed podcast. A failing feed doesn't stop the others.
  /// With [ifOlderThan], only feeds not refreshed that recently. Calls made
  /// while one runs share it.
  Future<void> refreshAll({Duration? ifOlderThan}) =>
      _running ??= _refreshAll(ifOlderThan).whenComplete(() => _running = null);

  Future<void> _refreshAll(Duration? ifOlderThan) async {
    final now = DateTime.now();
    final feeds = [
      for (final p in await db.podcastRows())
        if (ifOlderThan == null ||
            p.refreshedAt == null ||
            now.difference(p.refreshedAt!) >= ifOlderThan)
          p.feedUrl,
    ];
    final pending = [...feeds];
    Future<void> worker() async {
      while (pending.isNotEmpty) {
        final f = pending.removeLast();
        try {
          await refresh(f);
        } on Object {
          // Offline or a broken feed: try again next time.
        }
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
  }

  /// Refreshes at startup (if stale) and then on the interval from settings.
  /// Call again after the interval setting changes.
  void start() {
    _timer?.cancel();
    final every = settings.refreshInterval;
    if (every == Duration.zero) return;
    unawaited(refreshAll(ifOlderThan: every));
    _timer = Timer.periodic(every, (_) => refreshAll(ifOlderThan: every));
  }

  Future<void> _apply(FeedUpdate u) async {
    if (u.restored) return; // auto-download catches up at the next refresh
    final feed = u.podcast.feedUrl;
    final prefs = await prefsOf(feed);
    final keys = [for (final g in u.newGuids) (feed, g)];
    if (keys.isNotEmpty) {
      switch (prefs.newEpisodes) {
        case NewEpisodeAction.inbox:
          break; // upsert already put them in New
        case NewEpisodeAction.queueEnd:
          await db.enqueue(keys);
        case NewEpisodeAction.queueNext:
          await db.enqueue(keys, next: true);
        case NewEpisodeAction.none:
          await db.setNew(keys, false);
      }
    }
    if (prefs.autoDownload) await autoDownload(feed, prefs.keepDownloads);
  }

  /// Downloads the newest unplayed episodes until [keep] of them are
  /// downloaded. Never deletes anything (played downloads go per the "delete
  /// played" setting).
  Future<void> autoDownload(String feedUrl, int keep) async {
    for (final r in await db.newestUnplayed(feedUrl, keep)) {
      if (r.localPath != null) continue;
      unawaited(
        downloads
            .download(r.toEpisode(), wifiOnly: settings.wifiOnly)
            .catchError((Object _) {}),
      );
    }
  }

  void dispose() => _timer?.cancel();
}

/// What an OPML import did.
class ImportResult {
  const ImportResult({
    required this.found,
    required this.added,
    required this.failed,
  });

  /// Feeds in the file.
  final int found;

  /// Newly followed (the rest were followed already, or failed).
  final int added;
  final List<(OpmlFeed, Object)> failed;
}

/// Off the UI isolate. (A top-level function, so the closure sent to the
/// isolate captures nothing but the text.)
Future<List<OpmlFeed>> _parseOpml(String text) =>
    runInBackground(() => parseOpml(text));
