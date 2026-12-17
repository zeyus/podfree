import 'dart:async';

import 'package:audio_session/audio_session.dart';

import '../domain/duck_behavior.dart';
import 'audio_handler.dart';

export '../domain/duck_behavior.dart';

/// Calls, alarms, navigation prompts, unplugged headphones: pauses and resumes
/// around them (instead of just_audio's built-in handling, which doubles the
/// volume after a duck and so undoes normalisation).
class Interruptions {
  Interruptions({
    required this.handler,
    required Stream<AudioInterruptionEvent> events,
    required Stream<void> becomingNoisy,
    required this.duckBehavior,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now {
    handler.onUserPlayPause = forget;
    _subs
      ..add(events.listen(_onEvent))
      // Headphones unplugged / Bluetooth gone: never blast the speaker.
      ..add(becomingNoisy.listen((_) => _pause(resumeLater: false)));
  }

  /// Sets up the platform audio session as spoken audio (iOS "spoken audio"
  /// mode, Android speech attributes that pause rather than duck), then
  /// handles its events.
  static Future<Interruptions> start(
    PodfreeAudioHandler handler, {
    required DuckBehavior Function() duckBehavior,
  }) async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    return Interruptions(
      handler: handler,
      events: session.interruptionEventStream,
      becomingNoisy: session.becomingNoisyEventStream,
      duckBehavior: duckBehavior,
    );
  }

  final PodfreeAudioHandler handler;
  final DuckBehavior Function() duckBehavior;
  final DateTime Function() _now;
  final _subs = <StreamSubscription<Object?>>[];

  /// Paused by an interruption (not by the listener), and since when.
  DateTime? _pausedAt;
  bool _ducked = false;

  /// After a pause at least this long, resuming steps back [rewind], so the
  /// sentence that was cut off is heard again.
  static const longPause = Duration(seconds: 5);
  static const rewind = Duration(seconds: 3);

  Future<void> _onEvent(AudioInterruptionEvent e) async {
    final duck = e.type == AudioInterruptionType.duck;
    if (e.begin) {
      if (duck && duckBehavior() == DuckBehavior.lower) {
        if (handler.player.playing) {
          _ducked = true;
          await handler.duck(true);
        }
      } else {
        await _pause(resumeLater: true);
      }
      return;
    }
    if (_ducked) {
      _ducked = false;
      await handler.duck(false);
    }
    final since = _pausedAt;
    _pausedAt = null;
    // `unknown` endings (iOS without "should resume") stay paused.
    if (since == null || e.type == AudioInterruptionType.unknown) return;
    if (_now().difference(since) >= longPause) {
      final p = handler.player.position - rewind;
      await handler.seek(p < Duration.zero ? Duration.zero : p);
    }
    unawaited(handler.player.play()); // completes when playback stops
  }

  Future<void> _pause({required bool resumeLater}) async {
    if (!handler.player.playing) return;
    _pausedAt = resumeLater ? _now() : null;
    await handler.player.pause();
  }

  /// The listener pressed play or pause meanwhile: don't resume on their behalf.
  void forget() => _pausedAt = null;

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
  }
}
