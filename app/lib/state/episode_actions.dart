import 'dart:async';

import '../data/database.dart';
import '../data/downloads.dart';
import '../settings/app_settings.dart';
import '../sync/sync_service.dart';

/// An episode's identity: `(feedUrl, guid)`.
typedef EpisodeKey = (String, String);

extension EpisodeRowKey on EpisodeRow {
  EpisodeKey get key => (feedUrl, guid);
}

/// What can be done to episodes, one or many at a time. Lists, menus,
/// multi-select and the player all go through here, so the rules (played means
/// out of the queue and the inbox; optionally delete the download) live in one
/// place.
class EpisodeActions {
  EpisodeActions(this.db, this.downloads, this.settings);

  final AppDatabase db;
  final DownloadService downloads;
  final AppSettings settings;

  /// Notes played / unplayed for the sync server (set when sync exists).
  SyncRecorder? recorder;

  /// The episode loaded in the player; its file is never deleted from under it.
  EpisodeKey? Function() playing = () => null;

  /// Played (to the end, or marked so) while in the player: the rest of the
  /// rules wait until it leaves it ([leftPlayer]).
  final _doneInPlayer = <EpisodeKey>{};

  /// The player got to the end of [k], more or less.
  void finishedInPlayer(EpisodeKey k) => _doneInPlayer.add(k);

  /// The player has loaded something else than [k], so its file can go.
  Future<void> leftPlayer(EpisodeKey k) async {
    if (!_doneInPlayer.remove(k)) return;
    // Unless that was undone.
    if ((await db.episode(k.$1, k.$2))?.played ?? false) {
      await playedAlready([k]);
    }
  }

  /// Runs [action] on [keys] and returns a function that puts their played /
  /// New / position state and the queue back as they were (downloads aren't
  /// restored).
  Future<Future<void> Function()> undoable(
    Iterable<EpisodeKey> keys,
    Future<void> Function(List<EpisodeKey> keys) action,
  ) async {
    final all = keys.toList();
    final rows = await db.episodesByKeys(all);
    final queue = await db.queueKeys();
    await action(all);
    return () => db.transaction(() async {
      await db.restoreState(rows);
      await db.reorderQueue(queue);
    });
  }

  /// Next up: right after the episode playing (which heads the queue).
  Future<void> playNext(Iterable<EpisodeKey> keys) =>
      db.enqueue(keys, next: true, after: playing());

  /// To the end of the queue.
  Future<void> enqueue(Iterable<EpisodeKey> keys) => db.enqueue(keys);

  Future<void> dequeue(Iterable<EpisodeKey> keys) => db.dequeue(keys);

  /// Played episodes also leave the queue and the inbox, and (if set) lose
  /// their download.
  Future<void> markPlayed(
    Iterable<EpisodeKey> keys, {
    bool played = true,
  }) async {
    final all = keys.toList();
    await db.transaction(() async {
      await db.setPlayed(all, played);
      if (played) await db.dequeue(all);
    });
    await recorder?.marked(all, played: played);
    final now = playing();
    if (all.contains(now)) {
      played ? _doneInPlayer.add(now!) : _doneInPlayer.remove(now);
    }
    if (played && settings.deletePlayed) await _deleteDownloads(all);
  }

  /// The rules for episodes that are stored as played already, e.g. because
  /// another device said so.
  Future<void> playedAlready(Iterable<EpisodeKey> keys) async {
    final all = keys.toList();
    await db.dequeue(all);
    if (settings.deletePlayed) await _deleteDownloads(all);
  }

  /// Out of the "New" inbox, without changing anything else.
  Future<void> dismissNew(Iterable<EpisodeKey> keys) => db.setNew(keys, false);

  /// Starts downloads; returns how many failed.
  /// Downloads [keys] (yourself, not auto-download); with the setting on,
  /// they also go to the end of the queue (straight away, in list order).
  /// Returns how many failed.
  Future<int> download(Iterable<EpisodeKey> keys) async {
    // Download progress shows as a notification (Android 13+ asks first).
    unawaited(downloads.askNotifications());
    final runs = <Future<bool>>[];
    final started = <EpisodeKey>[];
    for (final k in keys) {
      final row = await db.episode(k.$1, k.$2);
      if (row == null || row.localPath != null) continue;
      started.add(k);
      runs.add(
        downloads
            .download(row.toEpisode())
            .then((_) => true, onError: (_) => false),
      );
    }
    if (settings.queueDownloads && started.isNotEmpty) {
      final queued = (await db.queueKeys()).toSet();
      await db.enqueue([
        for (final k in started)
          if (!queued.contains(k)) k,
      ]);
    }
    return (await Future.wait(runs)).where((ok) => !ok).length;
  }

  /// Deletes the files; returns how many were deleted. With [keepPlaying],
  /// the episode in the player keeps its file.
  Future<int> deleteDownloads(
    Iterable<EpisodeKey> keys, {
    bool keepPlaying = false,
  }) => _deleteDownloads(keys.toList(), keepPlaying: keepPlaying);

  Future<int> _deleteDownloads(
    List<EpisodeKey> keys, {
    bool keepPlaying = true,
  }) async {
    final now = playing();
    var n = 0;
    for (final k in keys) {
      if (keepPlaying && k == now) continue;
      final row = await db.episode(k.$1, k.$2);
      if (row?.localPath != null) {
        await downloads.delete(row!.toEpisode());
        n++;
      }
    }
    return n;
  }
}
