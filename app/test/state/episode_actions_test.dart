import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const feed = 'https://feed.example/rss';
  late AppDatabase db;
  late AppSettings settings;
  late EpisodeActions actions;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    settings = await AppSettings.load(testing: true);
    actions = EpisodeActions(db, DownloadService(db), settings);
    dir = await Directory.systemTemp.createTemp('podfree_actions');
    await db.upsertPodcast(
      const Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
    );
    await db.upsertEpisodes([
      for (final g in ['a', 'b'])
        Episode(guid: g, feedUrl: feed, title: g, audioUrl: 'https://cdn/$g'),
    ]);
    for (final g in ['a', 'b']) {
      final f = File('${dir.path}/$g.mp3')..writeAsBytesSync([1, 2, 3]);
      await db.setLocalPath(feed, g, f.path);
    }
    await db.enqueue([(feed, 'a'), (feed, 'b')]);
  });
  tearDown(() async {
    settings.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });

  test('marking played leaves the queue; downloads stay by default', () async {
    await actions.markPlayed([(feed, 'a')]);
    expect(await db.queueKeys(), [(feed, 'b')]);
    expect((await db.episode(feed, 'a'))!.localPath, isNotNull);
  });

  test(
    'with "delete played", the download goes, unless it is playing',
    () async {
      await settings.setDeletePlayed(true);
      actions.playing = () => (feed, 'b');
      await actions.markPlayed([(feed, 'a'), (feed, 'b')]);
      final a = (await db.episode(feed, 'a'))!;
      final b = (await db.episode(feed, 'b'))!;
      expect(a.localPath, isNull);
      expect(File('${dir.path}/a.mp3').existsSync(), isFalse);
      expect(b.localPath, isNotNull);
      expect(File('${dir.path}/b.mp3').existsSync(), isTrue);
    },
  );

  test('marking unplayed never deletes', () async {
    await settings.setDeletePlayed(true);
    await actions.markPlayed([(feed, 'a')], played: false);
    expect((await db.episode(feed, 'a'))!.localPath, isNotNull);
  });
}
