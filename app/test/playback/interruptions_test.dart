import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/playback/audio_handler.dart';
import 'package:podfree/playback/interruptions.dart';

class _Player extends Mock implements AudioPlayer {}

void main() {
  late _Player audio;
  late PodfreeAudioHandler handler;
  late StreamController<AudioInterruptionEvent> events;
  late StreamController<void> noisy;
  late Interruptions interruptions;
  var playing = true;
  var position = const Duration(minutes: 10);
  var volume = 1.0;
  var now = DateTime(2026);
  var duck = DuckBehavior.pause;

  setUp(() {
    playing = true;
    position = const Duration(minutes: 10);
    volume = 1.0;
    duck = DuckBehavior.pause;
    audio = _Player();
    when(() => audio.playbackEventStream)
        .thenAnswer((_) => const Stream.empty());
    when(() => audio.playing).thenAnswer((_) => playing);
    when(() => audio.position).thenAnswer((_) => position);
    when(() => audio.duration).thenReturn(const Duration(hours: 1));
    when(audio.play).thenAnswer((_) async => playing = true);
    when(audio.pause).thenAnswer((_) async => playing = false);
    when(() => audio.seek(any())).thenAnswer((inv) async {
      position = inv.positionalArguments.first as Duration;
    });
    when(() => audio.setVolume(any())).thenAnswer((inv) async {
      volume = inv.positionalArguments.single as double;
    });
    handler = PodfreeAudioHandler(audio);
    events = StreamController();
    noisy = StreamController();
    interruptions = Interruptions(
      handler: handler,
      events: events.stream,
      becomingNoisy: noisy.stream,
      duckBehavior: () => duck,
      clock: () => now,
    );
  });
  tearDown(() => interruptions.dispose());

  Future<void> send(bool begin, AudioInterruptionType t) async {
    events.add(AudioInterruptionEvent(begin, t));
    await pumpEventQueue();
  }

  test('a call pauses; after it, playback resumes a little earlier', () async {
    await send(true, AudioInterruptionType.pause);
    expect(playing, isFalse);
    now = now.add(const Duration(minutes: 2));
    await send(false, AudioInterruptionType.pause);
    expect(playing, isTrue);
    expect(position, const Duration(minutes: 9, seconds: 57));
  });

  test('a short interruption resumes where it was', () async {
    await send(true, AudioInterruptionType.pause);
    now = now.add(const Duration(seconds: 2));
    await send(false, AudioInterruptionType.pause);
    expect(playing, isTrue);
    expect(position, const Duration(minutes: 10));
  });

  test('navigation pauses speech by default, or lowers it', () async {
    await send(true, AudioInterruptionType.duck);
    expect(playing, isFalse);
    await send(false, AudioInterruptionType.duck);
    expect(playing, isTrue);

    duck = DuckBehavior.lower;
    await handler.setGain(-6); // normalisation must survive the duck
    final normal = volume;
    await send(true, AudioInterruptionType.duck);
    expect(playing, isTrue);
    expect(volume, closeTo(normal / 4, 1e-9));
    await send(false, AudioInterruptionType.duck);
    expect(volume, normal);
  });

  test('paused by the listener meanwhile: stays paused', () async {
    await send(true, AudioInterruptionType.pause);
    await handler.pause(); // e.g. from the notification during the call
    await send(false, AudioInterruptionType.pause);
    expect(playing, isFalse);
  });

  test('not playing when it starts: nothing to resume', () async {
    playing = false;
    await send(true, AudioInterruptionType.pause);
    await send(false, AudioInterruptionType.pause);
    expect(playing, isFalse);
  });

  test('unplugged headphones pause, and nothing resumes later', () async {
    noisy.add(null);
    await pumpEventQueue();
    expect(playing, isFalse);
    await send(false, AudioInterruptionType.pause);
    expect(playing, isFalse);
  });
}
