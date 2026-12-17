import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/ad_marks.dart';
import '../domain/models.dart' as m;
import '../domain/podcast_prefs.dart';

part 'database.g.dart';

@DataClassName('PodcastRow')
class Podcasts extends Table {
  TextColumn get feedUrl => text()();
  TextColumn get title => text()();
  TextColumn get author => text().withDefault(const Constant(''))();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get artworkUrl => text().nullable()();
  DateTimeColumn get subscribedAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get refreshedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {feedUrl};
}

@DataClassName('EpisodeRow')
@TableIndex(name: 'episodes_new', columns: {#isNew, #published})
@TableIndex(name: 'episodes_feed_published', columns: {#feedUrl, #published})
class Episodes extends Table {
  TextColumn get feedUrl =>
      text().references(Podcasts, #feedUrl, onDelete: KeyAction.cascade)();
  TextColumn get guid => text()();
  TextColumn get title => text()();
  TextColumn get audioUrl => text()();
  DateTimeColumn get published => dateTime().nullable()();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get artworkUrl => text().nullable()();
  TextColumn get localPath => text().nullable()();
  IntColumn get positionMs => integer().withDefault(const Constant(0))();
  BoolColumn get played => boolean().withDefault(const Constant(false))();

  /// `<podcast:chapters>` JSON link from the feed.
  TextColumn get chaptersUrl => text().nullable()();

  /// In the "New" inbox: arrived with a feed refresh and not yet played, queued
  /// or dismissed.
  BoolColumn get isNew => boolean().withDefault(const Constant(false))();

  /// Id of the on-device model whose segments are stored for the downloaded file
  /// (null: not analysed). A different id after an app update means "analyse again".
  TextColumn get analyzedModel => text().nullable()();
  TextColumn get analysisError => text().nullable()();

  /// Integrated loudness from the analysis (LUFS, mono downmix).
  RealColumn get loudness => real().nullable()();

  @override
  Set<Column> get primaryKey => {feedUrl, guid};
}

@DataClassName('SegmentRow')
@TableIndex(name: 'segments_episode', columns: {#feedUrl, #guid})
class Segments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get feedUrl => text()();
  TextColumn get guid => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get category => textEnum<m.SegmentCategory>()();
  TextColumn get source => textEnum<m.SegmentSource>()();
}

/// A podcast's own settings; a null column means "the app-wide default".
@DataClassName('PodcastSettingsRow')
class PodcastSettings extends Table {
  TextColumn get feedUrl => text()();
  BoolColumn get autoDownload => boolean().nullable()();
  IntColumn get keepDownloads => integer().nullable()();
  TextColumn get newEpisodes => text().nullable()();
  RealColumn get speed => real().nullable()();
  BoolColumn get normalizeVolume => boolean().nullable()();

  /// `category=mode` pairs, comma-separated (only the overridden categories).
  TextColumn get skipModes => text().nullable()();

  @override
  Set<Column> get primaryKey => {feedUrl};
}

/// Episode actions waiting to be uploaded to the sync server (gpodder API).
@DataClassName('SyncActionRow')
class SyncActions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get feedUrl => text()();
  TextColumn get guid => text()();

  /// `play` or `new`.
  TextColumn get action => text()();

  /// Seconds, for `play`.
  IntColumn get started => integer().nullable()();
  IntColumn get position => integer().nullable()();
  IntColumn get total => integer().nullable()();
  DateTimeColumn get at => dateTime()();
}

/// The play queue: episodes in [position] order.
@DataClassName('QueueRow')
class QueueEntries extends Table {
  @override
  String get tableName => 'queue';

  TextColumn get feedUrl => text()();
  TextColumn get guid => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {feedUrl, guid};
}

/// Finds local episodes for the sync server's actions.
class EpisodeIndex {
  const EpisodeIndex(this._byUrl, this._byGuid);
  final Map<String, (String, String)> _byUrl;
  final Map<(String, String), (String, String)> _byGuid;

  (String, String)? find(String feedUrl, String audioUrl, String? guid) =>
      _byUrl[audioUrl] ?? (guid == null ? null : _byGuid[(feedUrl, guid)]);
}

/// An episode with its podcast's title and artwork, for lists that mix podcasts.
class EpisodeItem {
  const EpisodeItem(this.row, this.podcastTitle, this.podcastArtwork);
  final EpisodeRow row;
  final String podcastTitle;
  final String? podcastArtwork;

  /// `feedUrl\nguid`, as used by downloads, analysis and the player.
  String get key => '${row.feedUrl}\n${row.guid}';
}

/// The listener's ad / not-ad marks ([AdMark]). Not tied to the podcast and
/// episode rows: kept, with the episode's title and address, after an
/// unsubscribe, since they are training labels too.
@DataClassName('AdMarkRow')
@TableIndex(name: 'ad_marks_episode', columns: {#feedUrl, #guid})
class AdMarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get feedUrl => text()();
  TextColumn get guid => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get label => textEnum<MarkLabel>()();
  IntColumn get fileDurationMs => integer().nullable()();
  TextColumn get modelId => text().nullable()();
  TextColumn get podcastTitle => text().withDefault(const Constant(''))();
  TextColumn get episodeTitle => text().withDefault(const Constant(''))();
  TextColumn get audioUrl => text().withDefault(const Constant(''))();
  DateTimeColumn get created => dateTime()();
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Podcasts,
    Episodes,
    Segments,
    QueueEntries,
    PodcastSettings,
    SyncActions,
    Settings,
    AdMarks,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'podfree',
              // One connection shared by the app and the background refresh
              // when both run at once.
              native: const DriftNativeOptions(shareAcrossIsolates: true),
              // Files in web/ (see its README).
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ),
      );

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(episodes, episodes.analyzedModel);
        await m.addColumn(episodes, episodes.analysisError);
      }
      if (from < 3) {
        // Version 3 drops the runtime SponsorBlock lookup: ad times come from the
        // on-device model (and the listener) only.
        await customStatement(
          "DELETE FROM segments WHERE source = 'sponsorBlock'",
        );
        await m.dropColumn(podcasts, 'youtube_channel_id');
        for (final c in [
          'youtube_video_id',
          'sb_status',
          'sb_video_duration_ms',
        ]) {
          await m.dropColumn(episodes, c);
        }
      }
      if (from < 4) {
        await m.addColumn(episodes, episodes.isNew);
        await m.addColumn(episodes, episodes.chaptersUrl);
        await m.createTable(queueEntries);
        await m.createIndex(episodesNew);
        await m.createIndex(episodesFeedPublished);
        await m.createIndex(segmentsEpisode);
      }
      if (from < 5) await m.createTable(podcastSettings);
      if (from < 6) await m.createTable(syncActions);
      if (from < 7) {
        await m.addColumn(episodes, episodes.loudness);
        // (Created with the column above when upgrading from before 5.)
        if (from >= 5) {
          await m.addColumn(podcastSettings, podcastSettings.normalizeVolume);
        }
      }
      if (from < 8) {
        await m.createTable(adMarks);
        await m.createIndex(adMarksEpisode);
      }
    },
    beforeOpen: (details) async => customStatement('PRAGMA foreign_keys = ON'),
  );

  // ---- podcasts -----------------------------------------------------------

  Stream<List<m.Podcast>> watchPodcasts() =>
      (select(podcasts)..orderBy([(p) => OrderingTerm.asc(p.title)]))
          .watch()
          .map((rows) => rows.map(_podcast).toList());

  Future<List<PodcastRow>> podcastRows() => select(podcasts).get();

  Future<PodcastRow?> podcastRow(String feedUrl) => (select(
    podcasts,
  )..where((p) => p.feedUrl.equals(feedUrl))).getSingleOrNull();

  /// How many episodes a podcast has, and how many are downloaded.
  Future<(int, int)> episodeCounts(String feedUrl) async {
    final all = episodes.guid.count();
    final downloaded = episodes.localPath.count();
    final row =
        await (selectOnly(episodes)
              ..addColumns([all, downloaded])
              ..where(episodes.feedUrl.equals(feedUrl)))
            .getSingle();
    return (row.read(all) ?? 0, row.read(downloaded) ?? 0);
  }

  Future<m.Podcast?> podcast(String feedUrl) async {
    final row = await (select(
      podcasts,
    )..where((p) => p.feedUrl.equals(feedUrl))).getSingleOrNull();
    return row == null ? null : _podcast(row);
  }

  Stream<m.Podcast?> watchPodcast(String feedUrl) =>
      (select(podcasts)..where((p) => p.feedUrl.equals(feedUrl)))
          .watchSingleOrNull()
          .map((r) => r == null ? null : _podcast(r));

  /// Inserts or updates the podcast.
  Future<void> upsertPodcast(m.Podcast p) => into(podcasts).insert(
    PodcastsCompanion.insert(
      feedUrl: p.feedUrl,
      title: p.title,
      author: Value(p.author),
      description: Value(p.description),
      artworkUrl: Value(p.artworkUrl),
      refreshedAt: Value(DateTime.now()),
    ),
    onConflict: DoUpdate(
      (_) => PodcastsCompanion(
        title: Value(p.title),
        author: Value(p.author),
        description: Value(p.description),
        artworkUrl: Value(p.artworkUrl),
        refreshedAt: Value(DateTime.now()),
      ),
    ),
  );

  Future<void> deletePodcast(String feedUrl) async {
    await (delete(segments)..where((s) => s.feedUrl.equals(feedUrl))).go();
    await (delete(queueEntries)..where((q) => q.feedUrl.equals(feedUrl))).go();
    await (delete(
      podcastSettings,
    )..where((p) => p.feedUrl.equals(feedUrl))).go();
    await (delete(podcasts)..where((p) => p.feedUrl.equals(feedUrl))).go();
  }

  // ---- episodes -----------------------------------------------------------

  Stream<List<EpisodeRow>> watchEpisodes(String feedUrl) =>
      (select(episodes)
            ..where((e) => e.feedUrl.equals(feedUrl))
            ..orderBy([(e) => OrderingTerm.desc(e.published)]))
          .watch();

  Future<EpisodeRow?> episode(String feedUrl, String guid) =>
      (select(episodes)
            ..where((e) => e.feedUrl.equals(feedUrl) & e.guid.equals(guid)))
          .getSingleOrNull();

  Stream<EpisodeRow?> watchEpisode(String feedUrl, String guid) =>
      (select(episodes)
            ..where((e) => e.feedUrl.equals(feedUrl) & e.guid.equals(guid)))
          .watchSingleOrNull();

  /// Adds new episodes and refreshes feed-owned fields of known ones; local state
  /// (download, position, analysis, inbox) is kept. Episodes not seen before go
  /// into the "New" inbox when [markNew].
  Future<void> upsertEpisodes(List<m.Episode> eps, {bool markNew = true}) =>
      batch((b) {
        for (final e in eps) {
          b.insert(
            episodes,
            EpisodesCompanion.insert(
              feedUrl: e.feedUrl,
              guid: e.guid,
              title: e.title,
              audioUrl: e.audioUrl,
              published: Value(e.published),
              durationMs: Value(e.duration?.inMilliseconds),
              description: Value(e.description),
              artworkUrl: Value(e.artworkUrl),
              chaptersUrl: Value(e.chaptersUrl),
              isNew: Value(markNew),
            ),
            onConflict: DoUpdate(
              (_) => EpisodesCompanion(
                title: Value(e.title),
                audioUrl: Value(e.audioUrl),
                published: Value(e.published),
                durationMs: Value(e.duration?.inMilliseconds),
                description: Value(e.description),
                artworkUrl: Value(e.artworkUrl),
                chaptersUrl: Value(e.chaptersUrl),
              ),
            ),
          );
        }
      });

  Future<void> _updateEpisode(
    String feedUrl,
    String guid,
    EpisodesCompanion c,
  ) => (update(
    episodes,
  )..where((e) => e.feedUrl.equals(feedUrl) & e.guid.equals(guid))).write(c);

  Future<void> setLocalPath(String feedUrl, String guid, String? path) =>
      _updateEpisode(feedUrl, guid, EpisodesCompanion(localPath: Value(path)));

  Future<void> savePosition(
    String feedUrl,
    String guid,
    Duration position, {
    bool? played,
  }) => _updateEpisode(
    feedUrl,
    guid,
    EpisodesCompanion(
      positionMs: Value(position.inMilliseconds),
      played: Value.absentIfNull(played),
    ),
  );

  /// Downloaded episodes not yet analysed by model [modelId], or analysed
  /// before loudness was measured (schema 7).
  Future<List<EpisodeRow>> episodesToAnalyze(String modelId) =>
      (select(episodes)..where(
            (e) =>
                e.localPath.isNotNull() &
                (e.analyzedModel.isNull() |
                    e.analyzedModel.equals(modelId).not() |
                    e.loudness.isNull()) &
                e.analysisError.isNull(),
          ))
          .get();

  /// Stores the model's segments and questions for an episode (or the error that
  /// stopped it).
  Future<void> saveAnalysis(
    String feedUrl,
    String guid, {
    required String? modelId,
    List<m.SkipSegment> segments = const [],
    List<m.SkipSegment> questions = const [],
    double? loudness,
    String? error,
  }) => transaction(() async {
    await replaceSegments(feedUrl, guid, m.SegmentSource.model, segments);
    await replaceSegments(feedUrl, guid, m.SegmentSource.question, questions);
    await _updateEpisode(
      feedUrl,
      guid,
      EpisodesCompanion(
        analyzedModel: Value(modelId),
        analysisError: Value(error),
        loudness: Value.absentIfNull(loudness),
      ),
    );
  });

  /// Sets or clears the analysis error alone (segments and model kept), e.g.
  /// [analysisStopped] when the listener stops detection.
  /// Forgets every ad detection failure (not the listener's stops), so those
  /// episodes are tried again. Returns how many.
  Future<int> clearAnalysisFailures() =>
      (update(episodes)..where(
            (e) =>
                e.analysisError.isNotNull() &
                e.analysisError.equals(analysisStopped).not(),
          ))
          .write(const EpisodesCompanion(analysisError: Value(null)));

  Future<void> setAnalysisError(String feedUrl, String guid, String? error) =>
      _updateEpisode(
        feedUrl,
        guid,
        EpisodesCompanion(analysisError: Value(error)),
      );

  /// A podcast's typical loudness: the mean over its measured episodes (for
  /// episodes not measured yet, e.g. streamed). Null if none are.
  Future<double?> feedLoudness(String feedUrl) async {
    final avg = episodes.loudness.avg();
    final q = selectOnly(episodes)
      ..addColumns([avg])
      ..where(episodes.feedUrl.equals(feedUrl) & episodes.loudness.isNotNull());
    return (await q.getSingle()).read(avg);
  }

  // ---- inbox and bulk state ------------------------------------------------

  Expression<bool> _isAny(Iterable<(String, String)> keys) => keys
      .map((k) => episodes.feedUrl.equals(k.$1) & episodes.guid.equals(k.$2))
      .reduce((a, b) => a | b);

  /// Applies [c] to many episodes at once (in chunks, so SQLite's expression
  /// depth limit is never hit).
  Future<void> _updateMany(
    Iterable<(String, String)> keys,
    EpisodesCompanion c,
  ) => transaction(() async {
    final all = keys.toList();
    for (var i = 0; i < all.length; i += 200) {
      final chunk = all.sublist(i, (i + 200).clamp(0, all.length));
      await (update(episodes)..where((_) => _isAny(chunk))).write(c);
    }
  });

  /// Marks episodes played (or unplayed). Played ones also leave the inbox, and
  /// their saved position resets so a replay starts at the beginning.
  Future<void> setPlayed(Iterable<(String, String)> keys, bool played) =>
      _updateMany(
        keys,
        played
            ? const EpisodesCompanion(
                played: Value(true),
                isNew: Value(false),
                positionMs: Value(0),
              )
            : const EpisodesCompanion(played: Value(false)),
      );

  /// Writes back played / inbox / position from earlier copies of the rows
  /// (undo).
  Future<void> restoreState(Iterable<EpisodeRow> rows) => batch((b) {
    for (final r in rows) {
      b.update(
        episodes,
        EpisodesCompanion(
          played: Value(r.played),
          isNew: Value(r.isNew),
          positionMs: Value(r.positionMs),
        ),
        where: (e) => e.feedUrl.equals(r.feedUrl) & e.guid.equals(r.guid),
      );
    }
  });

  Future<List<EpisodeRow>> episodesByKeys(
    Iterable<(String, String)> keys,
  ) async {
    final all = keys.toList();
    final out = <EpisodeRow>[];
    for (var i = 0; i < all.length; i += 200) {
      final chunk = all.sublist(i, (i + 200).clamp(0, all.length));
      out.addAll(await (select(episodes)..where((_) => _isAny(chunk))).get());
    }
    return out;
  }

  /// Puts episodes into the "New" inbox or takes them out.
  Future<void> setNew(Iterable<(String, String)> keys, bool isNew) =>
      _updateMany(keys, EpisodesCompanion(isNew: Value(isNew)));

  /// Takes all of a podcast's episodes out of the "New" inbox.
  Future<void> clearNew(String feedUrl) =>
      (update(episodes)..where((e) => e.feedUrl.equals(feedUrl) & e.isNew))
          .write(const EpisodesCompanion(isNew: Value(false)));

  /// After a first subscription: only the latest episode stays in the inbox.
  Future<void> keepLatestNew(String feedUrl) => transaction(() async {
    final latest =
        await (select(episodes)
              ..where((e) => e.feedUrl.equals(feedUrl))
              ..orderBy([(e) => OrderingTerm.desc(e.published)])
              ..limit(1))
            .getSingleOrNull();
    await (update(episodes)..where(
          (e) =>
              e.feedUrl.equals(feedUrl) &
              (latest == null
                  ? const Constant(true)
                  : e.guid.equals(latest.guid).not()),
        ))
        .write(const EpisodesCompanion(isNew: Value(false)));
  });

  JoinedSelectStatement<HasResultSet, dynamic> _withPodcast(
    SimpleSelectStatement<$EpisodesTable, EpisodeRow> q,
  ) => q.join([
    innerJoin(podcasts, podcasts.feedUrl.equalsExp(episodes.feedUrl)),
  ]);

  EpisodeItem _item(TypedResult r) {
    final p = r.readTable(podcasts);
    return EpisodeItem(r.readTable(episodes), p.title, p.artworkUrl);
  }

  /// The "New" inbox, newest first.
  Stream<List<EpisodeItem>> watchNew() => _withPodcast(
    select(episodes)
      ..where((e) => e.isNew)
      ..orderBy([(e) => OrderingTerm.desc(e.published)]),
  ).watch().map((rows) => rows.map(_item).toList());

  /// Downloaded episodes, newest first.
  Future<List<EpisodeItem>> downloaded() => _downloadedQuery().map(_item).get();

  Stream<List<EpisodeItem>> watchDownloaded() =>
      _downloadedQuery().watch().map((rows) => rows.map(_item).toList());

  JoinedSelectStatement<HasResultSet, dynamic> _downloadedQuery() =>
      _withPodcast(
        select(episodes)
          ..where((e) => e.localPath.isNotNull())
          ..orderBy([(e) => OrderingTerm.desc(e.published)]),
      );

  // ---- per-podcast settings -----------------------------------------------

  Stream<PodcastPrefs> watchPrefs(String feedUrl) => (select(
    podcastSettings,
  )..where((p) => p.feedUrl.equals(feedUrl))).watchSingleOrNull().map(_prefs);

  Future<PodcastPrefs> prefs(String feedUrl) async => _prefs(
    await (select(
      podcastSettings,
    )..where((p) => p.feedUrl.equals(feedUrl))).getSingleOrNull(),
  );

  /// Feeds with any override, for list badges.
  Stream<Map<String, PodcastPrefs>> watchAllPrefs() =>
      select(podcastSettings)
          .watch()
          .map((rows) => {for (final r in rows) r.feedUrl: _prefs(r)});

  Future<void> setPrefs(String feedUrl, PodcastPrefs p) async {
    if (p.isEmpty) {
      await (delete(
        podcastSettings,
      )..where((r) => r.feedUrl.equals(feedUrl))).go();
      return;
    }
    await into(podcastSettings).insertOnConflictUpdate(
      PodcastSettingsCompanion.insert(
        feedUrl: feedUrl,
        autoDownload: Value(p.autoDownload),
        keepDownloads: Value(p.keepDownloads),
        newEpisodes: Value(p.newEpisodes?.name),
        speed: Value(p.speed),
        normalizeVolume: Value(p.normalizeVolume),
        skipModes: Value(
          p.skipModes.isEmpty
              ? null
              : p.skipModes.entries
                    .map((e) => '${e.key.name}=${e.value.name}')
                    .join(','),
        ),
      ),
    );
  }

  static PodcastPrefs _prefs(PodcastSettingsRow? r) {
    if (r == null) return PodcastPrefs.none;
    final skip = <m.SegmentCategory, m.SkipMode>{};
    for (final pair in (r.skipModes ?? '').split(',')) {
      final [c, v] = [...pair.split('='), '', ''].take(2).toList();
      final cat = m.SegmentCategory.values
          .where((x) => x.name == c)
          .firstOrNull;
      final mode = m.SkipMode.values.where((x) => x.name == v).firstOrNull;
      if (cat != null && mode != null) skip[cat] = mode;
    }
    return PodcastPrefs(
      autoDownload: r.autoDownload,
      keepDownloads: r.keepDownloads,
      newEpisodes: NewEpisodeAction.parse(r.newEpisodes),
      speed: r.speed,
      normalizeVolume: r.normalizeVolume,
      skipModes: skip,
    );
  }

  // ---- auto-download --------------------------------------------------------

  /// The [limit] newest unplayed episodes of a podcast.
  Future<List<EpisodeRow>> newestUnplayed(String feedUrl, int limit) =>
      (select(episodes)
            ..where((e) => e.feedUrl.equals(feedUrl) & e.played.not())
            ..orderBy([(e) => OrderingTerm.desc(e.published)])
            ..limit(limit))
          .get();

  Future<Set<String>> guidsOf(String feedUrl) async {
    final q = selectOnly(episodes)
      ..addColumns([episodes.guid])
      ..where(episodes.feedUrl.equals(feedUrl));
    return {for (final r in await q.get()) r.read(episodes.guid)!};
  }

  // ---- sync -----------------------------------------------------------------

  Future<void> recordSyncAction(SyncActionsCompanion a) =>
      into(syncActions).insert(a);

  /// Pending actions with their episode's audio URL, oldest first.
  Future<List<(SyncActionRow, String)>> pendingSyncActions() async {
    final q = select(syncActions).join([
      innerJoin(
        episodes,
        episodes.feedUrl.equalsExp(syncActions.feedUrl) &
            episodes.guid.equalsExp(syncActions.guid),
      ),
    ])..orderBy([OrderingTerm.asc(syncActions.id)]);
    return [
      for (final r in await q.get())
        (r.readTable(syncActions), r.readTable(episodes).audioUrl),
    ];
  }

  /// Drops uploaded actions (and any whose episode is gone).
  Future<void> clearSyncActions(int upToId) => (delete(
    syncActions,
  )..where((a) => a.id.isSmallerOrEqualValue(upToId))).go();

  /// Every episode's key by audio URL and by guid, per feed (for matching the
  /// server's actions).
  Future<EpisodeIndex> episodeIndex() async {
    final q = selectOnly(episodes)
      ..addColumns([episodes.feedUrl, episodes.guid, episodes.audioUrl]);
    final byUrl = <String, (String, String)>{};
    final byGuid = <(String, String), (String, String)>{};
    for (final r in await q.get()) {
      final k = (r.read(episodes.feedUrl)!, r.read(episodes.guid)!);
      byUrl[r.read(episodes.audioUrl)!] = k;
      byGuid[(k.$1, k.$2)] = k;
    }
    return EpisodeIndex(byUrl, byGuid);
  }

  /// A position or played state from another device.
  Future<void> applyRemoteState(
    (String, String) key, {
    required bool played,
    required int positionMs,
  }) => _updateEpisode(
    key.$1,
    key.$2,
    EpisodesCompanion(
      played: Value(played),
      positionMs: Value(played ? 0 : positionMs),
      isNew: played ? const Value(false) : const Value.absent(),
    ),
  );

  // ---- queue --------------------------------------------------------------

  /// The queue in play order.
  Stream<List<EpisodeItem>> watchQueue() {
    final q = select(queueEntries).join([
      innerJoin(
        episodes,
        episodes.feedUrl.equalsExp(queueEntries.feedUrl) &
            episodes.guid.equalsExp(queueEntries.guid),
      ),
      innerJoin(podcasts, podcasts.feedUrl.equalsExp(episodes.feedUrl)),
    ])..orderBy([OrderingTerm.asc(queueEntries.position)]);
    return q.watch().map((rows) => rows.map(_item).toList());
  }

  Future<List<(String, String)>> queueKeys() async {
    final rows = await (select(
      queueEntries,
    )..orderBy([(q) => OrderingTerm.asc(q.position)])).get();
    return [for (final r in rows) (r.feedUrl, r.guid)];
  }

  /// Adds episodes to the end of the queue, or to its front when [next]
  /// (in the given order either way). Queued episodes leave the inbox; ones
  /// already queued move.
  /// Adds [keys] to the end of the queue, or with [next] to the front: right
  /// after [after] (the episode playing), if that's queued.
  Future<void> enqueue(
    Iterable<(String, String)> keys, {
    bool next = false,
    (String, String)? after,
  }) => transaction(() async {
    final add = keys.toList();
    if (add.isEmpty) return;
    final current = (await queueKeys()).where((k) => !add.contains(k)).toList();
    final at = next ? (after == null ? 0 : current.indexOf(after) + 1) : -1;
    await _writeQueue(
      at < 0
          ? [...current, ...add]
          : [...current.take(at), ...add, ...current.skip(at)],
    );
    await setNew(add, false);
  });

  Future<void> dequeue(Iterable<(String, String)> keys) =>
      transaction(() async {
        final drop = keys.toSet();
        await _writeQueue(
          (await queueKeys()).where((k) => !drop.contains(k)).toList(),
        );
      });

  /// Replaces the queue's order (e.g. after a drag).
  Future<void> reorderQueue(List<(String, String)> order) =>
      transaction(() => _writeQueue(order));

  Future<void> clearQueue() => delete(queueEntries).go();

  Future<void> _writeQueue(List<(String, String)> order) async {
    await delete(queueEntries).go();
    await batch((b) {
      for (final (i, (feed, guid)) in order.indexed) {
        b.insert(
          queueEntries,
          QueueEntriesCompanion.insert(feedUrl: feed, guid: guid, position: i),
        );
      }
    });
  }

  // ---- segments -----------------------------------------------------------

  Future<List<m.SkipSegment>> segmentsFor(String feedUrl, String guid) async {
    final rows =
        await (select(segments)
              ..where((s) => s.feedUrl.equals(feedUrl) & s.guid.equals(guid))
              ..orderBy([(s) => OrderingTerm.asc(s.startMs)]))
            .get();
    return rows.map(_segment).toList();
  }

  Stream<List<m.SkipSegment>> watchSegments(String feedUrl, String guid) =>
      (select(segments)
            ..where((s) => s.feedUrl.equals(feedUrl) & s.guid.equals(guid))
            ..orderBy([(s) => OrderingTerm.asc(s.startMs)]))
          .watch()
          .map((rows) => rows.map(_segment).toList());

  /// Replaces all segments of one [source] for an episode.
  Future<void> replaceSegments(
    String feedUrl,
    String guid,
    m.SegmentSource source,
    List<m.SkipSegment> segs,
  ) => transaction(() async {
    await (delete(segments)..where(
          (s) =>
              s.feedUrl.equals(feedUrl) &
              s.guid.equals(guid) &
              s.source.equalsValue(source),
        ))
        .go();
    await batch((b) {
      for (final s in segs) {
        b.insert(
          segments,
          SegmentsCompanion.insert(
            feedUrl: feedUrl,
            guid: guid,
            startMs: s.start.inMilliseconds,
            endMs: s.end.inMilliseconds,
            category: s.category,
            source: s.source,
          ),
        );
      }
    });
  });

  // ---- ad marks -----------------------------------------------------------

  /// Stores [marks] (in order) and returns their ids.
  Future<List<int>> addMarks(
    List<AdMark> marks, {
    String podcastTitle = '',
    String episodeTitle = '',
    String audioUrl = '',
  }) => transaction(() async {
    final now = DateTime.now();
    return [
      for (final mk in marks)
        await into(adMarks).insert(
          AdMarksCompanion.insert(
            feedUrl: mk.feedUrl,
            guid: mk.guid,
            startMs: mk.start.inMilliseconds,
            endMs: mk.end.inMilliseconds,
            label: mk.label,
            fileDurationMs: Value(mk.fileDuration?.inMilliseconds),
            modelId: Value(mk.modelId),
            podcastTitle: Value(podcastTitle),
            episodeTitle: Value(episodeTitle),
            audioUrl: Value(audioUrl),
            created: mk.created ?? now,
          ),
        ),
    ];
  });

  Future<void> deleteMarks(Iterable<int> ids) =>
      (delete(adMarks)..where((r) => r.id.isIn(ids))).go();

  /// An episode's marks, oldest first.
  Future<List<AdMark>> marksFor(String feedUrl, String guid) async =>
      (await (select(adMarks)
                ..where((r) => r.feedUrl.equals(feedUrl) & r.guid.equals(guid))
                ..orderBy([(r) => OrderingTerm.asc(r.id)]))
              .get())
          .map(_mark)
          .toList();

  /// Every mark, by episode then age, with what the export needs.
  Future<List<AdMarkRow>> allMarkRows() =>
      (select(adMarks)..orderBy([
            (r) => OrderingTerm.asc(r.feedUrl),
            (r) => OrderingTerm.asc(r.guid),
            (r) => OrderingTerm.asc(r.id),
          ]))
          .get();

  /// How many marks there are, and in how many episodes.
  Stream<(int, int)> watchMarkCount() {
    final n = adMarks.id.count();
    final eps = const CustomExpression<int>(
      "COUNT(DISTINCT feed_url || char(10) || guid)",
    );
    return (selectOnly(adMarks)..addColumns([n, eps])).watchSingle().map(
      (r) => (r.read(n) ?? 0, r.read(eps) ?? 0),
    );
  }

  Future<void> deleteAllMarks() => delete(adMarks).go();

  // ---- settings -----------------------------------------------------------

  Future<String?> setting(String key) async => (await (select(
    settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setSetting(String key, String value) => into(settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  // ---- mapping ------------------------------------------------------------

  static m.Podcast _podcast(PodcastRow r) => m.Podcast(
    feedUrl: r.feedUrl,
    title: r.title,
    author: r.author,
    description: r.description,
    artworkUrl: r.artworkUrl,
  );

  static AdMark _mark(AdMarkRow r) => r.toMark();

  static m.SkipSegment _segment(SegmentRow r) => m.SkipSegment(
    start: Duration(milliseconds: r.startMs),
    end: Duration(milliseconds: r.endMs),
    category: r.category,
    source: r.source,
  );
}

extension AdMarkRowX on AdMarkRow {
  AdMark toMark() => AdMark(
    id: id,
    feedUrl: feedUrl,
    guid: guid,
    start: Duration(milliseconds: startMs),
    end: Duration(milliseconds: endMs),
    label: label,
    fileDuration: fileDurationMs == null
        ? null
        : Duration(milliseconds: fileDurationMs!),
    modelId: modelId,
    created: created,
  );
}

extension EpisodeRowX on EpisodeRow {
  m.Episode toEpisode() => m.Episode(
    guid: guid,
    feedUrl: feedUrl,
    title: title,
    audioUrl: audioUrl,
    published: published,
    duration: durationMs == null ? null : Duration(milliseconds: durationMs!),
    description: description,
    artworkUrl: artworkUrl,
    chaptersUrl: chaptersUrl,
    localPath: localPath,
  );
}

/// [EpisodeRow.analysisError] when the listener stopped ad detection: not an
/// error, and not retried on its own.
const analysisStopped = 'stopped';
