import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/episode_tile.dart';
import 'package:podfree/playback/player_service.dart';
import 'package:podfree/ui/downloads_screen.dart';
import 'package:podfree/ui/new_screen.dart';
import 'package:podfree/ui/podcast_screen.dart';
import 'package:podfree/ui/queue_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const feed = 'https://feed.example/rss';
  late AppDatabase db;
  late AppSettings settings;

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    List<EpisodeKey> queue = const [],
    Future<void> Function()? setup,
    DownloadService Function(AppDatabase db)? downloadService,
    Stream<NowPlaying?>? nowPlaying,
  }) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase(NativeDatabase.memory());
      settings = await AppSettings.load(testing: true);
      await db.upsertPodcast(
        const Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
      );
      await db.upsertEpisodes([
        for (var i = 1; i <= 3; i++)
          Episode(
            guid: '$i',
            feedUrl: feed,
            title: 'Episode $i',
            audioUrl: 'https://cdn/$i.mp3',
            published: DateTime(2026, 1, i),
          ),
      ]);
      await db.enqueue(queue);
      await setup?.call();
    });
    final downloads = downloadService?.call(db) ?? DownloadService(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          settingsProvider.overrideWithValue(settings),
          downloadServiceProvider.overrideWithValue(downloads),
          episodeActionsProvider.overrideWithValue(
            EpisodeActions(db, downloads, settings),
          ),
          analysisProgressProvider.overrideWith((ref) => Stream.value({})),
          nowPlayingProvider.overrideWith(
            (ref) => nowPlaying ?? Stream.value(null),
          ),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await settle(tester);
  }

  tearDown(() async {
    settings.dispose();
    await db.close();
  });

  testWidgets('select, select all, bulk mark played, undo', (tester) async {
    await pump(tester, const NewScreen());
    expect(find.text('Episode 3'), findsOneWidget);

    await tester.longPress(find.text('Episode 3'));
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Select all'));
    await tester.pump();
    expect(find.text('3 selected'), findsOneWidget);

    await tester.tap(find.byTooltip('Mark played'));
    await settle(tester);
    expect(find.text('You\'re all caught up'), findsOneWidget);
    final played = await tester.runAsync(
      () => db.episodesByKeys([(feed, '1'), (feed, '2'), (feed, '3')]),
    );
    expect(played!.every((r) => r.played), isTrue);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Episode 2'), findsOneWidget);
    final back = await tester.runAsync(() => db.episode(feed, '2'));
    expect((back!.played, back.isNew), (false, true));
    await unmount(tester);
  });

  testWidgets('downloads: listed with their size, delete some, then all', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('podfree_dl');
    await pump(
      tester,
      const DownloadsScreen(),
      setup: () async {
        for (final g in ['1', '2', '3']) {
          final f = File('${dir.path}/$g.mp3')
            ..writeAsBytesSync(List.filled(300 * 1024, 0));
          await db.setLocalPath(feed, g, f.path);
        }
      },
    );
    expect(find.text('Episode 2'), findsOneWidget);
    expect(find.text('3 episodes · 900 KB'), findsOneWidget);

    await tester.longPress(find.text('Episode 2'));
    await tester.pump();
    await tester.tap(find.byTooltip('Delete downloads'));
    await settle(tester);
    expect(find.textContaining('Frees 300 KB'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Episode 2'), findsNothing);
    expect(File('${dir.path}/2.mp3').existsSync(), isFalse);

    await tester.tap(find.byTooltip('Delete all'));
    await settle(tester);
    expect(find.text('Delete 2 episodes?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Nothing downloaded'), findsOneWidget);
    // The episodes themselves stay.
    final row = await tester.runAsync(() => db.episode(feed, '1'));
    expect((row!.title, row.localPath), ('Episode 1', null));
    dir.deleteSync(recursive: true);
    await unmount(tester);
  });

  testWidgets('back cancels the selection', (tester) async {
    await pump(tester, const NewScreen());
    await tester.longPress(find.text('Episode 2'));
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('New'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('swipe right queues, and the episode leaves New', (tester) async {
    await pump(tester, const NewScreen());
    await tester.drag(find.text('Episode 2'), const Offset(600, 0));
    await settle(tester);
    expect(find.text('Episode 2'), findsNothing);
    expect(await tester.runAsync(db.queueKeys), [(feed, '2')]);
    await unmount(tester);
  });

  testWidgets('the download button also queues (setting on by default)', (
    tester,
  ) async {
    final started = <String>[];
    await pump(
      tester,
      const NewScreen(),
      downloadService: (db) => _FakeDownloads(db, started),
    );
    expect(settings.queueDownloads, isTrue);
    await tester.tap(find.byTooltip('Download').first);
    await settle(tester);
    expect(started, ['3']);
    expect(await tester.runAsync(db.queueKeys), [(feed, '3')]);
    await unmount(tester);
  });

  testWidgets('a podcast opens from the menu and from its name', (
    tester,
  ) async {
    await pump(tester, const NewScreen());
    await tester.tap(find.byTooltip('More').first);
    await settle(tester);
    await tester.tap(find.text('Go to podcast'));
    await settle(tester);
    expect(find.byType(PodcastScreen), findsOneWidget);
    // Its own list doesn't offer it.
    await tester.tap(find.byTooltip('More').first);
    await settle(tester);
    expect(find.text('Go to podcast'), findsNothing);
    await tester.tapAt(Offset.zero); // close the menu
    await settle(tester);

    await tester.pageBack();
    await settle(tester);
    expect(find.byType(PodcastScreen), findsNothing);
    await tester.tap(find.text('Show').first);
    await settle(tester);
    expect(find.byType(PodcastScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the list shows which episode is in the player', (tester) async {
    NowPlaying now(String g) => NowPlaying(
      episode: Episode(guid: g, feedUrl: feed, title: g, audioUrl: 'x'),
      podcastTitle: 'Show',
      segments: const [],
    );
    final playing = StreamController<NowPlaying?>();
    addTearDown(playing.close);
    await pump(
      tester,
      const QueueScreen(),
      queue: [(feed, '1'), (feed, '2')],
      nowPlaying: playing.stream,
    );
    Finder marked(String title) => find.descendant(
      of: find.widgetWithText(EpisodeTile, title),
      matching: find.bySemanticsLabel(RegExp('In the player')),
    );
    expect(find.byIcon(Icons.play_circle), findsNothing);
    for (final (g, other) in [('1', '2'), ('2', '1')]) {
      playing.add(now(g));
      await tester.pump();
      await tester.pump();
      expect(marked('Episode $g'), findsOneWidget);
      expect(marked('Episode $other'), findsNothing);
    }
    await unmount(tester);
  });

  testWidgets('swipe left in the queue marks played', (tester) async {
    await pump(tester, const QueueScreen(), queue: [(feed, '2')]);
    expect(find.text('Episode 2'), findsOneWidget);
    await tester.drag(find.text('Episode 2'), const Offset(-600, 0));
    await settle(tester);
    expect(find.text('Nothing queued'), findsOneWidget);
    final row = await tester.runAsync(() => db.episode(feed, '2'));
    expect(row!.played, isTrue);
    await unmount(tester);
  });
}

/// Records downloads instead of starting them (no plugin in tests).
class _FakeDownloads extends DownloadService {
  _FakeDownloads(super.db, this.started);
  final List<String> started;

  @override
  Future<void> askNotifications() async {}

  @override
  Future<void> download(Episode e, {bool wifiOnly = false}) async =>
      started.add(e.guid);
}

/// Lets database streams (real async) deliver, then settles animations.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// Unmounts the app so drift's stream-close timers run inside the test.
Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}
