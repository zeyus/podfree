import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/artwork_cache.dart';
import '../data/database.dart';
import '../domain/ad_marks.dart';
import '../domain/chapters.dart';
import '../domain/loudness.dart';
import '../domain/control_buttons.dart';
import '../domain/models.dart';
import '../domain/podcast_prefs.dart';
import '../domain/tracker_links.dart';
import '../platform/browser.dart';
import '../platform/local_files.dart';
import '../settings/app_settings.dart';
import '../state/episode_actions.dart';
import '../sync/sync_service.dart';
import 'audio_handler.dart';
import 'chapter_loader.dart';
import 'skip_controller.dart';
import 'sleep_timer.dart';

/// What's loaded in the player.
class NowPlaying {
  const NowPlaying({
    required this.episode,
    required this.podcastTitle,
    required this.segments,
    this.questions = const [],
    this.duration,
    this.podcastArtwork,
  });

  final Episode episode;
  final String podcastTitle;

  /// The podcast's artwork (for episodes without their own).
  final String? podcastArtwork;

  /// The segments in effect for this audio: the model's, with the listener's
  /// marks made on audio of this length applied ([applyMarks]).
  final List<SkipSegment> segments;

  /// Stretches the model was unsure about and the listener hasn't marked yet:
  /// not skipped; the player asks about them.
  final List<SkipSegment> questions;
  final Duration? duration;
}

/// An episode that couldn't be played, for the listener to know and retry.
class PlaybackFailure {
  const PlaybackFailure(this.episode);
  final Episode episode;

  String get message => episode.isDownloaded
      ? "Couldn't play the download. Try again, or delete it and download "
            'the episode again.'
      : "Couldn't play this episode. Its server may be down, or you may be "
            'offline.';
}

/// Plays episodes, applies skips, remembers positions, and answers the system
/// media session (next/previous, Android Auto browsing).
class PlayerService implements MediaLibrary {
  PlayerService({
    required this.handler,
    required this.db,
    required this.settings,
    required this.actions,
    ChapterLoader? chapters,
  }) : _chapterLoader = chapters ?? ChapterLoader() {
    skip = SkipController(seek: handler.seek);
    handler.library = this;
    actions.playing = () => _currentKey;
    // The system's view of the queue (Android Auto, lock screens that show it).
    _subs.add(
      db.watchQueue().listen((items) {
        handler.queue.add([for (final i in items) _mediaItem(i)]);
        _queued = [for (final i in items) (i.row.feedUrl, i.row.guid)];
        _updateHasNext();
      }),
    );
    this.chapters.addListener(() {
      final has = this.chapters.value.length > 1;
      if (has == handler.hasChapters) return;
      handler
        ..hasChapters = has
        ..refreshControls();
    });
    _subs.add(handler.player.positionStream.listen(_onPosition));
    _subs.add(
      handler.player.bufferedPositionStream.listen((b) => buffered.value = b),
    );
    _subs.add(handler.player.processingStateStream.listen(_onState));
    _subs.add(handler.player.errorStream.listen(_onError));
    _subs.add(
      handler.player.playingStream.listen((playing) {
        sleep.playing(playing);
        if (playing) {
          if (!_loading) _sessionStart ??= player.position;
        } else {
          unawaited(_savePosition());
          unawaited(_endSession());
        }
      }),
    );
  }

  final PodfreeAudioHandler handler;
  final AppDatabase db;
  final AppSettings settings;
  final EpisodeActions actions;
  final ChapterLoader _chapterLoader;
  late final SkipController skip;

  /// Stops playback after a while, or at the end of the episode.
  late final sleep = SleepTimer(pause: handler.pause, setFade: handler.setFade);

  /// Chapters of the loaded episode (empty: none, or not loaded yet).
  final chapters = ValueNotifier<List<Chapter>>(const []);

  final _nowPlaying = StreamController<NowPlaying?>.broadcast();
  final List<StreamSubscription<Object?>> _subs = [];
  NowPlaying? _current;
  List<EpisodeKey> _queued = const [];
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  /// Counts calls of [playEpisode]: only the latest one goes through.
  int _loads = 0;

  /// Whether the last [playEpisode] was asked to play, for trying again.
  bool _playAsked = false;

  /// Per episode, the address being streamed when it isn't the first one to
  /// try ([linksToTry]); forgotten when none worked.
  final _links = <(String, String), String>{};

  String _linkFor(Episode e) {
    final links = linksToTry(e.audioUrl, settings.trackerLinks);
    final chosen = _links[(e.feedUrl, e.guid)];
    return chosen != null && links.contains(chosen) ? chosen : links.first;
  }

  /// [current] is being loaded: until it has, the player's position, length
  /// and state can still be the previous episode's.
  bool _loading = false;

  /// Why [current] isn't playing (null: nothing went wrong).
  final failure = ValueNotifier<PlaybackFailure?>(null);

  /// The audio's length; before it has loaded, the feed's word for it.
  Duration? get duration => _fileDuration ?? _current?.episode.duration;

  Duration? get _fileDuration =>
      _loading || failure.value != null ? null : player.duration;

  /// How long an error gets to pass by itself (see [_onError]).
  @visibleForTesting
  static Duration errorGrace = const Duration(seconds: 2);
  Timer? _errorCheck;

  /// Playback position, for widgets that repaint on it without rebuilding.
  final position = ValueNotifier<Duration>(Duration.zero);

  /// How far the audio is buffered.
  final buffered = ValueNotifier<Duration>(Duration.zero);

  /// [position] in whole seconds: for text, which only changes once a second.
  final second = ValueNotifier<int>(0);

  AudioPlayer get player => handler.player;
  NowPlaying? get current => _current;
  EpisodeKey? get currentKey => _currentKey;
  EpisodeKey? get _currentKey {
    final e = _current?.episode;
    return e == null ? null : (e.feedUrl, e.guid);
  }

  Stream<NowPlaying?> get nowPlaying => _nowPlaying.stream;

  /// Applies saved settings; call once at startup.
  void init() {
    for (final c in SegmentCategory.values) {
      skip.setMode(c, settings.skipMode(c));
    }
    handler
      ..skipBack = settings.skipBack
      ..skipForward = settings.skipForward
      ..buttons = settings.mediaButtons
      ..refreshControls();
    unawaited(player.setSpeed(settings.speed));
  }

  /// Loads (paused) the episode that was in the player when the app closed.
  Future<void> restore() async {
    final k = settings.lastEpisode;
    if (k == null || _current != null) return;
    final row = await db.episode(k.$1, k.$2);
    if (row == null) return;
    if (row.played) {
      // Closed right at its end, before the rules for played episodes ran. (An
      // old one being played again is somewhere else.)
      final length = row.durationMs;
      if (length != null && length - row.positionMs < _atEnd.inMilliseconds) {
        await actions.playedAlready([k]);
      }
      return;
    }
    await playEpisode(row.toEpisode(), play: false);
  }

  /// The system media controls' buttons.
  Future<void> setMediaButtons(ControlLayout layout) async {
    await settings.setMediaButtons(layout);
    handler
      ..buttons = layout
      ..refreshControls();
  }

  void _updateHasNext() {
    final cur = _currentKey;
    final has = _queued.any((k) => k != cur);
    if (has == handler.hasNext) return;
    handler
      ..hasNext = has
      ..refreshControls();
  }

  /// Volume normalisation for the loaded episode: its own loudness, else its
  /// podcast's typical loudness, else none.
  Future<void> _applyGain() async {
    final e = _current?.episode;
    if (e == null) return;
    final on = EffectivePrefs(settings, _overrides).normalizeVolume;
    double? lufs;
    if (on) {
      lufs =
          (await db.episode(e.feedUrl, e.guid))?.loudness ??
          await db.feedLoudness(e.feedUrl);
    }
    await handler.setGain(on ? normalizationGain(lufs) : 0);
  }

  /// Playback speed, remembered: as the podcast's own speed if it has one,
  /// else as the app-wide default.
  Future<void> setSpeed(double speed) async {
    await player.setSpeed(speed);
    final e = _current?.episode;
    if (e != null && _overrides.speed != null) {
      _overrides = _overrides.copyWith(speed: () => speed);
      await db.setPrefs(e.feedUrl, _overrides);
    } else {
      await settings.setSpeed(speed);
    }
  }

  /// Notes listening sessions for the sync server (set when sync exists).
  SyncRecorder? recorder;

  /// Where the current listening session started (null: not playing).
  Duration? _sessionStart;

  Future<void> _endSession() async {
    final start = _sessionStart, key = _currentKey;
    _sessionStart = null;
    if (start == null || key == null) return;
    await recorder?.played(
      key,
      started: start.inSeconds,
      position: player.position.inSeconds,
      total: player.duration?.inSeconds,
    );
  }

  /// The loaded podcast's own settings (none when nothing is loaded).
  PodcastPrefs _overrides = PodcastPrefs.none;

  /// Sets the app-wide skip mode; the loaded episode follows unless its
  /// podcast overrides that category.
  Future<void> setSkipMode(SegmentCategory c, SkipMode mode) async {
    await settings.setSkipMode(c, mode);
    _applyPrefs();
  }

  /// Re-reads the loaded podcast's settings (after they were edited).
  Future<void> reloadPrefs() async {
    final e = _current?.episode;
    _overrides = e == null ? PodcastPrefs.none : await db.prefs(e.feedUrl);
    _applyPrefs();
    await player.setSpeed(EffectivePrefs(settings, _overrides).speed);
    await _applyGain();
  }

  void _applyPrefs() {
    final p = EffectivePrefs(settings, _overrides);
    for (final c in SegmentCategory.values) {
      skip.setMode(c, p.skipMode(c));
    }
  }

  /// Loads [episode] at its saved position and plays it (or not, [play]). The
  /// episode goes to the front of the queue while it's loaded.
  ///
  /// It's shown as the current one from the start. If it can't be loaded it
  /// stays so, with the reason in [failure]; pressing play tries again.
  Future<void> playEpisode(Episode episode, {bool play = true}) async {
    final before = _currentKey;
    await _load(episode, play: play);
    if (before != null && before != _currentKey) {
      await actions.leftPlayer(before);
    }
  }

  Future<void> _load(Episode episode, {required bool play}) async {
    final load = ++_loads;
    _playAsked = play;
    await _savePosition();
    await _endSession();
    final key = (episode.feedUrl, episode.guid);
    await settings.setLastEpisode(key);
    if (_queued.firstOrNull != key) await db.enqueue([key], next: true);
    final row = await db.episode(episode.feedUrl, episode.guid);
    final podcast = await db.podcast(episode.feedUrl);
    final ep = row?.toEpisode() ?? episode;
    _overrides = await db.prefs(ep.feedUrl);
    _applyPrefs();
    final speed = EffectivePrefs(settings, _overrides).speed;
    if (player.speed != speed) await player.setSpeed(speed);
    final restart = row?.played ?? false;
    final start = restart
        ? Duration.zero
        : Duration(milliseconds: row?.positionMs ?? 0);
    final item = MediaItem(
      id: '${ep.feedUrl}\n${ep.guid}',
      title: ep.title,
      album: podcast?.title,
      artist: podcast?.author,
      artUri: await _artUri(ep.artworkUrl ?? podcast?.artworkUrl),
    );
    // Another one was chosen meanwhile.
    if (load != _loads) return;
    _loading = true;
    _errorCheck?.cancel();
    failure.value = null;
    handler.retry = null;
    Future<void> show(Duration? duration) => _applySegments(
      ep,
      podcast?.title ?? '',
      duration,
      podcastArtwork: podcast?.artworkUrl,
    );
    _current = NowPlaying(
      episode: ep,
      podcastTitle: podcast?.title ?? '',
      segments: const [],
      podcastArtwork: podcast?.artworkUrl,
    );
    _showPosition(start);
    await show(null);
    _updateHasNext();
    _loadChapters(ep);
    try {
      final source = ep.localPath != null
          ? await localFileUri(ep.localPath!)
          : loadable(Uri.parse(_linkFor(ep)));
      if (load != _loads) return;
      final duration = await handler.load(
        item,
        source,
        initialPosition: start,
        // Restoring at startup: don't fetch a stream until it's played.
        preload: play || ep.localPath != null,
      );
      if (load != _loads) return;
      // Slower than [_onError] had patience for.
      failure.value = null;
      handler.retry = null;
      // It kept playing from one episode to the next.
      if (player.playing) _sessionStart ??= start;
      await show(duration);
    } on PlayerInterruptedException {
      return; // stopped, or another one was chosen
    } on Object catch (e) {
      if (load == _loads) _failed(e);
      return;
    } finally {
      if (load == _loads) _loading = false;
    }
    await _applyGain();
    // just_audio's play() completes only when playback stops: don't wait.
    if (play) unawaited(handler.play());
  }

  /// Desktop players also report what they get over (a damaged frame, a dropped
  /// connection), and there a load that fails never ends: this is the only sign.
  /// So it counts if, a moment later, the episode still hasn't loaded or moved.
  void _onError(PlayerException error) {
    if (failure.value != null || (_errorCheck?.isActive ?? false)) return;
    final load = _loads, at = player.position;
    _errorCheck = Timer(errorGrace, () {
      if (load != _loads) return;
      if (_loading || player.position == at) _failed(error);
    });
  }

  /// [current] can't be played, or stopped because of an error.
  void _failed(Object error) {
    final ep = _current?.episode;
    if (ep == null || failure.value != null) return;
    final key = (ep.feedUrl, ep.guid);
    if (ep.localPath == null) {
      final links = linksToTry(ep.audioUrl, settings.trackerLinks);
      final i = links.indexOf(_linkFor(ep));
      if (i + 1 < links.length) {
        debugPrint(
          'Could not play "${ep.title}" ($error), trying its other address',
        );
        _links[key] = links[i + 1];
        unawaited(playEpisode(ep, play: _playAsked || player.playing));
        return;
      }
      _links.remove(key); // the next try starts from the first again
    }
    debugPrint('Could not play "${ep.title}" ($error)');
    failure.value = PlaybackFailure(ep);
    handler.retry = () => playEpisode(ep);
    _loading = false;
    unawaited(player.pause());
  }

  /// The cached file if there is one (the notification then needn't fetch it).
  static Future<Uri?> _artUri(String? url) async {
    if (url == null) return null;
    final f = ArtworkCache.instance?.fileFor(url);
    if (f != null && await f.exists()) return Uri.file(f.path);
    return Uri.tryParse(url);
  }

  /// In the background: playback never waits for chapters.
  void _loadChapters(Episode ep) {
    chapters.value = const [];
    unawaited(
      _chapterLoader.load(ep).then((c) {
        final cur = _current?.episode;
        if (cur?.feedUrl == ep.feedUrl && cur?.guid == ep.guid) {
          chapters.value = c;
        }
      }),
    );
  }

  /// Call when an episode's stored segments changed (key: `feedUrl\nguid`).
  void onSegmentsChanged(String episodeKey) {
    final cur = _current;
    if (cur != null &&
        '${cur.episode.feedUrl}\n${cur.episode.guid}' == episodeKey) {
      // A finished analysis also measured the loudness.
      unawaited(reloadSegments().then((_) => _applyGain()));
    }
  }

  /// Recomputes the segments in effect, e.g. after an analysis.
  Future<void> reloadSegments() async {
    final cur = _current;
    if (cur == null) return;
    await _applySegments(
      cur.episode,
      cur.podcastTitle,
      cur.duration ?? _fileDuration,
      keepUndo: true,
      podcastArtwork: cur.podcastArtwork,
    );
  }

  /// Marks stretches of the playing episode as ad / not an ad (applied in
  /// order) and returns their ids, for [unmark].
  Future<List<int>> mark(List<(Duration, Duration, MarkLabel)> ranges) async {
    final cur = _current;
    if (cur == null || ranges.isEmpty) return const [];
    final ep = cur.episode;
    final row = await db.episode(ep.feedUrl, ep.guid);
    final fileDuration = cur.duration ?? _fileDuration;
    final ids = await db.addMarks(
      [
        for (final (start, end, label) in ranges)
          AdMark(
            feedUrl: ep.feedUrl,
            guid: ep.guid,
            start: start,
            end: end,
            label: label,
            fileDuration: fileDuration,
            modelId: row?.analyzedModel,
          ),
      ],
      podcastTitle: cur.podcastTitle,
      episodeTitle: ep.title,
      audioUrl: ep.audioUrl,
    );
    if (identical(_current?.episode, ep)) await reloadSegments();
    return ids;
  }

  /// Answers a question: an ad (skipped from now on, and skipped now if
  /// playing inside it) or not.
  Future<List<int>> answer(SkipSegment question, {required bool ad}) async {
    final ids = await mark([
      (question.start, question.end, ad ? MarkLabel.ad : MarkLabel.notAd),
    ]);
    if (ad) await skip.onPosition(player.position);
    return ids;
  }

  /// Takes back marks made with [mark].
  Future<void> unmark(List<int> ids) async {
    await db.deleteMarks(ids);
    await reloadSegments();
  }

  Future<void> _applySegments(
    Episode ep,
    String podcastTitle,
    Duration? duration, {
    bool keepUndo = false,
    String? podcastArtwork,
  }) async {
    final stored = await db.segmentsFor(ep.feedUrl, ep.guid);
    final marks = [
      for (final mk in await db.marksFor(ep.feedUrl, ep.guid))
        if (mk.fits(duration)) mk,
    ];
    final segs = applyMarks([
      for (final s in stored)
        if (s.source != SegmentSource.question) s,
    ], marks);
    final questions = [
      for (final q in stored)
        if (q.source == SegmentSource.question &&
            !marks.any((mk) => mk.start < q.end && q.start < mk.end))
          q,
    ];
    if (keepUndo) {
      skip.segments = segs;
    } else {
      skip.reset(segs);
    }
    skip.questions = questions;
    _current = NowPlaying(
      episode: ep,
      podcastTitle: podcastTitle,
      segments: segs,
      questions: questions,
      duration: duration,
      podcastArtwork: podcastArtwork,
    );
    _nowPlaying.add(_current);
  }

  void _showPosition(Duration position) {
    this.position.value = position;
    second.value = position.inSeconds;
  }

  void _onPosition(Duration position) {
    // Not this episode's position.
    if (_loading || failure.value != null) return;
    // Some players go back to 0 when the audio ends.
    if (position == Duration.zero &&
        player.processingState == ProcessingState.completed) {
      return;
    }
    _showPosition(position);
    if (_current == null) return;
    unawaited(skip.onPosition(position));
    if (DateTime.now().difference(_lastSave) > const Duration(seconds: 10)) {
      unawaited(_savePosition());
    }
  }

  void _onState(ProcessingState state) {
    if (state == ProcessingState.completed &&
        !_loading &&
        failure.value == null) {
      unawaited(_cutShort ? _interrupted() : _finished());
    }
  }

  /// A stream that "ended" well before its end: desktop players say so when the
  /// connection is lost. Ending there twice, it's the length that's wrong.
  bool get _cutShort {
    final ep = _current?.episode, d = _fileDuration;
    if (ep == null || ep.isDownloaded || d == null) return false;
    final at = position.value, left = d - at, last = _cutAt;
    return left > const Duration(seconds: 30) &&
        left > d * 0.05 &&
        !(last != null &&
            last.$1 == _currentKey &&
            (last.$2 - at).abs() < const Duration(seconds: 5));
  }

  (EpisodeKey?, Duration)? _cutAt;

  Future<void> _interrupted() async {
    final key = _currentKey, at = position.value;
    if (key == null) return;
    _cutAt = (key, at);
    _failed('ended at $at');
    await db.savePosition(key.$1, key.$2, at);
  }

  /// The episode played to its end: it's done, and (if enabled) the next one in
  /// the queue starts.
  Future<void> _finished() async {
    final cur = _currentKey;
    if (cur == null) return;
    await _savePosition(played: true);
    // With the sleep timer at "end of episode", the next one loads paused.
    await _advance(
      done: cur,
      autoplay: settings.autoPlayNext,
      play: !sleep.episodeEnded(),
    );
  }

  /// The first queued episode other than the one loaded.
  Future<EpisodeRow?> _nextInQueue() async {
    final cur = _currentKey;
    for (final k in await db.queueKeys()) {
      if (k == cur) continue;
      final row = await db.episode(k.$1, k.$2);
      if (row != null) return row;
    }
    return null;
  }

  /// Marks [done] played (if given) and moves to the next queued episode. A
  /// finished episode's download is deleted (if set) once it's no longer loaded.
  Future<void> _advance({
    EpisodeKey? done,
    bool autoplay = true,
    bool play = true,
  }) async {
    if (done != null) await actions.markPlayed([done]);
    final next = autoplay ? await _nextInQueue() : null;
    if (next != null) {
      await playEpisode(next.toEpisode(), play: play);
    } else if (done != null && settings.deletePlayed) {
      // Nothing to move on to: unload, so the file can go.
      await handler.stop();
      handler.retry = null;
      failure.value = null;
      _current = null;
      _nowPlaying.add(null);
      chapters.value = const [];
      await settings.setLastEpisode(null);
      await actions.leftPlayer(done);
    }
  }

  // ---- MediaLibrary (system media session) ---------------------------------

  /// Next in the queue. With at most the "almost done" share left (settings),
  /// the current episode counts as finished.
  @override
  Future<void> skipToNext() async {
    final cur = _currentKey;
    final d = _fileDuration;
    final share = settings.almostDone;
    final almostDone =
        cur != null &&
        share > 0 &&
        d != null &&
        d > Duration.zero &&
        (d - player.position).inMilliseconds <= d.inMilliseconds * share;
    if (!almostDone && await _nextInQueue() == null) return;
    await _savePosition();
    // Skipped unfinished: to the back of the queue, so "next" moves on through
    // the queue instead of bouncing between two episodes.
    if (!almostDone && cur != null) await db.enqueue([cur]);
    await _advance(done: almostDone ? cur : null);
  }

  /// To the start of this chapter (or the previous one, within its first 3 s);
  /// without chapters, to the start of the episode.
  @override
  Future<void> previous() async {
    final c = chapters.value;
    final pos = player.position;
    final i = chapterAt(c, pos);
    if (i < 0) return handler.seek(Duration.zero);
    if (pos - c[i].start > const Duration(seconds: 3) || i == 0) {
      return handler.seek(c[i].start);
    }
    return handler.seek(c[i - 1].start);
  }

  @override
  Future<void> nextChapter() async {
    final c = chapters.value;
    final i = chapterAt(c, player.position);
    if (i + 1 < c.length) await handler.seek(c[i + 1].start);
  }

  static const _queueId = 'queue', _newId = 'new', _downloadsId = 'downloads';

  @override
  Future<List<MediaItem>> children(String parentId) async => switch (parentId) {
    AudioService.browsableRootId => const [
      MediaItem(id: _queueId, title: 'Queue', playable: false),
      MediaItem(id: _newId, title: 'New', playable: false),
      MediaItem(id: _downloadsId, title: 'Downloaded', playable: false),
    ],
    // What to offer for "resume" (e.g. when a car connects).
    AudioService.recentRootId => [?handler.mediaItem.value],
    _queueId => (await db.watchQueue().first).map(_mediaItem).toList(),
    _newId => (await db.watchNew().first).map(_mediaItem).toList(),
    _downloadsId => (await db.downloaded()).map(_mediaItem).toList(),
    _ => const [],
  };

  @override
  Future<void> playFromMediaId(String mediaId) async {
    final parts = mediaId.split('\n');
    if (parts.length != 2) return;
    final row = await db.episode(parts[0], parts[1]);
    if (row != null) await playEpisode(row.toEpisode());
  }

  static MediaItem _mediaItem(EpisodeItem i) => MediaItem(
    id: i.key,
    title: i.row.title,
    album: i.podcastTitle,
    duration: i.row.durationMs == null
        ? null
        : Duration(milliseconds: i.row.durationMs!),
    artUri: switch (i.row.artworkUrl ?? i.podcastArtwork) {
      final String u => Uri.tryParse(u),
      null => null,
    },
    playable: true,
  );

  /// Rewind / fast-forward steps.
  Future<void> setSkipIntervals({Duration? back, Duration? forward}) async {
    if (back != null) {
      handler.skipBack = back;
      await settings.setSkipBack(back);
    }
    if (forward != null) {
      handler.skipForward = forward;
      await settings.setSkipForward(forward);
    }
    handler.refreshControls(); // the buttons show the steps
  }

  /// With less than this left, an episode counts as played.
  static const _atEnd = Duration(seconds: 30);

  Future<void> _savePosition({bool? played}) async {
    final cur = _current;
    if (cur == null || _loading || failure.value != null) return;
    _lastSave = DateTime.now();
    final pos = player.position;
    final d = player.duration;
    // (Desktop: 0 long after an error.)
    final nearEnd = d != null && d > Duration.zero && d - pos < _atEnd;
    if (nearEnd) actions.finishedInPlayer(_currentKey!);
    await db.savePosition(
      cur.episode.feedUrl,
      cur.episode.guid,
      pos,
      played: played ?? (nearEnd ? true : null),
    );
  }

  Future<void> dispose() async {
    await _savePosition();
    for (final s in _subs) {
      await s.cancel();
    }
    await skip.dispose();
    sleep.dispose();
    _chapterLoader.dispose();
    chapters.dispose();
    _errorCheck?.cancel();
    failure.dispose();
    position.dispose();
    buffered.dispose();
    second.dispose();
    await _nowPlaying.close();
  }
}
