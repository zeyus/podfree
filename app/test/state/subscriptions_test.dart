import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/background/background_refresh.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/data/repository.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/opml.dart';
import 'package:podfree/domain/podcast_prefs.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/subscriptions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Downloads extends Mock implements DownloadService {}

class _Ep extends Fake implements Episode {}

const feed = 'https://feed.example/rss';

String rss(List<int> days) =>
    '''<?xml version="1.0"?>
<rss version="2.0"><channel><title>Show</title>
${[
      for (final d in days) '<item><title>E$d</title><guid>g$d</guid>'
            '<pubDate>${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][(d + 3) % 7]}, '
            '${d.toString().padLeft(2, '0')} Jan 2026 07:00:00 +0000</pubDate>'
            '<enclosure url="https://cdn/$d.mp3" type="audio/mpeg"/></item>',
    ].join('\n')}
</channel></rss>''';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => registerFallbackValue(_Ep()));
  late AppDatabase db;
  late AppSettings settings;
  late _Downloads downloads;
  late Subscriptions subs;
  late PodcastRepository repo;
  var days = [1, 2, 3];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    settings = await AppSettings.load(testing: true);
    downloads = _Downloads();
    when(() => downloads.download(any(), wifiOnly: any(named: 'wifiOnly')))
        .thenAnswer((_) async {});
    when(() => downloads.delete(any())).thenAnswer((_) async {});
    days = [1, 2, 3];
    final client = MockClient((_) async => http.Response(rss(days), 200));
    repo = PodcastRepository(db: db, client: client);
    subs = Subscriptions(
      db: db,
      repo: repo,
      downloads: downloads,
      settings: settings,
    );
  });
  tearDown(() async {
    settings.dispose();
    await db.close();
  });

  Future<List<String>> inbox() async => [
    for (final i in await db.watchNew().first) i.row.guid,
  ];
  Future<List<String>> queue() async => [
    for (final (_, g) in await db.queueKeys()) g,
  ];

  test('following puts only the latest episode in New', () async {
    await subs.follow(feed);
    expect(await inbox(), ['g3']);
    verifyNever(
      () => downloads.download(any(), wifiOnly: any(named: 'wifiOnly')),
    );
  });

  test('new episodes follow the default, or the podcast\'s own rule', () async {
    await subs.follow(feed);
    await settings.setNewEpisodes(NewEpisodeAction.queueEnd);
    days = [1, 2, 3, 4];
    await subs.refresh(feed);
    expect(await queue(), ['g4']);
    expect(await inbox(), ['g3']); // queued episodes leave New

    await db.setPrefs(
      feed,
      const PodcastPrefs(newEpisodes: NewEpisodeAction.none),
    );
    days = [1, 2, 3, 4, 5];
    await subs.refresh(feed);
    expect(await queue(), ['g4']);
    expect(await inbox(), ['g3']);
  });

  test('auto-download (per podcast) keeps N unplayed downloaded', () async {
    await db.setPrefs(
      feed,
      const PodcastPrefs(autoDownload: true, keepDownloads: 2),
    );
    await settings.setWifiOnly(false);
    await subs.follow(feed);
    final got = verify(() => downloads.download(captureAny(), wifiOnly: false))
        .captured
        .cast<Episode>();
    expect(got.map((e) => e.guid), unorderedEquals(['g3', 'g2']));
  });

  test(
    'auto-download off by default; the global default turns it on',
    () async {
      await subs.follow(feed);
      verifyNever(
        () => downloads.download(any(), wifiOnly: any(named: 'wifiOnly')),
      );
      await settings.setAutoDownload(true);
      days = [1, 2, 3, 4];
      await subs.refresh(feed);
      final got = verify(() => downloads.download(captureAny(), wifiOnly: true))
          .captured
          .cast<Episode>();
      expect(got.map((e) => e.guid), unorderedEquals(['g4', 'g3', 'g2']));
    },
  );

  test('just follow: new episodes go nowhere, whatever the defaults', () async {
    await settings.setAutoDownload(true);
    await settings.setNewEpisodes(NewEpisodeAction.queueEnd);
    await subs.follow(feed);
    clearInteractions(downloads);
    await db.setNew([(feed, 'g2')], true);
    // As the toggle does: set the prefs, clear New.
    final prefs = (await db.prefs(feed)).withJustFollow(true, settings);
    await db.setPrefs(feed, prefs);
    await db.clearNew(feed);
    expect(EffectivePrefs(settings, prefs).justFollow, isTrue);
    expect(await inbox(), isEmpty);
    days = [1, 2, 3, 4];
    await subs.refresh(feed);
    expect(await inbox(), isEmpty);
    // g3 was queued when followed (the default then); g4 isn't.
    expect(await queue(), ['g3']);
    verifyNever(
      () => downloads.download(any(), wifiOnly: any(named: 'wifiOnly')),
    );
    // Off again: back to the defaults.
    final off = prefs.withJustFollow(false, settings);
    expect(off.isEmpty, isTrue);
    expect(EffectivePrefs(settings, off).justFollow, isFalse);
  });

  test('just follow off, when the defaults are "nowhere" too', () async {
    await settings.setNewEpisodes(NewEpisodeAction.none);
    const empty = PodcastPrefs.none;
    expect(EffectivePrefs(settings, empty).justFollow, isTrue);
    final off = empty.withJustFollow(false, settings);
    expect(off.newEpisodes, NewEpisodeAction.inbox);
    expect(EffectivePrefs(settings, off).justFollow, isFalse);
  });

  test('background pass: due feeds only, with the podcast rules', () async {
    await settings.setRefreshInterval(const Duration(hours: 1));
    await settings.setAutoDownload(true);
    await subs.follow(feed);
    clearInteractions(downloads);
    days = [1, 2, 3, 4];
    Future<void> pass() => refreshInBackground(
      db: db,
      settings: settings,
      repo: repo,
      downloads: downloads,
    );
    await pass(); // refreshed just now: not due
    expect(await inbox(), ['g3']);
    // An hour later.
    await (db.update(db.podcasts)).write(
      PodcastsCompanion(
        refreshedAt: Value(DateTime.now().subtract(const Duration(hours: 1))),
      ),
    );
    await pass();
    expect(await inbox(), ['g4', 'g3']);
    verify(() => downloads.download(captureAny(), wifiOnly: true))
        .called(greaterThan(0));
    // Off: nothing at all.
    await settings.setRefreshInterval(Duration.zero);
    days = [1, 2, 3, 4, 5];
    await (db.update(db.podcasts))
        .write(const PodcastsCompanion(refreshedAt: Value(null)));
    await pass();
    expect(await inbox(), ['g4', 'g3']);
  });

  test('a podcast can opt out of the global auto-download', () async {
    await settings.setAutoDownload(true);
    await db.setPrefs(feed, const PodcastPrefs(autoDownload: false));
    await subs.follow(feed);
    verifyNever(
      () => downloads.download(any(), wifiOnly: any(named: 'wifiOnly')),
    );
  });

  test('unfollowing deletes the downloads too', () async {
    await subs.follow(feed);
    await db.setLocalPath(feed, 'g2', '/tmp/g2.mp3');
    await subs.unfollow(feed);
    final deleted = verify(() => downloads.delete(captureAny())).captured;
    expect(deleted.cast<Episode>().single.guid, 'g2');
    expect(await db.podcast(feed), isNull);
  });

  test('prefs round-trip; empty prefs remove the row', () async {
    await subs.follow(feed);
    const p = PodcastPrefs(
      autoDownload: true,
      keepDownloads: 5,
      newEpisodes: NewEpisodeAction.queueNext,
      speed: 1.3,
      skipModes: {SegmentCategory.selfpromo: SkipMode.off},
    );
    await db.setPrefs(feed, p);
    expect(await db.prefs(feed), p);
    final e = EffectivePrefs(settings, await db.prefs(feed));
    expect(e.skipMode(SegmentCategory.selfpromo), SkipMode.off);
    expect(e.skipMode(SegmentCategory.sponsor), SkipMode.auto); // default
    await db.setPrefs(feed, p.withSkipMode(SegmentCategory.selfpromo, null));
    expect((await db.prefs(feed)).skipModes, isEmpty);
    await db.setPrefs(feed, PodcastPrefs.none);
    expect(await db.watchAllPrefs().first, isEmpty);
  });

  test('OPML import follows new feeds quietly and reports failures', () async {
    final client = MockClient((req) async {
      if (req.url.host == 'broken.example') return http.Response('', 404);
      return http.Response(rss([1, 2]), 200);
    });
    subs = Subscriptions(
      db: db,
      repo: PodcastRepository(db: db, client: client),
      downloads: downloads,
      settings: settings,
    );
    await subs.follow(feed); // already followed
    await db.setNew([(feed, 'g2')], false);
    final progress = <(int, int)>[];
    final r = await subs.importOpml(
      buildOpml(const [
        OpmlFeed(feed),
        OpmlFeed('https://other.example/rss', title: 'Other'),
        OpmlFeed('https://broken.example/rss', title: 'Broken'),
      ]),
      onProgress: (d, t) => progress.add((d, t)),
    );
    expect((r.found, r.added), (3, 1));
    expect(r.failed.single.$1.title, 'Broken');
    expect(progress.first, (0, 2));
    expect(progress.last, (2, 2));
    expect(await db.podcast('https://other.example/rss'), isNotNull);
    expect(await inbox(), isEmpty); // imports don't fill New

    final back = parseOpml(await subs.exportOpml());
    expect(
      back.map((f) => f.url),
      unorderedEquals([feed, 'https://other.example/rss']),
    );
  });
}
