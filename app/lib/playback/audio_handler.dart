import 'dart:async';

import 'dart:io' show Platform;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_audio/just_audio.dart';

import '../domain/loudness.dart';
import '../domain/control_buttons.dart';

/// What the system media session asks of the app beyond play/pause/seek: next
/// and previous, and the browse tree (Android Auto, Wear, car head units).
abstract interface class MediaLibrary {
  /// The next episode in the queue.
  Future<void> skipToNext();

  /// The next chapter, if the episode has chapters (else does nothing).
  Future<void> nextChapter();

  /// The start of this chapter, the previous one (within its first seconds),
  /// or the start of the episode.
  Future<void> previous();

  Future<List<MediaItem>> children(String parentId);

  Future<void> playFromMediaId(String mediaId);
}

/// Bridges just_audio to the system media session: Android notification, lock
/// screen and Android Auto, iOS/macOS Now Playing, Linux MPRIS, Windows SMTC,
/// headset and keyboard media keys.
class PodfreeAudioHandler extends BaseAudioHandler with SeekHandler {
  PodfreeAudioHandler([AudioPlayer? player, this.enhancer])
    : player = player ?? _newPlayer(enhancer) {
    // A plain listener, not pipe(): refreshControls() adds to playbackState too,
    // and a piped subject refuses that.
    this.player.playbackEventStream.listen(
      (e) => playbackState.add(_transform(e)),
      onError: playbackState.addError,
    );
  }

  /// On Android, with a loudness enhancer for normalisation boosts.
  factory PodfreeAudioHandler.platform() {
    final enhancer = !kIsWeb && Platform.isAndroid
        ? AndroidLoudnessEnhancer()
        : null;
    return PodfreeAudioHandler(null, enhancer);
  }

  static AudioPlayer _newPlayer(AndroidLoudnessEnhancer? e) => AudioPlayer(
    // Interruptions (calls, navigation, unplugging) are handled by
    // `Interruptions`; just_audio's own doubles the volume after a duck.
    handleInterruptions: false,
    audioPipeline: e == null ? null : AudioPipeline(androidAudioEffects: [e]),
  );

  final AudioPlayer player;

  /// Boosts quiet shows (Android only); elsewhere they can only be cut.
  final AndroidLoudnessEnhancer? enhancer;

  /// Set by the player service once it exists.
  MediaLibrary? library;

  /// Rewind / fast-forward steps (from settings).
  Duration skipBack = const Duration(seconds: 15);
  Duration skipForward = const Duration(seconds: 30);

  /// Which buttons the system controls show (from settings).
  ControlLayout buttons = const ControlLayout();

  /// Whether "next episode" and "next chapter" can do anything right now.
  bool hasNext = false;
  bool hasChapters = false;

  /// Re-sends the controls after [buttons], [hasNext], [hasChapters] or the
  /// skip steps changed.
  void refreshControls() => playbackState.add(_transform(player.playbackEvent));

  /// Volume normalisation: cuts through the volume, boosts (Android) through
  /// the loudness enhancer.
  Future<void> setGain(double db) async {
    final g = applyGain(db, canBoost: enhancer != null);
    _gainVolume = g.volume;
    await _applyVolume();
    final e = enhancer;
    if (e != null) {
      await e.setTargetGain(g.boostDb);
      await e.setEnabled(g.boostDb > 0);
    }
  }

  double _gainVolume = 1, _duckFactor = 1, _fadeFactor = 1;

  Future<void> _applyVolume() =>
      player.setVolume(_gainVolume * _duckFactor * _fadeFactor);

  /// Quieter while another app speaks (when set to keep playing).
  Future<void> duck(bool on) {
    _duckFactor = on ? 0.25 : 1;
    return _applyVolume();
  }

  /// The sleep timer's fade out (1 = full volume).
  Future<void> setFade(double f) {
    _fadeFactor = f.clamp(0, 1);
    return _applyVolume();
  }

  /// Called when the listener presses play or pause (any surface).
  void Function()? onUserPlayPause;

  /// Set when the episode couldn't be played: what [play] does instead.
  Future<void> Function()? retry;

  /// What [load] left for [play] to fetch (preload: false).
  AudioSource? _waiting;

  /// just_audio (0.10.6) stays on "loading" for good if a load is replaced
  /// while its native player is still being made (the first one, or after an
  /// error). So the next load waits for this: the last one has ended, or had a
  /// second, which is plenty for that.
  Future<void> _settled = Future.value();
  int _loads = 0;

  Future<T> _settling<T>(Future<T> load) {
    final done = Completer<void>();
    void end() => done.isCompleted ? null : done.complete();
    final timer = Timer(const Duration(seconds: 1), end);
    _settled = done.future;
    return load.whenComplete(() {
      timer.cancel();
      end();
    });
  }

  /// Throws [PlayerInterruptedException] if another load comes after it.
  Future<Duration?> load(
    MediaItem item,
    Uri source, {
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    final load = ++_loads;
    mediaItem.add(item);
    await _settled;
    if (load != _loads) throw PlayerInterruptedException('replaced');
    final audio = AudioSource.uri(source, tag: item);
    _waiting = preload ? null : audio;
    final duration = await _settling(
      player.setAudioSource(
        audio,
        initialPosition: initialPosition,
        preload: preload,
      ),
    );
    // Until it has loaded, the player says it's at 0, and that would be shown
    // and saved. A seek moves it there, and fetches nothing.
    if (!preload && initialPosition > Duration.zero) {
      await player.seek(initialPosition);
    }
    if (duration != null) mediaItem.add(item.copyWith(duration: duration));
    return duration;
  }

  @override
  Future<void> play() async {
    onUserPlayPause?.call();
    if (retry case final again?) return again();
    final audio = _waiting;
    if (audio != null) {
      _waiting = null;
      // just_audio forgets where to start after a seek made before loading.
      await player.setAudioSource(
        audio,
        initialPosition: player.position,
        preload: false,
      );
      // Fetches it, with a new native player.
      unawaited(
        _settling(
          player.processingStateStream
              .firstWhere((s) => s == ProcessingState.ready)
              .then<void>((_) {}, onError: (_) {}),
        ),
      );
    }
    return player.play();
  }

  @override
  Future<void> pause() {
    onUserPlayPause?.call();
    return player.pause();
  }

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> rewind() => seek(_clamp(player.position - skipBack));

  @override
  Future<void> fastForward() => seek(_clamp(player.position + skipForward));

  @override
  Future<void> skipToNext() async => library?.skipToNext();

  @override
  Future<void> skipToPrevious() async => library?.previous();

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) =>
      switch (ControlButton.parse(name)) {
        ControlButton.next => skipToNext(),
        ControlButton.previous => skipToPrevious(),
        ControlButton.nextChapter => library?.nextChapter() ?? Future.value(),
        ControlButton.back => rewind(),
        ControlButton.forward => fastForward(),
        null => super.customAction(name, extras),
      };

  @override
  Future<void> setSpeed(double speed) => player.setSpeed(speed);

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async => await library?.children(parentMediaId) ?? const [];

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async => library?.playFromMediaId(mediaId);

  /// Swiping the app away on Android stops playback only when paused.
  @override
  Future<void> onTaskRemoved() async {
    if (!player.playing) await stop();
  }

  Duration _clamp(Duration t) {
    final d = player.duration;
    if (t < Duration.zero) return Duration.zero;
    if (d != null && t > d) return d;
    return t;
  }

  bool _available(ControlButton b) => switch (b) {
    ControlButton.next => hasNext,
    ControlButton.nextChapter => hasChapters,
    _ => true,
  };

  /// The control for [b]. In its own slot (left: previous, right: next) a
  /// standard action, so Android puts it there and headset buttons map to it;
  /// anywhere else a custom action, which fills the next free slot.
  MediaControl _control(ControlButton b, {bool slot = false}) => switch (b) {
    ControlButton.back => MediaControl(
      androidIcon: _stepIcon('back', skipBack),
      label: 'Back ${skipBack.inSeconds} seconds',
      action: MediaAction.rewind,
    ),
    ControlButton.forward => MediaControl(
      androidIcon: _stepIcon('forward', skipForward),
      label: 'Forward ${skipForward.inSeconds} seconds',
      action: MediaAction.fastForward,
    ),
    ControlButton.previous when slot => MediaControl.skipToPrevious,
    ControlButton.next when slot => MediaControl.skipToNext,
    ControlButton.previous => MediaControl.custom(
      androidIcon: 'drawable/audio_service_skip_previous',
      label: b.label,
      name: b.name,
    ),
    ControlButton.next => MediaControl.custom(
      androidIcon: 'drawable/audio_service_skip_next',
      label: b.label,
      name: b.name,
    ),
    ControlButton.nextChapter => MediaControl.custom(
      androidIcon: 'drawable/pf_next_chapter',
      label: b.label,
      name: b.name,
    ),
  };

  /// Icons with the step in them exist for these; others get the plain one.
  static const _stepIcons = {5, 10, 15, 20, 30, 45, 60, 90, 120};

  static String _stepIcon(String dir, Duration step) {
    final s = step.inSeconds;
    if (_stepIcons.contains(s)) return 'drawable/pf_${dir}_$s';
    return dir == 'back'
        ? 'drawable/audio_service_fast_rewind'
        : 'drawable/audio_service_fast_forward';
  }

  PlaybackState _transform(PlaybackEvent event) {
    final b = buttons;
    final left = _available(b.left) ? _control(b.left, slot: true) : null;
    final right = _available(b.right) ? _control(b.right, slot: true) : null;
    final controls = [
      ?left,
      if (player.playing) MediaControl.pause else MediaControl.play,
      ?right,
      for (final x in b.extras)
        if (_available(x)) _control(x),
    ];
    final playIndex = left == null ? 0 : 1;
    return PlaybackState(
      controls: controls,
      systemActions: {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.playFromMediaId,
        // Only where they are the slot's button: otherwise Android would put
        // them in the slot anyway.
        if (left?.action == MediaAction.skipToPrevious)
          MediaAction.skipToPrevious,
        if (right?.action == MediaAction.skipToNext) MediaAction.skipToNext,
      },
      // The collapsed notification: the buttons either side of play.
      androidCompactActionIndices: [
        if (left != null) 0,
        playIndex,
        if (right != null) playIndex + 1,
      ],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[player.processingState]!,
      playing: player.playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
      queueIndex: event.currentIndex,
    );
  }
}
