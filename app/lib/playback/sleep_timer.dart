import 'dart:async';

import 'package:flutter/foundation.dart';

/// What the sleep timer is waiting for.
@immutable
class SleepState {
  const SleepState.after(Duration this.remaining) : endOfEpisode = false;
  const SleepState.endOfEpisode() : remaining = null, endOfEpisode = true;

  /// Playing time left (it only counts down while playing).
  final Duration? remaining;

  /// Stop when the episode ends instead.
  final bool endOfEpisode;

  @override
  bool operator ==(Object other) =>
      other is SleepState &&
      other.remaining == remaining &&
      other.endOfEpisode == endOfEpisode;

  @override
  int get hashCode => Object.hash(remaining, endOfEpisode);
}

/// Pauses playback after a while (counting only time spent playing, so a
/// pause or a call doesn't use it up), or at the end of the episode. The
/// last [fade] fades out.
class SleepTimer {
  SleepTimer({required this.pause, required this.setFade});

  /// Stops playback when the time is up.
  final Future<void> Function() pause;

  /// Volume factor 0–1 for the fade out.
  final Future<void> Function(double) setFade;

  static const fade = Duration(seconds: 10);
  static const _tick = Duration(milliseconds: 500);

  /// `null` when off.
  final state = ValueNotifier<SleepState?>(null);

  Timer? _ticker;
  bool _playing = false;

  /// Durations offered in the menu.
  static const presets = [
    Duration(minutes: 5),
    Duration(minutes: 10),
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(hours: 1),
    Duration(minutes: 90),
  ];

  void start(Duration d) {
    state.value = SleepState.after(d);
    _run();
  }

  void endOfEpisode() {
    _stopTicking();
    unawaited(setFade(1));
    state.value = const SleepState.endOfEpisode();
  }

  /// More time (on top of what's left).
  void extend(Duration d) {
    final left = state.value?.remaining ?? Duration.zero;
    start(left + d);
    unawaited(setFade(1));
  }

  void cancel() {
    _stopTicking();
    if (state.value != null) unawaited(setFade(1));
    state.value = null;
  }

  /// Tell it whether audio is playing.
  void playing(bool on) {
    _playing = on;
    _run();
  }

  /// The episode ended: true if playback should stop here (the timer was set
  /// to the end of the episode, and is now off).
  bool episodeEnded() {
    if (state.value?.endOfEpisode != true) return false;
    state.value = null;
    return true;
  }

  void _run() {
    final timed = state.value?.remaining != null;
    if (timed && _playing) {
      _ticker ??= Timer.periodic(_tick, (_) => _onTick());
    } else {
      _stopTicking();
    }
  }

  void _stopTicking() {
    _ticker?.cancel();
    _ticker = null;
  }

  Future<void> _onTick() async {
    final left = state.value?.remaining;
    if (left == null) return _stopTicking();
    final now = left - _tick;
    if (now <= Duration.zero) {
      _stopTicking();
      state.value = null;
      await pause();
      await setFade(1);
      return;
    }
    state.value = SleepState.after(now);
    if (now < fade) await setFade(now.inMilliseconds / fade.inMilliseconds);
  }

  void dispose() {
    _stopTicking();
    state.dispose();
  }
}
