import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:podfree/data/backup.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/repository.dart';
import 'package:podfree/domain/ad_marks.dart';
import 'package:podfree/domain/list_order.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/podcast_prefs.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const one = 'https://one.example/rss', two = 'https://two.example/rss';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late AppSettings settings;

  Future<(AppDatabase, AppSettings)> fresh() async {
    SharedPreferences.setMockInitialValues({});
    final d = AppDatabase(NativeDatabase.memory());
    final s = await AppSettings.load(testing: true);
    addTearDown(() async {
      s.dispose();
      await d.close();
    });
    return (d, s);
  }

  setUp(() async => (db, settings) = await fresh());

  Map<String, Object?> v1() =>
      jsonDecode(File('test/data/fixtures/backup_v1.json').readAsStringSync())
          as Map<String, Object?>;
  Future<Backup> read(Object? json) =>
      Backup.read(utf8.encode(jsonEncode(json)));
  Future<void> restore(Backup b, {(String, String)? playing}) =>
      b.restoreLibrary(
        db,
        podcasts: true,
        progress: true,
        queue: true,
        marks: true,
        playing: playing,
      );
  Future<EpisodeRow> ep(String feed, String guid) async =>
      (await db.episode(feed, guid))!;

  // Every later version of the app must still pass this: don't edit the file,
  // add one for a new format.
  test('a version 1 backup restores', () async {
    final b = await read(v1());
    expect(b.skipped, isEmpty);
    expect(b.app, '0.6.0');
    expect(b.account!.password, 'secret');
    expect(b.downloaded, [(one, 'a')]);
    expect(b.player, (one, 'a'));
    await restore(b);
    expect(await settings.restoreBackup(b.settings), isEmpty);

    expect((await db.podcastRows()).map((p) => p.title), ['One', 'Two']);
    final prefs = await db.prefs(one);
    expect(
      prefs,
      const PodcastPrefs(
        autoDownload: false,
        keepDownloads: 5,
        newEpisodes: NewEpisodeAction.queueEnd,
        speed: 1.5,
        normalizeVolume: true,
        skipModes: {SegmentCategory.sponsor: SkipMode.manual},
      ),
    );
    final a = await ep(one, 'a');
    expect((a.positionMs, a.played, a.isNew), (600000, false, false));
    expect(a.durationMs, 3600000);
    expect(a.localPath, isNull);
    expect((await ep(one, 'b')).played, isTrue);
    expect((await ep(one, 'c')).isNew, isTrue);
    expect(await db.queueKeys(), [(two, 'a'), (one, 'a')]);
    final marks = await db.allMarkRows();
    expect(marks, hasLength(2));
    expect(marks.last.label, MarkLabel.ad);
    expect(marks.last.created.toUtc(), DateTime.utc(2026, 12, 2));

    expect(settings.appearance.value.mode, ThemeMode.dark);
    expect(settings.speed, 1.25);
    expect(settings.skipForward, const Duration(seconds: 45));
    expect(settings.wifiOnly, isFalse);
    expect(settings.tabs.value.hidden.single.name, 'downloads');
    expect(settings.skipMode(SegmentCategory.selfpromo), SkipMode.off);
  });

  test('what is written restores the same, and writes the same', () async {
    await restore(await read(v1()));
    await settings.restoreBackup((await read(v1())).settings);
    await settings.setPodcastSort(one, EpisodeSort.oldest);
    await settings.setLastEpisode((one, 'a'));
    await db.setLocalPath(one, 'a', '/home/me/secret-place/a.mp3');
    Future<String> write(AppDatabase d, AppSettings s) =>
        Backup.write(d, s, app: '0.6.0', withAccount: true);
    final text = await write(db, settings);
    expect(text, isNot(contains('secret-place')));

    final (db2, settings2) = await fresh();
    final b = await Backup.read(utf8.encode(text));
    expect(b.skipped, isEmpty);
    await b.restoreLibrary(
      db2,
      podcasts: true,
      progress: true,
      queue: true,
      marks: true,
    );
    expect(await settings2.restoreBackup(b.settings), isEmpty);
    await settings2.setPodcastSort(one, EpisodeSort.oldest);
    await settings2.setLastEpisode(b.player);
    await db2.setLocalPath(one, 'a', '/elsewhere');
    Object? content(String s) =>
        (jsonDecode(s) as Map<String, Object?>)..remove('created');
    expect(content(await write(db2, settings2)), content(text));
  });

  test('the account is only in it when asked for', () async {
    await settings.setSyncAccount(
      const SyncAccount('https://sync.example', 'someone', 'hunter2'),
    );
    await settings.setSyncDeviceId('device-1');
    Future<String> write(bool withAccount) =>
        Backup.write(db, settings, app: '1', withAccount: withAccount);
    final without = await write(false);
    for (final s in ['hunter2', 'someone', 'sync.example', 'device-1']) {
      expect(without, isNot(contains(s)));
    }
    final b = await Backup.read(utf8.encode(await write(true)));
    expect(b.account!.username, 'someone');
    expect(b.account!.password, 'hunter2');
    expect(await write(true), isNot(contains('device-1')));
  });

  test('a newer backup: unknown things are left out, and named', () async {
    await settings.setSkipBack(const Duration(seconds: 20));
    final b = await read(
      v1()
        ..['version'] = 7
        ..['hologram'] = {'x': 1}
        ..['settings'] = {
          'playback.speed': 2,
          'playback.skipBackSeconds': 9999, // out of range
          'playback.autoPlayNext': 'sometimes', // another type
          'appearance.themeMode': 'sepia', // an option this doesn't have
          'playback.telepathy': true,
          'telepathy': true,
          'sync.password': 'x',
        },
    );
    expect(b.skipped, ['Unknown section "hologram"']);
    expect(await settings.restoreBackup(b.settings), [
      'playback.skipBackSeconds',
      'playback.autoPlayNext',
      'appearance.themeMode',
      'playback.telepathy',
      'telepathy',
      'sync.password',
    ]);
    expect(settings.speed, 2.0);
    expect(settings.skipBack, const Duration(seconds: 20));
    expect(settings.appearance.value.mode, ThemeMode.system);
    expect(settings.syncAccount, isNull);

    await expectLater(
      read(v1()..['needs'] = 2),
      throwsA(
        isA<BackupException>().having((e) => e.message, '', contains('newer')),
      ),
    );
  });

  test('files that are no backup, or damaged', () async {
    for (final bytes in [
      <int>[],
      [0xff, 0xfe, 0x00],
      utf8.encode('<opml/>'),
      utf8.encode('[]'),
      utf8.encode('{"format":"podfree-marks"}'),
      utf8.encode(jsonEncode(v1())).take(500).toList(),
    ]) {
      await expectLater(Backup.read(bytes), throwsA(isA<BackupException>()));
    }
    final empty = await read({'format': 'podfree-backup'});
    expect(empty.podcasts, isEmpty);
    await restore(empty);
  });

  test('odd values are dropped, the rest is kept', () async {
    final b = await read({
      'format': 'podfree-backup',
      'podcasts': [
        {'feed': 'file:///etc/passwd', 'title': 'no'},
        {'feed': 'javascript:alert(1)'},
        'what',
        {
          'feed': one,
          'title': 3,
          'artwork': 'file:///x.png',
          'settings': {'speed': 99, 'keepDownloads': -1, 'skip': 4},
          'episodes': [
            {'guid': 'f', 'audio': 'file:///etc/passwd'},
            {
              'guid': 'ok',
              'audio': 'https://one.example/ok.mp3',
              'positionMs': -5,
              'durationMs': 1e300,
              'published': 'yesterday',
              'localPath': '/etc/passwd',
            },
          ],
        },
      ],
      'queue': [
        {'feed': one, 'guid': 'ok'},
        {'feed': one, 'guid': 'missing'},
        {'feed': one, 'guid': 'ok'},
      ],
      'marks': [
        {'feed': one, 'guid': 'ok', 'startMs': 9, 'endMs': 3, 'label': 'ad'},
      ],
      'settings': ['no'],
      'account': {'server': 'file:///x', 'username': 'u', 'password': 'p'},
    });
    expect(b.skipped, ['6 unreadable entries']);
    expect(b.account, isNull);
    expect(b.settings, isEmpty);
    await restore(b);
    final p = (await db.podcastRows()).single;
    expect((p.title, p.artworkUrl), (one, null));
    expect((await db.prefs(one)).isEmpty, isTrue);
    final e = await ep(one, 'ok');
    expect((e.positionMs, e.durationMs, e.published), (0, null, null));
    expect(e.localPath, isNull);
    expect(await db.queueKeys(), [(one, 'ok')]);
  });

  test('merging removes nothing and keeps what is further along', () async {
    await db.upsertPodcast(const Podcast(feedUrl: one, title: 'Mine'));
    await db.upsertEpisodes([
      for (final g in ['a', 'b', 'c', 'z'])
        Episode(guid: g, feedUrl: one, title: g, audioUrl: 'https://x/$g'),
    ], markNew: false);
    await db.savePosition(one, 'a', const Duration(minutes: 50));
    await db.savePosition(one, 'b', const Duration(minutes: 5));
    await db.setPlayed([(one, 'c')], true);
    await db.enqueue([(one, 'z'), (one, 'a')]);
    final b = await read(v1());
    await restore(b, playing: (one, 'z'));
    await restore(b, playing: (one, 'z')); // again: no difference

    expect((await db.podcastRows()).map((p) => p.title), ['Mine', 'Two']);
    expect((await ep(one, 'a')).positionMs, 50 * 60000);
    expect((await ep(one, 'b')).played, isTrue);
    final c = await ep(one, 'c');
    expect((c.played, c.isNew), (true, false));
    // What's playing stays first, then the backup's, then the rest.
    expect(await db.queueKeys(), [(one, 'z'), (two, 'a'), (one, 'a')]);
    expect(await db.allMarkRows(), hasLength(2));
  });

  test('podcasts alone come without their history', () async {
    final b = await read(v1());
    await b.restoreLibrary(
      db,
      podcasts: true,
      progress: false,
      queue: false,
      marks: false,
    );
    expect(await db.podcastRows(), hasLength(2));
    expect(await db.guidsOf(one), isEmpty);
    expect(await db.queueKeys(), isEmpty);
    expect(await db.allMarkRows(), isEmpty);
  });

  test('a failure leaves the library as it was', () async {
    final b = await read(v1());
    await db.customStatement('DROP TABLE ad_marks');
    await expectLater(restore(b), throwsA(anything));
    expect(await db.podcastRows(), isEmpty);
    expect(await db.queueKeys(), isEmpty);
  });

  test('the first refresh after restoring brings no "new" episodes', () async {
    await restore(await read(v1()));
    var guids = ['a', 'b', 'c', 'd', 'e'];
    final repo = PodcastRepository(
      db: db,
      client: MockClient(
        (_) async => http.Response(
          '<rss version="2.0"><channel><title>One</title>'
          '${[for (final g in guids) '<item><title>$g</title><guid>$g</guid><enclosure url="https://one.example/$g.mp3" type="audio/mpeg"/></item>'].join()}'
          '</channel></rss>',
          200,
        ),
      ),
    );
    final first = await repo.refresh(one);
    expect(first.restored, isTrue);
    expect(first.newGuids, isEmpty);
    expect(await db.guidsOf(one), guids.toSet());
    expect((await ep(one, 'c')).isNew, isTrue); // as in the backup
    expect((await ep(one, 'd')).isNew, isFalse);
    expect((await ep(one, 'a')).positionMs, 600000);

    guids = [...guids, 'f'];
    expect((await repo.refresh(one)).newGuids, ['f']);
    expect((await ep(one, 'f')).isNew, isTrue);
  });

  test('versions compare by number', () {
    expect(isNewerVersion('0.10.0', '0.9.1'), isTrue);
    expect(isNewerVersion('0.6.0+7', '0.6.0'), isFalse);
    expect(isNewerVersion('', '0.6.0'), isFalse);
    expect(isNewerVersion('1', '0.9'), isTrue);
  });
}
