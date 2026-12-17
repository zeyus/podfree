import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/analysis/analysis_service.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/ad_marks.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/podcast_prefs.dart';
import 'package:podfree/playback/audio_handler.dart';
import 'package:podfree/playback/player_service.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/ad_marks_sheet.dart';
import 'package:podfree/ui/player_screen.dart';
import 'package:podfree/ui/podcast_screen.dart';
import 'package:podfree/ui/shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Mock implements AudioPlayer {}

class _Source extends Fake implements AudioSource {}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => registerFallbackValue(_Source()));
  const feed = 'https://feed.example/rss';

  /// A player with episode A loaded, paused, and its ads analysed.
  Future<(AppDatabase, AppSettings, PlayerService, AnalysisService)> loaded(
    WidgetTester tester,
  ) async {
    late AppDatabase db;
    late AppSettings settings;
    late PlayerService service;
    final audio = _Player();
    when(() => audio.playbackEventStream)
        .thenAnswer((_) => const Stream.empty());
    when(() => audio.positionStream).thenAnswer((_) => const Stream.empty());
    when(() => audio.errorStream).thenAnswer((_) => const Stream.empty());
    when(() => audio.bufferedPositionStream)
        .thenAnswer((_) => const Stream.empty());
    when(() => audio.processingStateStream)
        .thenAnswer((_) => const Stream.empty());
    when(() => audio.playingStream).thenAnswer((_) => Stream.value(false));
    when(() => audio.playerStateStream).thenAnswer(
      (_) => Stream.value(PlayerState(false, ProcessingState.ready)),
    );
    when(() => audio.durationStream)
        .thenAnswer((_) => Stream.value(const Duration(hours: 1)));
    when(() => audio.position).thenReturn(Duration.zero);
    when(() => audio.duration).thenReturn(const Duration(hours: 1));
    when(() => audio.playing).thenReturn(false);
    when(() => audio.playbackEvent).thenReturn(PlaybackEvent());
    when(() => audio.processingState).thenReturn(ProcessingState.ready);
    when(() => audio.bufferedPosition).thenReturn(Duration.zero);
    when(() => audio.speed).thenReturn(1.0);
    when(() => audio.speedStream).thenAnswer((_) => Stream.value(1.0));
    when(audio.pause).thenAnswer((_) async {});
    when(() => audio.setVolume(any())).thenAnswer((_) async {});
    when(() => audio.setSpeed(any())).thenAnswer((_) async {});
    when(
      () => audio.setAudioSource(
        any(),
        initialPosition: any(named: 'initialPosition'),
        preload: any(named: 'preload'),
      ),
    ).thenAnswer((_) async => const Duration(hours: 1));
    late AnalysisService analysis;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase(NativeDatabase.memory());
      settings = await AppSettings.load(testing: true);
      await db.upsertPodcast(
        const Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
      );
      await db.upsertEpisodes([
        const Episode(
          guid: 'a',
          feedUrl: feed,
          title: 'Episode A',
          audioUrl: 'https://cdn/a',
          description: '<p>Notes: (12:34) a topic</p>',
        ),
      ]);
      service = PlayerService(
        handler: PodfreeAudioHandler(audio),
        db: db,
        settings: settings,
        actions: EpisodeActions(db, DownloadService(db), settings),
      )..init();
      await service.playEpisode(
        const Episode(guid: 'a', feedUrl: feed, title: 'A', audioUrl: 'x'),
        play: false,
      );
      analysis = AnalysisService(db: db, analyzer: Future.value());
    });
    addTearDown(() async {
      await service.dispose();
      settings.dispose();
      await db.close();
    });
    return (db, settings, service, analysis);
  }

  testWidgets('the player opens from the mini player, and pulls down', (
    tester,
  ) async {
    // A Pixel 7a's screen.
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final (db, settings, service, analysis) = await loaded(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          settingsProvider.overrideWithValue(settings),
          playerServiceProvider.overrideWithValue(service),
          analysisServiceProvider.overrideWithValue(analysis),
          analysisProgressProvider.overrideWith((ref) => Stream.value({})),
        ],
        child: const MaterialApp(
          home: Scaffold(bottomNavigationBar: MiniPlayer()),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Episode A'));
    await tester.pumpAndSettle();
    expect(find.text('Show notes'), findsOneWidget);
    await tester.tap(find.text('Show notes'));
    await tester.pumpAndSettle();
    expect(find.text('Artwork'), findsOneWidget);
    expect(find.textContaining('a topic', findRichText: true), findsOneWidget);
    // (From the notes: at their top, the pull moves the sheet.)
    await tester.fling(
      find.textContaining('a topic', findRichText: true),
      const Offset(0, 500),
      2000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Show notes'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets("the player says when an episode can't be played", (
    tester,
  ) async {
    final (db, settings, service, analysis) = await loaded(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          settingsProvider.overrideWithValue(settings),
          playerServiceProvider.overrideWithValue(service),
          analysisServiceProvider.overrideWithValue(analysis),
          analysisProgressProvider.overrideWith((ref) => Stream.value({})),
        ],
        child: const MaterialApp(home: PlayerScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Try again'), findsNothing);
    service.failure.value = PlaybackFailure(service.current!.episode);
    var retried = false;
    service.handler.retry = () async => retried = true;
    await tester.pump();
    expect(find.textContaining("Couldn't play this episode"), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('wide windows dock the player beside the tabs', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (db, settings, service, analysis) = await loaded(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          settingsProvider.overrideWithValue(settings),
          playerServiceProvider.overrideWithValue(service),
          analysisServiceProvider.overrideWithValue(analysis),
          analysisProgressProvider.overrideWith((ref) => Stream.value({})),
          episodeActionsProvider.overrideWithValue(
            EpisodeActions(db, DownloadService(db), settings),
          ),
          podcastProvider.overrideWith(
            (ref, feed) => Stream.value(
              Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
            ),
          ),
          episodesProvider.overrideWith((ref, feed) => Stream.value(const [])),
          podcastPrefsProvider.overrideWith(
            (ref, feed) => Stream.value(PodcastPrefs.none),
          ),
          podcastsProvider.overrideWith((ref) => Stream.value(const [])),
          newEpisodesProvider.overrideWith((ref) => Stream.value(const [])),
          queueProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: HomeShell()),
      ),
    );
    await tester.pumpAndSettle();
    final docked = find.byWidgetPredicate((w) => w is PlayerScreen && w.docked);
    expect(docked, findsOneWidget);
    expect(find.byType(MiniPlayer), findsNothing);
    expect(find.byTooltip('Close'), findsNothing);

    // The podcast opens beside it; nothing closes.
    await tester.tap(find.descendant(of: docked, matching: find.text('Show')));
    await tester.pumpAndSettle();
    expect(find.byType(PodcastScreen), findsOneWidget);
    expect(docked, findsOneWidget);

    // Narrower: the mini player, and the page stays open. The full player opens
    // from it, and gives way to the docked one when the window grows again.
    tester.view.physicalSize = const Size(800, 800);
    await tester.pumpAndSettle();
    expect(docked, findsNothing);
    expect(find.byType(PodcastScreen), findsOneWidget);
    await tester.tap(find.text('Episode A'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsNothing);
    expect(docked, findsOneWidget);

    // Every size that docks it has room for all of it, and a phone on its side
    // (which doesn't) for the full-screen one: an overflow would fail here.
    tester.view.physicalSize = const Size(900, 600);
    await tester.pumpAndSettle();
    expect(docked, findsOneWidget);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(900, 400);
    await tester.pumpAndSettle();
    expect(docked, findsNothing);
    await tester.tap(find.text('Episode A'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(find.text('Show notes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('a topic', findRichText: true), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('ads: not an ad, undo, and mark a missed one', (tester) async {
    final (db, _, service, _) = await loaded(tester);
    // Database work runs outside the fake clock: a few rounds of it.
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      }
    }

    await tester.runAsync(() async {
      await db.saveAnalysis(
        feed,
        'a',
        modelId: 'm',
        segments: const [
          SkipSegment(
            start: Duration(minutes: 1),
            end: Duration(minutes: 2),
            category: SegmentCategory.sponsor,
            source: SegmentSource.model,
          ),
        ],
        questions: const [
          SkipSegment(
            start: Duration(minutes: 10),
            end: Duration(minutes: 11),
            category: SegmentCategory.sponsor,
            source: SegmentSource.question,
          ),
        ],
      );
      await service.reloadSegments();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdsSheet(service: service)),
      ),
    );
    await tester.pump();
    expect(find.text('1:00 – 2:00'), findsOneWidget);
    expect(find.textContaining('detected'), findsOneWidget);

    await tester.tap(find.byTooltip('Mark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not an ad'));
    await settle();
    expect(find.text('1:00 – 2:00'), findsNothing);
    expect(find.text('No ads found in this episode.'), findsOneWidget);
    expect(find.text('Marked as not an ad'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle();
    expect(find.text('1:00 – 2:00'), findsOneWidget);

    // A missed ad: at 0:00 the editor offers 0:00 – 0:00; push the end on.
    await tester.tap(find.text('Mark a missed ad'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNull,
      reason: 'too short',
    );
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('End 1 s later'));
      await tester.pump();
    }
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle();
    expect(find.text('0:00 – 0:03'), findsOneWidget);
    expect(find.textContaining('marked by you'), findsOneWidget);
    final marks = await tester.runAsync(() => db.marksFor(feed, 'a'));
    expect(marks!.single.label, MarkLabel.ad);

    // A question: answered "not an ad", it leaves the list.
    expect(find.text('Maybe ads (not skipped)'), findsOneWidget);
    expect(find.text('10:00 – 11:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Not an ad'));
    await settle();
    expect(find.text('10:00 – 11:00'), findsNothing);
    expect(find.text('Maybe ads (not skipped)'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });
}
