import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/playback/sleep_timer.dart';

void main() {
  late List<String> log;
  late List<double> fades;
  SleepTimer make() {
    log = [];
    fades = [];
    return SleepTimer(
      pause: () async => log.add('pause'),
      setFade: (f) async => fades.add(f),
    );
  }

  test('counts down only while playing, fades, then pauses', () {
    fakeAsync((t) {
      final s = make()..start(const Duration(minutes: 1));
      t.elapse(const Duration(minutes: 5)); // not playing: nothing used
      expect(s.state.value!.remaining, const Duration(minutes: 1));
      s.playing(true);
      t.elapse(const Duration(seconds: 30));
      expect(s.state.value!.remaining, const Duration(seconds: 30));
      s.playing(false); // e.g. a call
      t.elapse(const Duration(minutes: 10));
      expect(s.state.value!.remaining, const Duration(seconds: 30));
      s.playing(true);
      t.elapse(const Duration(seconds: 25));
      expect(fades, isNotEmpty);
      expect(fades.last, lessThan(1));
      expect(log, isEmpty);
      t.elapse(const Duration(seconds: 5));
      expect(log, ['pause']);
      expect(fades.last, 1); // back to full volume for next time
      expect(s.state.value, isNull);
    });
  });

  test('extend, cancel', () {
    fakeAsync((t) {
      final s = make()..start(const Duration(minutes: 1));
      s.playing(true);
      t.elapse(const Duration(seconds: 55));
      s.extend(const Duration(minutes: 5));
      expect(s.state.value!.remaining, const Duration(minutes: 5, seconds: 5));
      expect(fades.last, 1);
      s.cancel();
      t.elapse(const Duration(hours: 1));
      expect(log, isEmpty);
      expect(s.state.value, isNull);
    });
  });

  test('end of episode: stops once, then off', () {
    final s = make();
    expect(s.episodeEnded(), isFalse);
    s.endOfEpisode();
    expect(s.state.value!.endOfEpisode, isTrue);
    expect(s.episodeEnded(), isTrue);
    expect(s.state.value, isNull);
    expect(s.episodeEnded(), isFalse);
  });
}
