import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/ad_marks.dart';
import 'package:podfree/domain/control_buttons.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/podcast_prefs.dart';
import 'package:podfree/domain/tracker_links.dart';
import 'package:podfree/playback/audio_handler.dart';
import 'package:podfree/playback/player_service.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Mock implements AudioPlayer {}

class _Source extends Fake implements AudioSource {}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => registerFallbackValue(_Source()));
  const feed = 'https://feed.example/rss';
  late AppDatabase db;
  late AppSettings settings;
  late _Player audio;
  late PlayerService service;
  late EpisodeActions actions;
  var position = Duration.zero;
  var speed = 1.0;
  var volume = 1.0;
  const length = Duration(minutes: 60);
  late StreamController<ProcessingState> states;
  late StreamController<PlayerException> errors;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    settings = await AppSettings.load(testing: true);
    audio = _Player();
    errors = StreamController<PlayerException>.broadcast();
    when(audio.pause).thenAnswer((_) async {});
    when(() => audio.playbackEventStream)
        .thenAnswer((_) => const Stream.empty());
    when(() => audio.positionStream).thenAnswer((_) => const Stream.empty());
    when(() => audio.errorStream).thenAnswer((_) => errors.stream);
    when(() => audio.bufferedPositionStream)
        .thenAnswer((_) => const Stream.empty());
    states = StreamController<ProcessingState>.broadcast();
    when(() => audio.processingStateStream).thenAnswer((_) => states.stream);
    when(() => audio.playingStream).thenAnswer((_) => const Stream.empty());
    when(() => audio.position).thenAnswer((_) => position);
    when(() => audio.duration).thenReturn(length);
    when(() => audio.playing).thenReturn(false);
    when(() => audio.playbackEvent).thenReturn(PlaybackEvent());
    when(() => audio.processingState).thenReturn(ProcessingState.ready);
    when(() => audio.bufferedPosition).thenReturn(Duration.zero);
    volume = 1.0;
    when(() => audio.setVolume(any())).thenAnswer((inv) async {
      volume = inv.positionalArguments.single as double;
    });
    when(
      () => audio.setAudioSource(
        any(),
        initialPosition: any(named: 'initialPosition'),
        preload: any(named: 'preload'),
      ),
    ).thenAnswer((_) async => length);
    when(audio.play).thenAnswer((_) async {});
    when(audio.stop).thenAnswer((_) async {});
    when(() => audio.seek(any())).thenAnswer((_) async {});
    when(() => audio.setSpeed(any())).thenAnswer((inv) async {
      speed = inv.positionalArguments.single as double;
    });
    when(() => audio.speed).thenAnswer((_) => speed);

    await db.upsertPodcast(
      const Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
    );
    await db.upsertEpisodes([
      for (final g in ['a', 'b', 'c'])
        Episode(guid: g, feedUrl: feed, title: g, audioUrl: 'https://cdn/$g'),
    ]);
    await db.enqueue([(feed, 'a'), (feed, 'b'), (feed, 'c')]);
    actions = EpisodeActions(db, DownloadService(db), settings);
    service = PlayerService(
      handler: PodfreeAudioHandler(audio),
      db: db,
      settings: settings,
      actions: actions,
    )..init();
    position = Duration.zero;
    await service.playEpisode(
      const Episode(
        guid: 'a',
        feedUrl: feed,
        title: 'a',
        audioUrl: 'https://cdn/a',
      ),
    );
  });
  tearDown(() async {
    await service.dispose();
    settings.dispose();
    await db.close();
  });

  String? playingGuid() => service.current?.episode.guid;
  Future<void> settle() => pumpEventQueue(times: 50);
  Episode ep(String g) =>
      Episode(guid: g, feedUrl: feed, title: g, audioUrl: 'https://cdn/$g');
  PlaybackState state() => service.handler.playbackState.value;
  List<MediaAction> actionsShown() => [
    for (final c in state().controls) c.action,
  ];

  test(
    'the playing episode heads the queue; "play next" goes after it',
    () async {
      await service.playEpisode(ep('c'));
      expect(await db.queueKeys(), [(feed, 'c'), (feed, 'a'), (feed, 'b')]);
      await actions.playNext([(feed, 'b')]);
      expect(await db.queueKeys(), [(feed, 'c'), (feed, 'b'), (feed, 'a')]);
    },
  );

  test("a restored stream keeps its place before it's played", () async {
    // Nothing is fetched until play, so just_audio reports 0 (or a seek's target).
    when(() => audio.seek(any())).thenAnswer((inv) async {
      position = inv.positionalArguments.single as Duration;
    });
    const place = Duration(minutes: 12);
    await db.savePosition(feed, 'b', place);
    await service.playEpisode(ep('b'), play: false);
    expect(service.handler.player.position, place);

    // Forward 30 s counts from there, and starting another episode keeps it.
    await service.handler.fastForward();
    final there = place + service.handler.skipForward;
    clearInteractions(audio);
    await service.handler.play();
    // Playing starts there (after a seek, just_audio would start at 0).
    verifyInOrder([
      () => audio.setAudioSource(any(), initialPosition: there, preload: false),
      audio.play,
    ]);
    await service.handler.play();
    verifyNever(
      () => audio.setAudioSource(
        any(),
        initialPosition: any(named: 'initialPosition'),
        preload: any(named: 'preload'),
      ),
    );
    await service.playEpisode(ep('c'));
    final row = (await db.episode(feed, 'b'))!;
    expect(row.positionMs, there.inMilliseconds);
  });

  /// What [PlayerService] asks the player to load, answered by [answer].
  void onLoad(Future<Duration?> Function(String url) answer) =>
      when(
        () => audio.setAudioSource(
          any(),
          initialPosition: any(named: 'initialPosition'),
          preload: any(named: 'preload'),
        ),
      ).thenAnswer(
        (i) =>
            answer('${(i.positionalArguments.single as UriAudioSource).uri}'),
      );
  Future<int> saved(String g) async => (await db.episode(feed, g))!.positionMs;

  test('a chosen episode shows at once; the old one leaves no trace', () async {
    final loading = Completer<Duration?>();
    onLoad((_) => loading.future);
    const place = Duration(minutes: 12);
    await db.savePosition(feed, 'b', place);
    position = const Duration(minutes: 40); // where 'a' is
    final done = service.playEpisode(ep('b'));
    await settle();
    expect(playingGuid(), 'b');
    expect(service.position.value, place);
    expect(await saved('a'), const Duration(minutes: 40).inMilliseconds);

    // Until it has loaded, the player still reports on 'a'.
    states.add(ProcessingState.completed);
    position = const Duration(minutes: 59);
    await settle();
    expect(playingGuid(), 'b');
    expect(await saved('b'), place.inMilliseconds);
    expect((await db.episode(feed, 'b'))!.played, isFalse);

    loading.complete(length);
    await done;
  });

  test(
    'of two quick choices the last one plays, whichever loads first',
    () async {
      final loads = <String, Completer<Duration?>>{};
      onLoad((url) => (loads[url] = Completer()).future);
      final b = service.playEpisode(ep('b'));
      await settle();
      final c = service.playEpisode(ep('c'));
      await settle();
      expect(playingGuid(), 'c');
      // The one before gets a second: just_audio can't replace a load that has
      // only just begun.
      expect(loads, hasLength(1));
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      loads['https://cdn/c']!.complete(const Duration(minutes: 3));
      await c;
      loads['https://cdn/b']!.complete(const Duration(minutes: 2));
      await b;
      expect(playingGuid(), 'c');
      expect(service.current!.duration, const Duration(minutes: 3));
    },
  );

  test('a link through counting services is tried without them', () async {
    const counted = 'https://count.example/e/AB12/cdn.example/d.mp3';
    const direct = 'https://cdn.example/d.mp3';
    await db.upsertEpisodes([
      const Episode(guid: 'd', feedUrl: feed, title: 'd', audioUrl: counted),
    ]);
    final d = (await db.episode(feed, 'd'))!.toEpisode();
    final tried = <String>[];
    void failing(Set<String> fail) => onLoad((url) async {
      tried.add(url);
      if (fail.contains(url)) throw PlayerException(0, 'blocked', 0);
      return length;
    });
    Future<List<String>> attempts(Future<void> Function() go) async {
      tried.clear();
      await go();
      await settle();
      return List.of(tried);
    }

    // Blocked: it plays from the host.
    failing({counted});
    expect(await attempts(() => service.playEpisode(d)), [counted, direct]);
    expect(service.failure.value, isNull);
    expect(playingGuid(), 'd');
    // ...which it keeps using.
    expect(await attempts(() => service.playEpisode(d)), [direct]);

    // Neither works: it says so, and trying again starts from the first.
    failing({counted, direct});
    expect(await attempts(() => service.playEpisode(d)), [direct]);
    expect(service.failure.value!.episode.guid, 'd');
    expect(await attempts(service.handler.play), [counted, direct]);
    expect(service.failure.value!.episode.guid, 'd');

    await settings.setTrackerLinks(TrackerLinks.never);
    expect(await attempts(() => service.playEpisode(d)), [counted]);
    await settings.setTrackerLinks(TrackerLinks.always);
    failing({direct});
    expect(await attempts(() => service.playEpisode(d)), [direct, counted]);
    expect(service.failure.value, isNull);
  });

  test("what can't be played says so, stays, and play tries again", () async {
    onLoad((_) async => throw PlayerException(4, 'no', 0));
    const place = Duration(minutes: 12);
    await db.savePosition(feed, 'b', place);
    clearInteractions(audio);
    await service.playEpisode(ep('b'));
    expect(playingGuid(), 'b', reason: 'not the next one in the queue');
    expect(service.failure.value!.episode.guid, 'b');
    verify(audio.pause).called(1);
    verifyNever(audio.play);
    errors.add(PlayerException(4, 'no', 0)); // the same one, as an event
    position = Duration.zero;
    await settle();
    expect(await saved('b'), place.inMilliseconds);

    // Play (any button, a headset's too) loads it again, from its place.
    clearInteractions(audio);
    onLoad((_) async => length);
    await service.handler.play();
    expect(service.failure.value, isNull);
    verify(
      () => audio.setAudioSource(any(), initialPosition: place, preload: true),
    ).called(1);
    verify(audio.play).called(1);

    // An error it gets over (it plays on) is none.
    PlayerService.errorGrace = const Duration(milliseconds: 20);
    addTearDown(() => PlayerService.errorGrace = const Duration(seconds: 2));
    Future<void> grace() =>
        Future<void>.delayed(const Duration(milliseconds: 40));
    errors.add(PlayerException(2, 'a damaged frame', 0));
    await settle();
    position += const Duration(seconds: 1);
    await grace();
    expect(service.failure.value, isNull);

    // The connection is gone: it stands still.
    errors.add(PlayerException(2, 'gone', 0));
    await grace();
    expect(service.failure.value!.episode.guid, 'b');

    // Desktop: a load that fails never ends, there's only the event.
    final loading = Completer<Duration?>();
    onLoad((_) => loading.future);
    final slow = service.playEpisode(ep('a'));
    await settle();
    expect(service.failure.value, isNull);
    errors.add(PlayerException(1, 'no such file', 0));
    await grace();
    expect(service.failure.value!.episode.guid, 'a');
    // It loads after all.
    loading.complete(length);
    await slow;
    expect(service.failure.value, isNull);
    onLoad((_) async => length);

    // Choosing another one clears it.
    await service.playEpisode(ep('c'));
    expect(service.failure.value, isNull);
  });

  test('a stream cut off early is no ending', () async {
    final positions = StreamController<Duration>.broadcast();
    when(() => audio.positionStream).thenAnswer((_) => positions.stream);
    final service = PlayerService(
      handler: PodfreeAudioHandler(audio),
      db: db,
      settings: settings,
      actions: actions,
    )..init();
    addTearDown(service.dispose);
    addTearDown(positions.close);
    Future<void> endAt(Duration at) async {
      await service.playEpisode(ep('b'));
      position = at;
      positions.add(at);
      await settle();
      states.add(ProcessingState.completed);
      await settle();
    }

    const at = Duration(minutes: 20);
    await endAt(at);
    expect(service.current!.episode.guid, 'b', reason: 'not the next one');
    expect(service.failure.value!.episode.guid, 'b');
    expect(await saved('b'), at.inMilliseconds);
    expect((await db.episode(feed, 'b'))!.played, isFalse);

    // It ends there again: that's its end, whatever length it claims.
    await endAt(at);
    expect((await db.episode(feed, 'b'))!.played, isTrue);
    expect(service.current!.episode.guid, isNot('b'));
  });

  test('a length of 0 (desktop, after an error) is not "played"', () async {
    when(() => audio.duration).thenReturn(Duration.zero);
    await service.playEpisode(ep('b'));
    expect((await db.episode(feed, 'a'))!.played, isFalse);
  });

  test('marks change what is skipped, for audio of the same length', () async {
    Duration s(int n) => Duration(seconds: n);
    List<(int, int)> spans() => [
      for (final x in service.current!.segments)
        (x.start.inSeconds, x.end.inSeconds),
    ];
    await db.saveAnalysis(
      feed,
      'a',
      modelId: 'm1',
      segments: [
        SkipSegment(
          start: s(60),
          end: s(120),
          category: SegmentCategory.sponsor,
          source: SegmentSource.model,
        ),
      ],
    );
    service.onSegmentsChanged('$feed\na');
    await settle();
    expect(spans(), [(60, 120)]);

    final ids = await service.mark([
      (s(60), s(120), MarkLabel.notAd),
      (s(300), s(330), MarkLabel.ad),
    ]);
    expect(spans(), [(300, 330)]);
    expect(service.skip.segments.single.source, SegmentSource.user);
    final stored = await db.marksFor(feed, 'a');
    expect(stored.first.modelId, 'm1');
    expect(stored.first.fileDuration, length);

    // A mark made on a download with other inserted ads doesn't apply.
    await db.addMarks([
      AdMark(
        feedUrl: feed,
        guid: 'a',
        start: s(10),
        end: s(40),
        label: MarkLabel.ad,
        fileDuration: length + s(30),
      ),
    ]);
    await service.reloadSegments();
    expect(spans(), [(300, 330)]);

    await service.unmark(ids);
    expect(spans(), [(60, 120)]);
  });

  test(
    'a question is asked until answered; "yes" skips it from then on',
    () async {
      Duration s(int n) => Duration(seconds: n);
      SkipSegment q(int a, int b) => SkipSegment(
        start: s(a),
        end: s(b),
        category: SegmentCategory.sponsor,
        source: SegmentSource.question,
      );
      await db.saveAnalysis(
        feed,
        'a',
        modelId: 'm1',
        questions: [q(200, 240), q(500, 530)],
      );
      await service.reloadSegments();
      expect(service.current!.segments, isEmpty);
      expect(service.current!.questions, [q(200, 240), q(500, 530)]);

      position = s(210);
      when(() => audio.position).thenReturn(position);
      await service.skip.onPosition(position);
      expect(service.skip.currentQuestion, q(200, 240));
      clearInteractions(audio);
      await service.answer(q(200, 240), ad: true);
      verify(() => audio.seek(s(240))).called(1);
      expect(service.current!.questions, [q(500, 530)]);
      expect(
        [for (final x in service.current!.segments) (x.start, x.source)],
        [(s(200), SegmentSource.user)],
      );

      await service.answer(q(500, 530), ad: false);
      expect(service.current!.questions, isEmpty);
      expect(service.current!.segments, hasLength(1));
      expect(
        [for (final m in await db.marksFor(feed, 'a')) m.label],
        [MarkLabel.ad, MarkLabel.notAd],
      );
    },
  );

  test('the loaded episode comes back, paused, after a restart', () async {
    await service.playEpisode(ep('b'));
    await db.savePosition(feed, 'b', const Duration(minutes: 7));
    clearInteractions(audio);
    final again = PlayerService(
      handler: PodfreeAudioHandler(audio),
      db: db,
      settings: settings,
      actions: actions,
    )..init();
    await again.restore();
    expect(again.current?.episode.guid, 'b');
    // A stream isn't fetched until it's played.
    verify(
      () => audio.setAudioSource(
        any(),
        initialPosition: const Duration(minutes: 7),
        preload: false,
      ),
    ).called(1);
    verifyNever(audio.play);
    await again.dispose();
  });

  test('media controls follow the layout and what is possible', () async {
    await settle();
    // Default: back, play, forward, then "next episode" (b and c are queued).
    expect(actionsShown(), [
      MediaAction.rewind,
      MediaAction.play,
      MediaAction.fastForward,
      MediaAction.custom,
    ]);
    expect(state().controls.first.androidIcon, 'drawable/pf_back_15');
    expect(state().controls.last.customAction?.name, 'next');
    // Not in a slot, so no standard "next" (Android would put it beside play).
    expect(state().systemActions, isNot(contains(MediaAction.skipToNext)));
    expect(state().androidCompactActionIndices, [0, 1, 2]);

    await service.setMediaButtons(
      const ControlLayout(right: ControlButton.next, extras: []),
    );
    expect(actionsShown(), [
      MediaAction.rewind,
      MediaAction.play,
      MediaAction.skipToNext,
    ]);
    expect(state().systemActions, contains(MediaAction.skipToNext));
    // Nothing else queued: no "next" at all.
    await db.dequeue([(feed, 'b'), (feed, 'c')]);
    await settle();
    expect(actionsShown(), [MediaAction.rewind, MediaAction.play]);
    expect(state().systemActions, isNot(contains(MediaAction.skipToNext)));
    expect(state().androidCompactActionIndices, [0, 1]);

    // The step shows on the button.
    await service.setSkipIntervals(back: const Duration(seconds: 30));
    expect(state().controls.first.androidIcon, 'drawable/pf_back_30');
  });

  test(
    'even out volume: the episode\'s loudness, else the podcast\'s',
    () async {
      await db.saveAnalysis(
        feed,
        'b',
        modelId: 'm',
        loudness: -13,
      ); // 6 dB loud
      await service.playEpisode(ep('b'));
      expect(volume, 1.0); // off by default
      await settings.setNormalizeVolume(true);
      await service.reloadPrefs();
      expect(volume, closeTo(0.501, 0.005));
      await service.playEpisode(ep('c')); // not measured: the podcast's mean
      expect(volume, closeTo(0.501, 0.005));
      await db.setPrefs(feed, const PodcastPrefs(normalizeVolume: false));
      await service.reloadPrefs();
      expect(volume, 1.0);
    },
  );

  test('sleep timer at "end of episode": the next one loads, paused', () async {
    await settle();
    clearInteractions(audio);
    service.sleep.endOfEpisode();
    service.position.value = length;
    states.add(ProcessingState.completed);
    await settle();
    expect(playingGuid(), 'b');
    verifyNever(audio.play);
    expect(service.sleep.state.value, isNull);
    // Without the timer, the next ending carries on playing.
    service.position.value = length;
    states.add(ProcessingState.completed);
    await settle();
    expect(playingGuid(), 'c');
    verify(audio.play).called(1);
  });

  test('next with plenty left keeps the episode unplayed and queued', () async {
    position = const Duration(minutes: 10);
    await service.skipToNext();
    expect(playingGuid(), 'b');
    expect((await db.episode(feed, 'a'))!.played, isFalse);
    // To the back of the queue: next again moves on, not back to a.
    expect(await db.queueKeys(), [(feed, 'b'), (feed, 'c'), (feed, 'a')]);
    await service.skipToNext();
    expect(playingGuid(), 'c');
  });

  test('next near the end counts as played (default: 15% left)', () async {
    position = const Duration(minutes: 52); // 8 of 60 minutes left
    await service.skipToNext();
    expect(playingGuid(), 'b');
    expect((await db.episode(feed, 'a'))!.played, isTrue);
    expect(await db.queueKeys(), [(feed, 'b'), (feed, 'c')]);
  });

  group('with "delete played", the download goes', () {
    late Directory dir;
    bool kept(String g) => File('${dir.path}/$g.mp3').existsSync();

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('podfree_player');
      addTearDown(() => dir.delete(recursive: true));
      File('${dir.path}/a.mp3').writeAsBytesSync([1]);
      await db.setLocalPath(feed, 'a', '${dir.path}/a.mp3');
      await settings.setDeletePlayed(true);
      await settle();
    });

    test('when it ends', () async {
      service.position.value = length;
      position = length;
      states.add(ProcessingState.completed);
      await settle();
      // Deleting a file takes real time.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(playingGuid(), 'b');
      expect(kept('a'), isFalse);
      expect((await db.episode(feed, 'a'))!.localPath, isNull);
    });

    test('when another is chosen in its last seconds', () async {
      position = length - const Duration(seconds: 10);
      await service.playEpisode(ep('b'));
      expect(kept('a'), isFalse);
      expect(await db.queueKeys(), [(feed, 'b'), (feed, 'c')]);
    });

    test('when marked played in the player, once it leaves it', () async {
      position = const Duration(minutes: 40);
      await actions.markPlayed([(feed, 'a')]);
      expect(kept('a'), isTrue);
      await service.playEpisode(ep('b'));
      expect(kept('a'), isFalse);
    });

    test('but not if that was undone', () async {
      position = const Duration(minutes: 40);
      final undo = await actions.undoable([(feed, 'a')], actions.markPlayed);
      await undo();
      await service.playEpisode(ep('b'));
      expect(kept('a'), isTrue);
    });

    test('nor when it was only started', () async {
      position = const Duration(minutes: 40);
      await service.playEpisode(ep('b'));
      expect(kept('a'), isTrue);
    });

    test('nor when an old one is heard again and left halfway', () async {
      await db.setPlayed([(feed, 'a')], true);
      position = const Duration(minutes: 40);
      await service.playEpisode(ep('b'));
      expect(kept('a'), isTrue);
    });

    test('at the next start, if the app was closed at its end', () async {
      await db.upsertEpisodes([
        const Episode(
          guid: 'a',
          feedUrl: feed,
          title: 'a',
          audioUrl: 'https://cdn/a',
          duration: length,
        ),
      ]);
      Future<void> restart(Duration at) async {
        await db.savePosition(feed, 'a', at, played: true);
        final again = PlayerService(
          handler: PodfreeAudioHandler(audio),
          db: db,
          settings: settings,
          actions: EpisodeActions(db, DownloadService(db), settings),
        );
        await again.restore();
        expect(again.current, isNull);
        await again.dispose();
      }

      await restart(const Duration(minutes: 40)); // being heard again
      expect(kept('a'), isTrue);
      await restart(length - const Duration(seconds: 5));
      expect(kept('a'), isFalse);
    });
  });

  test('the threshold can be turned off', () async {
    await settings.setAlmostDone(0);
    position = const Duration(minutes: 59);
    await service.skipToNext();
    expect((await db.episode(feed, 'a'))!.played, isFalse);
  });

  test('Android Auto browse tree', () async {
    final root = await service.children(AudioService.browsableRootId);
    expect(root.map((m) => m.title), ['Queue', 'New', 'Downloaded']);
    expect(root.every((m) => m.playable == false), isTrue);
    final queue = await service.children('queue');
    expect(queue.map((m) => m.title), ['a', 'b', 'c']);
    expect(queue.first.album, 'Show');
    await service.playFromMediaId(queue.last.id);
    expect(playingGuid(), 'c');
  });

  test('speed is remembered', () async {
    await service.setSpeed(1.5);
    expect(settings.speed, 1.5);
  });

  test(
    'a podcast\'s own speed and skip modes apply, and stay its own',
    () async {
      await db.setPrefs(
        feed,
        const PodcastPrefs(
          speed: 1.3,
          skipModes: {SegmentCategory.selfpromo: SkipMode.off},
        ),
      );
      await service.playEpisode(
        const Episode(
          guid: 'b',
          feedUrl: feed,
          title: 'b',
          audioUrl: 'https://cdn/b',
        ),
      );
      expect(speed, 1.3);
      expect(service.skip.modeOf(SegmentCategory.selfpromo), SkipMode.off);
      expect(service.skip.modeOf(SegmentCategory.sponsor), SkipMode.auto);
      // The speed button now changes this podcast's speed, not the default.
      await service.setSpeed(1.5);
      expect((await db.prefs(feed)).speed, 1.5);
      expect(settings.speed, 1.0);
      // A global change doesn't override the podcast's own skip mode.
      await service.setSkipMode(SegmentCategory.selfpromo, SkipMode.manual);
      expect(service.skip.modeOf(SegmentCategory.selfpromo), SkipMode.off);
      await service.setSkipMode(SegmentCategory.sponsor, SkipMode.manual);
      expect(service.skip.modeOf(SegmentCategory.sponsor), SkipMode.manual);
    },
  );
}
