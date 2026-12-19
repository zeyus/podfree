import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/data/repository.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:podfree/state/subscriptions.dart';
import 'package:podfree/sync/gpodder_client.dart';
import 'package:podfree/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Downloads extends Mock implements DownloadService {}

class _Ep extends Fake implements Episode {}

/// A tiny gpodder.net API v2 server (one user), plus podcast feeds.
class FakeServer {
  var ts = 100;
  final subs = <(int, String, bool)>[]; // (timestamp, url, added)
  final actions = <(int, Map<String, Object?>)>[];
  var password = 'secret';

  /// gpodder.net's model: a device only sees its own subscriptions; the
  /// account's list comes from the simple API, as OPML.
  var perDevice = false;

  /// Answers every API call with a web page (a wrong address).
  var webPage = false;

  Set<String> subsAt(int t) {
    final s = <String>{};
    for (final (at, url, added) in subs) {
      if (at > t) break;
      added ? s.add(url) : s.remove(url);
    }
    return s;
  }

  void serverAdd(String url) => subs.add((++ts, url, true));
  void serverRemove(String url) => subs.add((++ts, url, false));

  static String feedXml(String host) =>
      '''<?xml version="1.0"?>
<rss version="2.0"><channel><title>Show $host</title>
<item><title>E1</title><guid>g1</guid><pubDate>Thu, 01 Jan 2026 07:00:00 +0000</pubDate>
<enclosure url="https://$host/e1.mp3" type="audio/mpeg"/></item>
<item><title>E2</title><guid>g2</guid><pubDate>Fri, 02 Jan 2026 07:00:00 +0000</pubDate>
<enclosure url="https://$host/e2.mp3" type="audio/mpeg"/></item>
</channel></rss>''';

  Future<http.Response> handle(http.Request r) async {
    if (r.url.host != 'sync.example') {
      return http.Response(feedXml(r.url.host), 200);
    }
    final auth = 'Basic ${base64.encode(utf8.encode('me:$password'))}';
    if (r.headers['Authorization'] != auth) return http.Response('', 401);
    final p = r.url.path;
    if (webPage) {
      return http.Response(
        '<!DOCTYPE html><html><body>Login</body></html>',
        200,
      );
    }
    if (p == '/subscriptions/me.json') {
      return http.Response(
        '<?xml version="1.0" encoding="UTF-8"?>\n<opml version="1.0"><body>'
        '${subsAt(ts).map((u) => '<outline type="rss" xmlUrl="$u"/>').join()}'
        '</body></opml>',
        200,
      );
    }
    Object? reply;
    if (p == '/api/2/auth/me/login.json' || p.startsWith('/api/2/devices/')) {
      reply = null;
    } else if (p.startsWith('/api/2/subscriptions/me/')) {
      if (r.method == 'GET') {
        final since = int.parse(r.url.queryParameters['since']!);
        final then = subsAt(since), now = subsAt(ts);
        reply = {
          'add': perDevice ? <String>[] : now.difference(then).toList(),
          'remove': then.difference(now).toList(),
          'timestamp': ts,
        };
      } else {
        final b = jsonDecode(r.body) as Map;
        for (final u in b['add'] as List) {
          serverAdd(u as String);
        }
        for (final u in b['remove'] as List) {
          serverRemove(u as String);
        }
        reply = {'timestamp': ts, 'update_urls': []};
      }
    } else if (p == '/api/2/episodes/me.json') {
      if (r.method == 'GET') {
        final since = int.parse(r.url.queryParameters['since']!);
        final newest = <String, Map<String, Object?>>{};
        for (final (at, a) in actions) {
          if (at > since) newest[a['episode']! as String] = a;
        }
        reply = {'actions': newest.values.toList(), 'timestamp': ts};
      } else {
        for (final a in jsonDecode(r.body) as List) {
          actions.add((++ts, (a as Map).cast<String, Object?>()));
        }
        reply = {'timestamp': ts, 'update_urls': []};
      }
    } else {
      return http.Response('', 404);
    }
    return http.Response(reply == null ? '' : jsonEncode(reply), 200);
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => registerFallbackValue(_Ep()));
  const a = 'https://a.example/rss', b = 'https://b.example/rss';
  late FakeServer server;
  late AppDatabase db;
  late _Downloads downloads;
  late AppSettings settings;
  late Subscriptions subs;
  late SyncService sync;
  late EpisodeActions actions;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = FakeServer();
    db = AppDatabase(NativeDatabase.memory());
    settings = await AppSettings.load(testing: true);
    downloads = _Downloads();
    when(() => downloads.delete(any())).thenAnswer((_) async {});
    final client = MockClient(server.handle);
    subs = Subscriptions(
      db: db,
      repo: PodcastRepository(db: db, client: client),
      downloads: downloads,
      settings: settings,
    );
    final recorder = SyncRecorder(db, settings);
    actions = EpisodeActions(db, downloads, settings)..recorder = recorder;
    sync = SyncService(
      db: db,
      settings: settings,
      subscriptions: subs,
      recorder: recorder,
      client: () => client,
    )..onPlayed = actions.playedAlready;
    await settings.setSyncAccount(
      const SyncAccount('sync.example', 'me', 'secret'),
    );
  });
  tearDown(() async {
    sync.dispose();
    settings.dispose();
    await db.close();
  });

  Future<Set<String>> localFeeds() async => {
    for (final p in await db.podcastRows()) p.feedUrl,
  };

  test('the first sync merges both sides', () async {
    server.serverAdd(a);
    await subs.follow(b);
    await sync.sync();
    expect(await localFeeds(), {a, b});
    expect(server.subsAt(server.ts), {a, b});
    expect(settings.lastSyncError, isEmpty);
    expect(settings.lastSync, isNotNull);
  });

  test('a server that keeps subscriptions per device (OPML list)', () async {
    server
      ..perDevice = true
      ..serverAdd(a)
      ..serverAdd(b);
    final report = await sync.sync();
    expect(await localFeeds(), {a, b});
    expect(report.followed, 2);
    expect(settings.lastSyncSummary, 'followed 2');
    // Merged once only.
    expect(settings.syncMergedAll, isTrue);
  });

  test('a web page instead of the API: a clear error', () async {
    server.webPage = true;
    await expectLater(sync.sync(), throwsA(isA<GpodderException>()));
    expect(settings.lastSyncError, contains('a web page instead of JSON'));
  });

  test('removals go both ways; unrelated feeds stay', () async {
    server
      ..serverAdd(a)
      ..serverAdd(b);
    await sync.sync();
    server.serverRemove(a); // unfollowed on another device
    await subs.unfollow(b); // unfollowed here
    await sync.sync();
    expect(await localFeeds(), isEmpty);
    expect(server.subsAt(server.ts), isEmpty);
  });

  test('positions and played state go both ways', () async {
    server.serverAdd(a);
    await sync.sync();
    // Another device listened to E1 up to 10 minutes, and finished E2.
    server.actions
      ..add((
        ++server.ts,
        {
          'podcast': a,
          'episode': 'https://a.example/e1.mp3',
          'action': 'play',
          'started': 0,
          'position': 600,
          'total': 3000,
          'timestamp': '2026-12-15T10:00:00',
          'device': 'phone',
        },
      ))
      ..add((
        ++server.ts,
        {
          'podcast': a,
          'episode': 'https://a.example/e2.mp3',
          'action': 'play',
          'position': 2990,
          'total': 3000,
          'timestamp': '2026-12-15T10:00:00',
          'device': 'phone',
        },
      ));
    await sync.sync();
    final e1 = (await db.episode(a, 'g1'))!, e2 = (await db.episode(a, 'g2'))!;
    expect((e1.positionMs, e1.played), (600000, false));
    expect(e2.played, isTrue);

    // Marked unplayed here: goes up as a "new" action, with the guid.
    await actions.markPlayed([(a, 'g2')], played: false);
    await sync.sync();
    final up = server.actions.last.$2;
    expect(up['action'], 'new');
    expect(up['episode'], 'https://a.example/e2.mp3');
    expect(up['guid'], 'g2');
    expect(up['device'], settings.syncDeviceId);
    expect(await db.pendingSyncActions(), isEmpty);
    // Our own action coming back doesn't change anything.
    await sync.sync();
    expect((await db.episode(a, 'g2'))!.played, isFalse);
  });

  test('finished on another device: the download goes, once', () async {
    server.serverAdd(a);
    await sync.sync();
    await settings.setDeletePlayed(true);
    await db.setLocalPath(a, 'g2', '/e2.mp3');
    await db.enqueue([(a, 'g1'), (a, 'g2')]);
    void finished() => server.actions.add((
      ++server.ts,
      {
        'podcast': a,
        'episode': 'https://a.example/e2.mp3',
        'action': 'play',
        'position': 2990,
        'total': 3000,
        'timestamp': '2026-12-15T10:00:00',
        'device': 'phone',
      },
    ));
    finished();
    await sync.sync();
    verify(() => downloads.delete(any())).called(1);
    expect(await db.queueKeys(), [(a, 'g1')]);
    // Downloaded again, to hear it again: the server saying so again is no news.
    finished();
    await sync.sync();
    verifyNever(() => downloads.delete(any()));
  });

  test('unsent local changes win over the server', () async {
    server.serverAdd(a);
    await sync.sync();
    await actions.markPlayed([(a, 'g1')]);
    server.actions.add((
      ++server.ts,
      {
        'podcast': a,
        'episode': 'https://a.example/e1.mp3',
        'action': 'new',
        'timestamp': '2026-12-15T10:00:00',
        'device': 'phone',
      },
    ));
    await sync.sync();
    expect((await db.episode(a, 'g1'))!.played, isTrue);
    expect(server.actions.last.$2['action'], 'play');
  });

  test('nothing is recorded without an account', () async {
    await settings.setSyncAccount(null);
    await subs.follow(a);
    await actions.markPlayed([(a, 'g1')]);
    expect(await db.pendingSyncActions(), isEmpty);
  });

  test('wrong password: verify fails clearly, sync stores the error', () async {
    server.password = 'other';
    expect(
      () => sync.verify(const SyncAccount('sync.example', 'me', 'secret')),
      throwsA(
        isA<GpodderException>().having((e) => e.unauthorized, '401', isTrue),
      ),
    );
    await expectLater(sync.sync(), throwsA(isA<GpodderException>()));
    expect(settings.lastSyncError, 'Wrong username or password');
  });
}
