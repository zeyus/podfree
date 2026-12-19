import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:http/http.dart' as http;

import '../data/database.dart';
import '../settings/app_settings.dart';
import '../state/episode_actions.dart';
import '../state/subscriptions.dart';
import 'gpodder_client.dart';

/// Notes what happens to episodes, for the sync server. Records only while a
/// sync account is set; uploading happens in [SyncService.sync].
class SyncRecorder {
  SyncRecorder(this.db, this.settings);

  final AppDatabase db;
  final AppSettings settings;

  /// Called after something was recorded (the sync service then syncs soon).
  void Function()? onRecorded;

  bool get enabled => settings.syncAccount != null;

  /// Listened from [started] to [position]; [total] is the length. Seconds.
  Future<void> played(
    EpisodeKey key, {
    required int started,
    required int position,
    required int? total,
  }) async {
    if (!enabled) return;
    await db.recordSyncAction(
      SyncActionsCompanion.insert(
        feedUrl: key.$1,
        guid: key.$2,
        action: 'play',
        started: Value(started),
        position: Value(position),
        total: Value(total),
        at: DateTime.now(),
      ),
    );
    onRecorded?.call();
  }

  /// Marked played (or unplayed) by hand.
  Future<void> marked(Iterable<EpisodeKey> keys, {required bool played}) async {
    if (!enabled) return;
    final rows = await db.episodesByKeys(keys);
    final now = DateTime.now();
    for (final r in rows) {
      // "Played" is a play action that reached the end.
      final total = ((r.durationMs ?? 1000) / 1000).round().clamp(1, 1 << 30);
      await db.recordSyncAction(
        SyncActionsCompanion.insert(
          feedUrl: r.feedUrl,
          guid: r.guid,
          action: played ? 'play' : 'new',
          started: Value(played ? 0 : null),
          position: Value(played ? total : null),
          total: Value(played ? total : null),
          at: now,
        ),
      );
    }
    onRecorded?.call();
  }
}

/// What one sync did.
class SyncReport {
  int followed = 0, unfollowed = 0, sentFeeds = 0;

  /// Feeds the server lists that couldn't be followed, with why.
  final failed = <(String, String)>[];

  @override
  String toString() {
    final parts = [
      if (followed > 0) 'followed $followed',
      if (unfollowed > 0) 'unfollowed $unfollowed',
      if (sentFeeds > 0) 'sent $sentFeeds subscription changes',
      if (failed.isNotEmpty) '${failed.length} feeds failed',
    ];
    return parts.isEmpty ? 'Already in step' : parts.join(', ');
  }
}

/// Two-way sync with a gpodder.net API v2 server: subscriptions, and episode
/// positions / played state. Works with the user's own server too.
///
/// * Subscriptions: changes since the last sync go both ways; local changes are
///   found against the set of feeds at the last sync. The first sync merges.
/// * Episodes: the server's newest action per episode is applied unless this
///   device has unsent changes to that episode, or it's loaded in the player.
class SyncService {
  SyncService({
    required this.db,
    required this.settings,
    required this.subscriptions,
    required this.recorder,
    http.Client Function()? client,
  }) : _newClient = client ?? http.Client.new {
    recorder.onRecorded = _soon;
  }

  final AppDatabase db;
  final AppSettings settings;
  final Subscriptions subscriptions;
  final SyncRecorder recorder;
  final http.Client Function() _newClient;

  /// The episode loaded in the player; the server never moves it.
  EpisodeKey? Function() playing = () => null;

  /// Told which episodes another device finished.
  Future<void> Function(List<EpisodeKey>) onPlayed = (_) async {};

  Future<SyncReport>? _running;
  Timer? _timer, _debounce;

  /// Positions reach other devices this long after a pause.
  static const settle = Duration(minutes: 1);

  /// Checks an account (login + device registration) without syncing.
  Future<void> verify(SyncAccount a) async {
    final c = _clientFor(a);
    try {
      await c.login();
      await c.registerDevice(await _deviceId(), caption: _caption());
    } finally {
      c.close();
    }
  }

  /// Syncs now (calls while one runs share it). Errors are stored in the
  /// settings (shown in the sync screen) and rethrown.
  Future<SyncReport> sync() => _running ??= _sync().whenComplete(() {
    _running = null;
  });

  Future<void> _quietly() async {
    try {
      await sync();
    } on Object {
      // Stored in the settings; shown on the sync screen.
    }
  }

  /// At startup, then on the feed refresh interval (and after local changes).
  void start() {
    _timer?.cancel();
    if (settings.syncAccount == null) return;
    unawaited(_quietly());
    final every = settings.refreshInterval;
    if (every > Duration.zero) {
      _timer = Timer.periodic(every, (_) => _quietly());
    }
  }

  void _soon() {
    _debounce?.cancel();
    _debounce = Timer(settle, _quietly);
  }

  Future<SyncReport> _sync() async {
    final report = SyncReport();
    final account = settings.syncAccount;
    if (account == null) return report;
    final c = _clientFor(account);
    try {
      final device = await _deviceId();
      await c.registerDevice(device, caption: _caption());
      await _syncSubscriptions(c, device, report);
      await _syncEpisodes(c, device);
      debugPrint('sync: $report');
      for (final (url, why) in report.failed) {
        debugPrint('sync: could not follow $url: $why');
      }
      await settings.setSyncResult(
        at: DateTime.now(),
        summary: report.toString(),
      );
      return report;
    } on Object catch (e) {
      debugPrint('sync failed: $e');
      await settings.setSyncResult(at: DateTime.now(), error: '$e');
      rethrow;
    } finally {
      c.close();
    }
  }

  Future<Set<String>> _feeds() async => {
    for (final p in await db.podcastRows()) p.feedUrl,
  };

  Future<void> _syncSubscriptions(
    GpodderClient c,
    String device,
    SyncReport report,
  ) async {
    final local = await _feeds();
    final known = settings.syncKnownFeeds;
    final addedHere = local.difference(known);
    final removedHere = known.difference(local);

    final remote = await c.subscriptionChanges(
      device,
      since: settings.syncSubscriptionsSince,
    );
    // Servers that keep subscriptions per device (as gpodder.net does) give a
    // new device nothing above: merge the account's full list in, once.
    final all = settings.syncMergedAll ? null : await c.allSubscriptions();
    final toFollow = {
      ...remote.add,
      ...?all,
    }.difference(local).difference(removedHere).toList();
    debugPrint(
      'sync: server lists ${remote.add.length} added, '
      '${remote.remove.length} removed'
      '${all == null ? '' : ', ${all.length} on the account'}; '
      'following ${toFollow.length}',
    );
    await _followAll(toFollow, report);
    for (final url in remote.remove) {
      if (!local.contains(url) || addedHere.contains(url)) continue;
      await subscriptions.unfollow(url);
      report.unfollowed++;
    }

    var since = remote.timestamp;
    if (addedHere.isNotEmpty || removedHere.isNotEmpty) {
      final ts = await c.uploadSubscriptionChanges(
        device,
        add: addedHere.toList(),
        remove: removedHere.toList(),
      );
      if (ts > 0) since = max(since, ts);
      report.sentFeeds = addedHere.length + removedHere.length;
    }
    await settings.saveSyncState(
      subscriptionsSince: since,
      knownFeeds: await _feeds(),
      mergedAll: true,
    );
  }

  /// Follows feeds a few at a time; a dead feed doesn't fail the sync.
  Future<void> _followAll(List<String> urls, SyncReport report) async {
    var next = 0;
    Future<void> worker() async {
      while (next < urls.length) {
        final url = urls[next++];
        try {
          await subscriptions.follow(url, quiet: true);
          report.followed++;
        } on Object catch (e) {
          report.failed.add((url, '$e'));
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < min(Subscriptions.parallel, urls.length); i++)
        worker(),
    ]);
  }

  Future<void> _syncEpisodes(GpodderClient c, String device) async {
    final pending = await db.pendingSyncActions();
    final dirty = {for (final (a, _) in pending) (a.feedUrl, a.guid)};
    final (remote, since) = await c.episodeActions(
      since: settings.syncActionsSince,
    );
    if (remote.isNotEmpty) {
      final index = await db.episodeIndex();
      final now = playing();
      for (final a in remote) {
        if (a.device == device) continue;
        final key = index.find(a.podcast, a.episode, a.guid);
        if (key == null || key == now || dirty.contains(key)) continue;
        switch (a.action) {
          case 'play':
            final pos = a.position ?? 0;
            final total = a.total ?? 0;
            final done = total > 0 && pos >= total - 15;
            final news = done && !((await db.episode(key.$1, key.$2))!.played);
            await db.applyRemoteState(
              key,
              played: done,
              positionMs: pos * 1000,
            );
            // (Not again for one that was downloaded to hear it again.)
            if (news) await onPlayed([key]);
          case 'new':
            await db.applyRemoteState(key, played: false, positionMs: 0);
        }
      }
    }
    if (pending.isNotEmpty) {
      await c.uploadEpisodeActions([
        for (final (a, url) in pending)
          EpisodeAction(
            podcast: a.feedUrl,
            episode: url,
            guid: a.guid,
            action: a.action,
            timestamp: a.at,
            started: a.started,
            position: a.position,
            total: a.total,
            device: device,
          ),
      ]);
      await db.clearSyncActions(pending.last.$1.id);
    }
    // The download's timestamp, not the upload's: an action another device
    // sent in between isn't skipped (our own come back and are ignored).
    await settings.saveSyncState(actionsSince: since);
  }

  GpodderClient _clientFor(SyncAccount a) => GpodderClient(
    server: a.server,
    username: a.username,
    password: a.password,
    client: _newClient(),
  );

  Future<String> _deviceId() async {
    var id = settings.syncDeviceId;
    if (id.isEmpty) {
      final r = Random.secure();
      final suffix = List.generate(
        8,
        (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[r.nextInt(36)],
      ).join();
      id = 'podfree-$_os-$suffix';
      await settings.setSyncDeviceId(id);
    }
    return id;
  }

  static String get _os => kIsWeb ? 'web' : Platform.operatingSystem;

  static String _caption() =>
      'Podfree (${_os[0].toUpperCase()}${_os.substring(1)})';

  void dispose() {
    _timer?.cancel();
    _debounce?.cancel();
  }
}
