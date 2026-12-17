import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/ad_marks.dart';
import '../domain/list_order.dart';
import '../domain/models.dart';
import '../domain/podcast_prefs.dart';
import '../platform/background.dart';
import '../settings/app_settings.dart';
import 'database.dart';

typedef _Key = (String, String);
typedef _Json = Map<String, Object?>;

/// Why a file can't be restored, for the listener.
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

class BackupPodcast {
  BackupPodcast(
    this.podcast, {
    required this.subscribed,
    required this.prefs,
    required this.oldestFirst,
    required this.episodes,
  });
  final Podcast podcast;
  final DateTime? subscribed;
  final PodcastPrefs prefs;
  final bool oldestFirst;

  /// Only those with something to remember: the rest comes with the feed.
  final List<BackupEpisode> episodes;
}

class BackupEpisode {
  BackupEpisode(
    this.episode, {
    required this.position,
    required this.played,
    required this.isNew,
    required this.downloaded,
  });
  final Episode episode;
  final Duration position;
  final bool played;
  final bool isNew;

  /// Was downloaded. (The file isn't in the backup.)
  final bool downloaded;
}

class BackupMark {
  BackupMark(this.mark, this.podcast, this.title, this.audioUrl);
  final AdMark mark;
  final String podcast;
  final String title;
  final String audioUrl;
}

/// A backup file: the library and settings, to restore after reinstalling or on
/// another device.
///
/// The format is its own, not the database's: JSON with named fields, where a
/// reader skips what it doesn't know. So adding something needs no new
/// [version]; changing what's there does, with a step in [_upgrades]. Files of
/// every version stay readable (`test/data/fixtures/backup_v1.json`).
class Backup {
  Backup._({
    required this.app,
    required this.created,
    required this.podcasts,
    required this.queue,
    required this.player,
    required this.marks,
    required this.settings,
    required this.account,
    required this.skipped,
  });

  static const format = 'podfree-backup';
  static const version = 1;

  /// The oldest reader that can make sense of what's written here.
  static const needs = 1;

  /// Changes the JSON of version n into that of n + 1.
  static const _upgrades = <int, void Function(_Json)>{};

  /// Far more than years of listening take.
  static const maxBytes = 64 << 20;

  /// The app version that wrote it ('' if it doesn't say).
  final String app;
  final DateTime? created;
  final List<BackupPodcast> podcasts;
  final List<(String, String)> queue;

  /// The episode in the player.
  final (String, String)? player;
  final List<BackupMark> marks;

  /// As in the file: [AppSettings.restoreBackup] sorts out what it can use.
  final Map<String, Object?> settings;
  final SyncAccount? account;

  /// What was left out while reading, for the listener.
  final List<String> skipped;

  /// Episodes that were downloaded.
  late final List<(String, String)> downloaded = [
    for (final p in podcasts)
      for (final e in p.episodes)
        if (e.downloaded) (p.podcast.feedUrl, e.episode.guid),
  ];

  int get episodeCount => podcasts.fold(0, (n, p) => n + p.episodes.length);

  // ---- writing ------------------------------------------------------------

  /// The backup file. The sync account is only in it [withAccount].
  static Future<String> write(
    AppDatabase db,
    AppSettings settings, {
    required String app,
    required bool withAccount,
  }) async {
    final queue = await db.queueKeys();
    final player = settings.lastEpisode;
    final keep = {...queue, ?player};
    final podcasts = <_Json>[];
    for (final p in await db.podcastRows()) {
      final prefs = await db.prefs(p.feedUrl);
      final rows = await (db.select(
        db.episodes,
      )..where((e) => e.feedUrl.equals(p.feedUrl))).get();
      podcasts.add(
        _tidy({
          'feed': p.feedUrl,
          'title': p.title,
          'author': p.author,
          'artwork': p.artworkUrl,
          'subscribed': _date(p.subscribedAt),
          'oldestFirst': settings.podcastSort(p.feedUrl) == EpisodeSort.oldest,
          'settings': _tidy({
            'autoDownload': prefs.autoDownload,
            'keepDownloads': prefs.keepDownloads,
            'newEpisodes': prefs.newEpisodes?.name,
            'speed': prefs.speed,
            'normalizeVolume': prefs.normalizeVolume,
            'skip': {
              for (final MapEntry(:key, :value) in prefs.skipModes.entries)
                key.name: value.name,
            },
          }, keepFalse: true),
          'episodes': [
            for (final e in rows)
              if (e.played ||
                  e.isNew ||
                  e.positionMs > 0 ||
                  e.localPath != null ||
                  keep.contains((e.feedUrl, e.guid)))
                _tidy({
                  'guid': e.guid,
                  'title': e.title,
                  'audio': e.audioUrl,
                  'published': _date(e.published),
                  'durationMs': e.durationMs,
                  'artwork': e.artworkUrl,
                  'chapters': e.chaptersUrl,
                  'positionMs': e.positionMs,
                  'played': e.played,
                  'new': e.isNew,
                  'downloaded': e.localPath != null,
                }),
          ],
        }),
      );
    }
    _Json key(_Key k) => {'feed': k.$1, 'guid': k.$2};
    final account = settings.syncAccount;
    final json = {
      'format': format,
      'version': version,
      'needs': needs,
      'app': app,
      'created': _date(DateTime.now()),
      'podcasts': podcasts,
      'queue': [for (final k in queue) key(k)],
      if (player != null) 'player': key(player),
      'marks': [
        for (final m in await db.allMarkRows())
          _tidy({
            ...key((m.feedUrl, m.guid)),
            'startMs': m.startMs,
            'endMs': m.endMs,
            'label': m.label == MarkLabel.ad ? 'ad' : 'not_ad',
            'fileDurationMs': m.fileDurationMs,
            'model': m.modelId,
            'podcast': m.podcastTitle,
            'title': m.episodeTitle,
            'audio': m.audioUrl,
            'created': _date(m.created),
          }),
      ],
      'settings': settings.toBackup(),
      if (withAccount && account != null)
        'account': {
          'server': account.server,
          'username': account.username,
          'password': account.password,
        },
    };
    return _encode(json);
  }

  static String? _date(DateTime? d) => d?.toUtc().toIso8601String();

  /// Without what a reader assumes anyway.
  static _Json _tidy(_Json m, {bool keepFalse = false}) => m
    ..removeWhere(
      (_, v) =>
          v == null ||
          v == '' ||
          v == 0 ||
          (v == false && !keepFalse) ||
          (v is Map && v.isEmpty),
    );

  // ---- reading ------------------------------------------------------------

  /// Reads a backup file, off the UI isolate. What can't be used is left out
  /// (see [skipped]); throws a [BackupException] if nothing can.
  static Future<Backup> read(List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const BackupException('This file is too big to be a backup.');
    }
    return _parseInBackground(bytes);
  }

  factory Backup._parse(List<int> bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const BackupException(
        'This file is damaged, or not a Podfree backup.',
      );
    }
    if (json is! _Json || json['format'] != format) {
      throw const BackupException("This isn't a Podfree backup.");
    }
    if ((_int(json['needs']) ?? 1) > version) {
      throw const BackupException(
        'This backup is from a newer Podfree, and this version can\'t read '
        'it. Update Podfree first.',
      );
    }
    for (var v = _int(json['version']) ?? version; v < version; v++) {
      _upgrades[v]?.call(json);
    }

    var bad = 0;
    List<T> list<T extends Object>(Object? v, T? Function(_Json) read) {
      final out = <T>[];
      for (final e in v is List ? v : const <Object?>[]) {
        final r = e is _Json ? read(e) : null;
        r == null ? bad++ : out.add(r);
      }
      return out;
    }

    _Key? key(Object? v) {
      if (v is! _Json) return null;
      final feed = _url(v['feed']), guid = _string(v['guid']);
      return feed == null || guid == null ? null : (feed, guid);
    }

    final podcasts = <String, BackupPodcast>{
      for (final p in list(json['podcasts'], (p) {
        final feed = _url(p['feed']);
        if (feed == null) return null;
        return BackupPodcast(
          Podcast(
            feedUrl: feed,
            title: _string(p['title']) ?? feed,
            author: _string(p['author']) ?? '',
            artworkUrl: _url(p['artwork']),
          ),
          subscribed: _time(p['subscribed']),
          oldestFirst: p['oldestFirst'] == true,
          prefs: _prefs(p['settings']),
          episodes: list(p['episodes'], (e) => _episode(feed, e)),
        );
      }))
        p.podcast.feedUrl: p,
    };
    final known = {
      for (final p in podcasts.values)
        for (final e in p.episodes) (p.podcast.feedUrl, e.episode.guid),
    };
    final player = key(json['player']);
    final account = json['account'];
    final created = _time(json['created']);
    final marks = list(json['marks'], (m) {
      final k = key(m);
      final start = _ms(m['startMs']) ?? Duration.zero, end = _ms(m['endMs']);
      final label = switch (m['label']) {
        'ad' => MarkLabel.ad,
        'not_ad' => MarkLabel.notAd,
        _ => null,
      };
      if (k == null || end == null || end <= start || label == null) {
        return null;
      }
      return BackupMark(
        AdMark(
          feedUrl: k.$1,
          guid: k.$2,
          start: start,
          end: end,
          label: label,
          fileDuration: _ms(m['fileDurationMs']),
          modelId: _string(m['model']),
          created: _time(m['created']) ?? created,
        ),
        _string(m['podcast']) ?? '',
        _string(m['title']) ?? '',
        _url(m['audio']) ?? '',
      );
    });
    return Backup._(
      app: _string(json['app']) ?? '',
      created: created,
      podcasts: [...podcasts.values],
      queue: {
        ...list(json['queue'], (k) {
          final q = key(k);
          return known.contains(q) ? q : null;
        }),
      }.toList(),
      player: known.contains(player) ? player : null,
      marks: marks,
      settings: switch (json['settings']) {
        final _Json s => s,
        _ => const {},
      },
      account: switch (account) {
        {
          'server': final String server,
          'username': final String username,
          'password': final String password,
        }
            when _url(server.contains('://') ? server : 'https://$server') !=
                null =>
          SyncAccount(server, username, password),
        _ => null,
      },
      skipped: [
        for (final k in json.keys)
          if (!_sections.contains(k)) 'Unknown section "${_short(k)}"',
        if (bad > 0)
          bad == 1 ? 'One unreadable entry' : '$bad unreadable entries',
      ],
    );
  }

  static const _sections = {
    'format',
    'version',
    'needs',
    'app',
    'created',
    'podcasts',
    'queue',
    'player',
    'marks',
    'settings',
    'account',
  };

  static BackupEpisode? _episode(String feed, _Json e) {
    final guid = _string(e['guid']), audio = _url(e['audio']);
    if (guid == null || audio == null) return null;
    final played = e['played'] == true;
    return BackupEpisode(
      Episode(
        guid: guid,
        feedUrl: feed,
        title: _string(e['title']) ?? audio,
        audioUrl: audio,
        published: _time(e['published']),
        duration: _ms(e['durationMs']),
        artworkUrl: _url(e['artwork']),
        chaptersUrl: _url(e['chapters']),
      ),
      position: played ? Duration.zero : _ms(e['positionMs']) ?? Duration.zero,
      played: played,
      isNew: e['new'] == true && !played,
      downloaded: e['downloaded'] == true,
    );
  }

  static PodcastPrefs _prefs(Object? v) {
    if (v is! _Json) return PodcastPrefs.none;
    T? pick<T>(Object? v, bool Function(T) ok) => v is T && ok(v) ? v : null;
    final skip = v['skip'];
    return PodcastPrefs(
      autoDownload: pick<bool>(v['autoDownload'], (_) => true),
      keepDownloads: pick<int>(
        _int(v['keepDownloads']),
        (n) => n >= 1 && n <= 100,
      ),
      newEpisodes: NewEpisodeAction.parse(_string(v['newEpisodes'])),
      speed: pick<num>(v['speed'], (n) => n >= 0.5 && n <= 3)?.toDouble(),
      normalizeVolume: pick<bool>(v['normalizeVolume'], (_) => true),
      skipModes: {
        if (skip is _Json)
          for (final c in SegmentCategory.values)
            for (final m in SkipMode.values)
              if (skip[c.name] == m.name) c: m,
      },
    );
  }

  static String? _string(Object? v) =>
      v is String && v.isNotEmpty && v.length <= 10000 ? v : null;

  static String _short(String s) =>
      s.length <= 40 ? s : '${s.substring(0, 40)}…';

  /// Only web addresses: never a file on this device.
  static String? _url(Object? v) {
    final s = _string(v);
    final u = s == null ? null : Uri.tryParse(s);
    return u != null &&
            (u.isScheme('http') || u.isScheme('https')) &&
            u.host.isNotEmpty
        ? s
        : null;
  }

  static int? _int(Object? v) =>
      v is num && v.isFinite && v.abs() < 9e15 ? v.round() : null;

  /// Up to 1000 hours.
  static Duration? _ms(Object? v) {
    final n = _int(v);
    return n == null || n < 0 || n > 3600000000
        ? null
        : Duration(milliseconds: n);
  }

  static DateTime? _time(Object? v) {
    final t = v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return t != null && t.year >= 1970 && t.year < 2200 ? t : null;
  }

  // ---- restoring ----------------------------------------------------------

  /// Adds the library to what's there; nothing is removed. All of it or, if
  /// something fails, none.
  ///
  /// An episode known already stays played, and keeps the further position. The
  /// backup's queue goes before the current one, but after [playing].
  Future<void> restoreLibrary(
    AppDatabase db, {
    required bool podcasts,
    required bool progress,
    required bool queue,
    required bool marks,
    bool downloads = false,
    (String, String)? playing,
  }) => db.transaction(() async {
    if (podcasts) {
      await db.batch((b) {
        for (final p in this.podcasts) {
          b.insert(
            db.podcasts,
            PodcastsCompanion.insert(
              feedUrl: p.podcast.feedUrl,
              title: p.podcast.title,
              author: Value(p.podcast.author),
              artworkUrl: Value(p.podcast.artworkUrl),
              subscribedAt: Value.absentIfNull(p.subscribed),
              // No refreshedAt: see PodcastRepository.update.
            ),
            mode: InsertMode.insertOrIgnore,
          );
        }
      });
      for (final p in this.podcasts) {
        if (!p.prefs.isEmpty) await db.setPrefs(p.podcast.feedUrl, p.prefs);
      }
      final queued = queue ? this.queue.toSet() : const <_Key>{};
      await _episodes(
        db,
        progress: progress,
        also: {...queued, if (downloads) ...downloaded},
      );
      if (queue) {
        final current = await db.queueKeys();
        await db.reorderQueue([
          if (current.contains(playing)) ?playing,
          for (final k in this.queue)
            if (k != playing || !current.contains(k)) k,
          for (final k in current)
            if (k != playing && !queued.contains(k)) k,
        ]);
        await db.setNew(queued, false);
      }
    }
    if (marks) await _marks(db);
  });

  Future<void> _episodes(
    AppDatabase db, {
    required bool progress,
    required Set<_Key> also,
  }) async {
    final all = {
      for (final p in podcasts)
        for (final e in p.episodes)
          if (progress || also.contains((p.podcast.feedUrl, e.episode.guid)))
            (p.podcast.feedUrl, e.episode.guid): e,
    };
    final have = {
      for (final r in await db.episodesByKeys(all.keys)) (r.feedUrl, r.guid): r,
    };
    await db.upsertEpisodes([
      for (final MapEntry(:key, :value) in all.entries)
        if (!have.containsKey(key)) value.episode,
    ], markNew: false);
    if (!progress) return;
    await db.batch((b) {
      for (final MapEntry(key: k, value: e) in all.entries) {
        final old = have[k];
        final played = e.played || (old?.played ?? false);
        final at = old == null || e.position.inMilliseconds > old.positionMs
            ? e.position.inMilliseconds
            : old.positionMs;
        b.update(
          db.episodes,
          EpisodesCompanion(
            played: Value(played),
            positionMs: Value(played ? 0 : at),
            isNew: Value(!played && (e.isNew || (old?.isNew ?? false))),
          ),
          where: (t) => t.feedUrl.equals(k.$1) & t.guid.equals(k.$2),
        );
      }
    });
  }

  /// Marks that aren't there yet, in the order they were made.
  Future<void> _marks(AppDatabase db) async {
    (String, String, int, int, MarkLabel) id(AdMark m) => (
      m.feedUrl,
      m.guid,
      m.start.inMilliseconds,
      m.end.inMilliseconds,
      m.label,
    );
    final have = {for (final r in await db.allMarkRows()) id(r.toMark())};
    for (final m in marks) {
      if (!have.add(id(m.mark))) continue;
      await db.addMarks(
        [m.mark],
        podcastTitle: m.podcast,
        episodeTitle: m.title,
        audioUrl: m.audioUrl,
      );
    }
  }
}

/// Whether version [a] ("1.2.3…") is newer than [b].
bool isNewerVersion(String a, String b) {
  List<int> parts(String v) => [
    for (final m in RegExp(r'\d+').allMatches(v.split(RegExp('[+ -]')).first))
      int.tryParse(m[0]!) ?? 0,
  ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (x.elementAtOrNull(i) ?? 0) - (y.elementAtOrNull(i) ?? 0);
    if (d != 0) return d > 0;
  }
  return false;
}

/// Top-level, so the isolate closures capture only their arguments.
Future<String> _encode(Object json) =>
    runInBackground(() => const JsonEncoder().convert(json));

Future<Backup> _parseInBackground(List<int> bytes) =>
    runInBackground(() => Backup._parse(bytes));
