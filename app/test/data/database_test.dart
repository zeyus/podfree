import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/marks_export.dart';
import 'package:podfree/domain/ad_marks.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/podcast_prefs.dart';

SkipSegment seg(int a, int b, SegmentSource src) => SkipSegment(
  start: Duration(seconds: a),
  end: Duration(seconds: b),
  category: SegmentCategory.sponsor,
  source: src,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  const feed = 'https://feed.example/rss';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.upsertPodcast(
      const Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
    );
  });
  tearDown(() => db.close());

  Episode ep(String guid, String title) => Episode(
    guid: guid,
    feedUrl: feed,
    title: title,
    audioUrl: 'https://cdn/$guid.mp3',
  );

  test(
    'ad marks: stored in order, counted, exported, kept after unsubscribing',
    () async {
      await db.upsertEpisodes([ep('1', 'One')]);
      await db.replaceSegments(feed, '1', SegmentSource.model, [
        seg(10, 70, SegmentSource.model),
      ]);
      AdMark mk(int a, int b, MarkLabel l) => AdMark(
        feedUrl: feed,
        guid: '1',
        start: Duration(seconds: a),
        end: Duration(seconds: b),
        label: l,
        fileDuration: const Duration(minutes: 60),
        modelId: 'abc',
      );
      final counts = <(int, int)>[];
      final sub = db.watchMarkCount().listen(counts.add);
      final ids = await db.addMarks(
        [mk(10, 70, MarkLabel.notAd), mk(12, 60, MarkLabel.ad)],
        podcastTitle: 'Show',
        episodeTitle: 'One',
        audioUrl: 'https://cdn/1.mp3',
      );
      await db.addMarks([
        AdMark(
          feedUrl: feed,
          guid: '2',
          start: Duration.zero,
          end: const Duration(seconds: 30),
          label: MarkLabel.ad,
        ),
      ]);
      expect(ids, hasLength(2));
      final marks = await db.marksFor(feed, '1');
      expect([for (final m in marks) m.label], [MarkLabel.notAd, MarkLabel.ad]);
      expect(marks.first.fileDuration, const Duration(minutes: 60));
      await pumpEventQueue();
      expect(counts.last, (3, 2));

      final json =
          jsonDecode(await exportMarksJson(db, appModel: 'abc')) as Map;
      expect(json['format'], 'podfree-marks');
      final eps = json['episodes'] as List;
      expect(eps, hasLength(2));
      final one = eps.firstWhere((e) => (e as Map)['guid'] == '1') as Map;
      expect(one['title'], 'One');
      expect(one['audio_url'], 'https://cdn/1.mp3');
      expect(one['model_segments'], [
        {'start': 10.0, 'end': 70.0, 'category': 'sponsor'},
      ]);
      expect(
        [for (final m in one['marks'] as List) (m as Map)['label']],
        ['not_ad', 'ad'],
      );
      expect((one['marks'] as List).first['file_duration'], 3600.0);

      // Unsubscribing deletes the episodes, not the marks.
      await db.deletePodcast(feed);
      final again = jsonDecode(await exportMarksJson(db)) as Map;
      final kept = (again['episodes'] as List).firstWhere(
        (e) => (e as Map)['guid'] == '1',
      ) as Map;
      expect(kept['title'], 'One');
      expect(kept['audio_url'], 'https://cdn/1.mp3');

      await db.deleteMarks(ids);
      expect(await db.marksFor(feed, '1'), isEmpty);
      await sub.cancel();
    },
  );

  test('downloads analysed before loudness was measured are redone', () async {
    await db.upsertEpisodes([ep('a', 'A'), ep('b', 'B'), ep('c', 'C')]);
    for (final g in ['a', 'b', 'c']) {
      await db.setLocalPath(feed, g, '/x/$g.mp3');
    }
    await db.saveAnalysis(feed, 'a', modelId: 'm'); // before v7: no loudness
    await db.saveAnalysis(feed, 'b', modelId: 'm', loudness: -20);
    final todo = await db.episodesToAnalyze('m');
    expect(todo.map((e) => e.guid), unorderedEquals(['a', 'c']));
    expect(await db.feedLoudness(feed), -20);
  });

  test('a new app version retries failures, not stops', () async {
    await db.upsertEpisodes([ep('a', 'A'), ep('b', 'B'), ep('c', 'C')]);
    for (final g in ['a', 'b', 'c']) {
      await db.setLocalPath(feed, g, '/x/$g.mp3');
    }
    await db.saveAnalysis(feed, 'a', modelId: null, error: 'unrecognised');
    await db.setAnalysisError(feed, 'b', analysisStopped);
    expect((await db.episodesToAnalyze('m')).map((e) => e.guid), ['c']);
    expect(await db.clearAnalysisFailures(), 1);
    expect(
      (await db.episodesToAnalyze('m')).map((e) => e.guid),
      unorderedEquals(['a', 'c']),
    );
    expect((await db.episode(feed, 'b'))!.analysisError, analysisStopped);
  });

  test('podcast information counts episodes and downloads', () async {
    await db.upsertEpisodes([ep('a', 'A'), ep('b', 'B')]);
    await db.setLocalPath(feed, 'a', '/x/a.mp3');
    expect(await db.episodeCounts(feed), (2, 1));
    expect((await db.podcastRow(feed))!.title, 'Show');
  });

  test('feed refresh keeps local state', () async {
    await db.upsertEpisodes([ep('1', 'One')]);
    await db.setLocalPath(feed, '1', '/tmp/1.mp3');
    await db.savePosition(feed, '1', const Duration(minutes: 5));

    await db.upsertPodcast(
      const Podcast(feedUrl: feed, title: 'Show (renamed)', author: 'Host'),
    );
    await db.upsertEpisodes([ep('1', 'One (edited)'), ep('2', 'Two')]);

    final p = await db.podcast(feed);
    expect(p!.title, 'Show (renamed)');
    final one = (await db.episode(feed, '1'))!;
    expect(one.title, 'One (edited)');
    expect(one.localPath, '/tmp/1.mp3');
    expect(one.positionMs, 300000);
    expect((await db.watchEpisodes(feed).first).length, 2);
  });

  test('segments are replaced per source', () async {
    await db.upsertEpisodes([ep('1', 'One')]);
    await db.replaceSegments(feed, '1', SegmentSource.user, [
      seg(10, 20, SegmentSource.user),
    ]);
    await db.replaceSegments(feed, '1', SegmentSource.model, [
      seg(100, 130, SegmentSource.model),
    ]);
    await db.replaceSegments(feed, '1', SegmentSource.user, [
      seg(30, 40, SegmentSource.user),
    ]);
    final segs = await db.segmentsFor(feed, '1');
    expect(segs.map((s) => (s.start.inSeconds, s.source)), [
      (30, SegmentSource.user),
      (100, SegmentSource.model),
    ]);
  });

  test('unfollowing removes episodes and segments', () async {
    await db.upsertEpisodes([ep('1', 'One')]);
    await db.replaceSegments(feed, '1', SegmentSource.model, [
      seg(1, 9, SegmentSource.model),
    ]);
    await db.deletePodcast(feed);
    expect(await db.episode(feed, '1'), isNull);
    expect(await db.segmentsFor(feed, '1'), isEmpty);
  });

  test('settings round-trip', () async {
    expect(await db.setting('skip.sponsor'), isNull);
    await db.setSetting('skip.sponsor', 'manual');
    await db.setSetting('skip.sponsor', 'off');
    expect(await db.setting('skip.sponsor'), 'off');
  });

  test(
    'upgrading from version 2 drops SponsorBlock data and keeps the rest',
    () async {
      await db.close();
      // The version 2 schema, with a SponsorBlock-linked show.
      final old = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw
              ..execute('''CREATE TABLE podcasts (feed_url TEXT NOT NULL,
                title TEXT NOT NULL, author TEXT NOT NULL DEFAULT '',
                description TEXT NOT NULL DEFAULT '', artwork_url TEXT NULL,
                youtube_channel_id TEXT NULL,
                subscribed_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)),
                refreshed_at INTEGER NULL, PRIMARY KEY (feed_url))''')
              ..execute('''CREATE TABLE episodes (feed_url TEXT NOT NULL
                REFERENCES podcasts (feed_url) ON DELETE CASCADE,
                guid TEXT NOT NULL, title TEXT NOT NULL, audio_url TEXT NOT NULL,
                published INTEGER NULL, duration_ms INTEGER NULL,
                description TEXT NOT NULL DEFAULT '', artwork_url TEXT NULL,
                local_path TEXT NULL, position_ms INTEGER NOT NULL DEFAULT 0,
                played INTEGER NOT NULL DEFAULT 0 CHECK (played IN (0, 1)),
                youtube_video_id TEXT NULL, sb_status INTEGER NOT NULL DEFAULT 0,
                sb_video_duration_ms INTEGER NULL, analyzed_model TEXT NULL,
                analysis_error TEXT NULL, PRIMARY KEY (feed_url, guid))''')
              ..execute('''CREATE TABLE segments (
                id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                feed_url TEXT NOT NULL, guid TEXT NOT NULL,
                start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL,
                category TEXT NOT NULL, source TEXT NOT NULL)''')
              ..execute('''CREATE TABLE settings (key TEXT NOT NULL,
                value TEXT NOT NULL, PRIMARY KEY (key))''')
              ..execute(
                '''INSERT INTO podcasts (feed_url, title, youtube_channel_id)
                VALUES ('$feed', 'Show', 'UCxxxxxxxxxxxxxxxxxxxxxx')''',
              )
              ..execute(
                '''INSERT INTO episodes (feed_url, guid, title, audio_url,
                position_ms, youtube_video_id, sb_status, sb_video_duration_ms)
                VALUES ('$feed', '1', 'One', 'https://cdn/1.mp3', 5000,
                'abc123def45', 2, 3600000)''',
              )
              ..execute(
                '''INSERT INTO segments (feed_url, guid, start_ms, end_ms,
                category, source) VALUES
                ('$feed', '1', 10000, 20000, 'sponsor', 'sponsorBlock'),
                ('$feed', '1', 50000, 80000, 'sponsor', 'model'),
                ('$feed', '1', 90000, 99000, 'interaction', 'sponsorBlock')''',
              )
              ..userVersion = 2;
          },
        ),
      );
      final p = (await old.podcast(feed))!;
      expect(p.title, 'Show');
      final one = (await old.episode(feed, '1'))!;
      expect(one.positionMs, 5000);
      final segs = await old.segmentsFor(feed, '1');
      expect(segs.map((s) => (s.start.inSeconds, s.source)), [
        (50, SegmentSource.model),
      ]);
      final cols = await old
          .customSelect("SELECT name FROM pragma_table_info('episodes')")
          .map((r) => r.read<String>('name'))
          .get();
      expect(cols, isNot(contains('sb_status')));
      // Version 4: inbox flag (old episodes aren't "new") and an empty queue.
      expect(one.isNew, isFalse);
      expect(await old.queueKeys(), isEmpty);
      final indexes = await old
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .map((r) => r.read<String>('name'))
          .get();
      expect(
        indexes,
        containsAll([
          'episodes_new',
          'episodes_feed_published',
          'segments_episode',
        ]),
      );
      // Version 5: per-podcast settings, empty.
      expect(await old.prefs(feed), PodcastPrefs.none);
      await old.close();
      db = AppDatabase(NativeDatabase.memory()); // for tearDown
    },
  );

  group('inbox', () {
    test('only episodes not seen before arrive as new', () async {
      await db.upsertEpisodes([ep('1', 'One')]);
      await db.setNew([(feed, '1')], false);
      await db.upsertEpisodes([ep('1', 'One'), ep('2', 'Two')]);
      final rows = await db.watchNew().first;
      expect(rows.map((i) => i.row.guid), ['2']);
      expect(rows.single.podcastTitle, 'Show');
    });

    test('a first subscription keeps only the latest episode new', () async {
      await db.upsertEpisodes([
        for (var i = 1; i <= 5; i++)
          Episode(
            guid: '$i',
            feedUrl: feed,
            title: 'E$i',
            audioUrl: 'https://cdn/$i.mp3',
            published: DateTime(2026, 1, i),
          ),
      ]);
      await db.keepLatestNew(feed);
      expect((await db.watchNew().first).map((i) => i.row.guid), ['5']);
    });

    test('marking played leaves the inbox and resets the position', () async {
      await db.upsertEpisodes([ep('1', 'One')]);
      await db.savePosition(feed, '1', const Duration(minutes: 3));
      await db.setPlayed([(feed, '1')], true);
      final one = (await db.episode(feed, '1'))!;
      expect((one.played, one.isNew, one.positionMs), (true, false, 0));
    });

    test('bulk updates handle more keys than one SQL expression', () async {
      final eps = [for (var i = 0; i < 450; i++) ep('$i', 'E$i')];
      await db.upsertEpisodes(eps);
      await db.setPlayed([for (final e in eps) (feed, e.guid)], true);
      final rows = await db.watchEpisodes(feed).first;
      expect(rows.where((r) => !r.played), isEmpty);
      expect(await db.watchNew().first, isEmpty);
    });
  });

  group('queue', () {
    setUp(() => db.upsertEpisodes([ep('a', 'A'), ep('b', 'B'), ep('c', 'C')]));
    Future<List<String>> order() async => [
      for (final (_, g) in await db.queueKeys()) g,
    ];

    test('enqueue appends, play next prepends, re-adding moves', () async {
      await db.enqueue([(feed, 'a'), (feed, 'b')]);
      await db.enqueue([(feed, 'c')], next: true);
      expect(await order(), ['c', 'a', 'b']);
      await db.enqueue([(feed, 'c')]);
      expect(await order(), ['a', 'b', 'c']);
      final items = await db.watchQueue().first;
      expect(items.map((i) => i.row.title), ['A', 'B', 'C']);
    });

    test('queued episodes leave the inbox', () async {
      await db.enqueue([(feed, 'a')]);
      expect(
        (await db.watchNew().first).map((i) => i.row.guid),
        unorderedEquals(['b', 'c']),
      );
    });

    test('dequeue, reorder and unfollow', () async {
      await db.enqueue([(feed, 'a'), (feed, 'b'), (feed, 'c')]);
      await db.dequeue([(feed, 'b')]);
      expect(await order(), ['a', 'c']);
      await db.reorderQueue([(feed, 'c'), (feed, 'a')]);
      expect(await order(), ['c', 'a']);
      await db.deletePodcast(feed);
      expect(await order(), isEmpty);
    });
  });
}
