import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/playback/skip_controller.dart';

SkipSegment seg(
  int startS,
  int endS, [
  SegmentCategory c = SegmentCategory.sponsor,
  SegmentSource src = SegmentSource.model,
]) => SkipSegment(
  start: Duration(seconds: startS),
  end: Duration(seconds: endS),
  category: c,
  source: src,
);

void main() {
  late List<Duration> seeks;
  late SkipController ctl;

  setUp(() {
    seeks = [];
    ctl = SkipController(seek: (t) async => seeks.add(t));
  });

  tearDown(() => ctl.dispose());

  test('auto mode skips to the end of a segment and reports it', () async {
    ctl.segments = [seg(60, 120)];
    final events = <SkipEvent>[];
    ctl.skipped.listen(events.add);
    await ctl.onPosition(const Duration(seconds: 30));
    expect(seeks, isEmpty);
    await ctl.onPosition(const Duration(seconds: 60, milliseconds: 200));
    expect(seeks, [const Duration(seconds: 120)]);
    await Future<void>.delayed(Duration.zero);
    expect(events.single.to, const Duration(seconds: 120));
  });

  test(
    'back-to-back and overlapping segments are skipped in one jump',
    () async {
      ctl.segments = [
        seg(100, 160), // model: host read
        seg(
          150,
          200,
          SegmentCategory.sponsor,
          SegmentSource.user,
        ), // overlapping mark by the listener
        seg(200, 230, SegmentCategory.selfpromo), // directly after
        seg(400, 430), // separate break
      ];
      await ctl.onPosition(const Duration(seconds: 101));
      expect(seeks, [const Duration(seconds: 230)]);
    },
  );

  test('undo plays the stretch once; it is skipped again later', () async {
    ctl.segments = [seg(60, 120)];
    final events = <SkipEvent>[];
    ctl.skipped.listen(events.add);
    await ctl.onPosition(const Duration(seconds: 61));
    await Future<void>.delayed(Duration.zero);
    // A stale position from before the undo's seek landed changes nothing.
    final undo = ctl.undo(events.single);
    await ctl.onPosition(const Duration(seconds: 123));
    await undo;
    expect(seeks, [const Duration(seconds: 120), const Duration(seconds: 60)]);
    // Plays through the ad...
    for (final s in [60, 61, 90, 119]) {
      await ctl.onPosition(Duration(seconds: s));
    }
    expect(seeks.length, 2);
    // ...and past it; seeking back into it skips again.
    await ctl.onPosition(const Duration(seconds: 121));
    await ctl.onPosition(const Duration(seconds: 70));
    expect(seeks.last, const Duration(seconds: 120));
    expect(seeks.length, 3);
  });

  test('playFrom lets the segments it overlaps play once', () async {
    ctl.segments = [seg(60, 120), seg(300, 330)];
    await ctl.playFrom(
      const Duration(seconds: 57),
      through: const Duration(seconds: 120),
    );
    expect(seeks, [const Duration(seconds: 57)]);
    await ctl.onPosition(const Duration(seconds: 61));
    await ctl.onPosition(const Duration(seconds: 119));
    expect(seeks, hasLength(1), reason: 'listening to the ad');
    await ctl.onPosition(const Duration(seconds: 301));
    expect(
      seeks.last,
      const Duration(seconds: 330),
      reason: 'others still skip',
    );
    await ctl.onPosition(const Duration(seconds: 125));
    await ctl.onPosition(const Duration(seconds: 61));
    expect(seeks.last, const Duration(seconds: 120), reason: 'once only');
  });

  test('questions are never skipped; the one playing is asked', () async {
    final q = seg(200, 240, SegmentCategory.sponsor, SegmentSource.question);
    ctl.segments = [seg(60, 120)];
    ctl.questions = [q];
    final asked = <SkipSegment?>[];
    ctl.asking.listen(asked.add);
    await ctl.onPosition(const Duration(seconds: 199));
    await ctl.onPosition(const Duration(seconds: 210));
    expect(ctl.currentQuestion, q);
    await ctl.onPosition(const Duration(seconds: 230));
    await ctl.onPosition(const Duration(seconds: 241));
    await Future<void>.delayed(Duration.zero);
    expect(seeks, isEmpty);
    expect(asked, [q, null]);
    // Answered (gone from the list): no longer asked.
    await ctl.onPosition(const Duration(seconds: 210));
    ctl.questions = const [];
    expect(ctl.currentQuestion, isNull);
  });

  test('undo then seeking away re-arms the skip', () async {
    ctl.segments = [seg(60, 120)];
    final events = <SkipEvent>[];
    ctl.skipped.listen(events.add);
    await ctl.onPosition(const Duration(seconds: 61));
    await Future<void>.delayed(Duration.zero);
    await ctl.undo(events.single);
    await ctl.onPosition(const Duration(seconds: 60));
    await ctl.onPosition(const Duration(seconds: 10)); // scrolled back
    await ctl.onPosition(const Duration(seconds: 62));
    expect(seeks.last, const Duration(seconds: 120));
  });

  test('manual mode prompts instead of skipping', () async {
    ctl
      ..setMode(SegmentCategory.selfpromo, SkipMode.manual)
      ..segments = [seg(10, 40, SegmentCategory.selfpromo)];
    final prompts = <SkipSegment?>[];
    ctl.prompt.listen(prompts.add);
    await ctl.onPosition(const Duration(seconds: 12));
    expect(seeks, isEmpty);
    expect(ctl.currentPrompt?.category, SegmentCategory.selfpromo);
    await ctl.skipPrompted();
    expect(seeks, [const Duration(seconds: 40)]);
    expect(ctl.currentPrompt, isNull);
  });

  test(
    'off mode ignores the category, and other categories still skip',
    () async {
      ctl
        ..setMode(SegmentCategory.selfpromo, SkipMode.off)
        ..segments = [seg(10, 20, SegmentCategory.selfpromo), seg(50, 70)];
      await ctl.onPosition(const Duration(seconds: 11));
      expect(seeks, isEmpty);
      await ctl.onPosition(const Duration(seconds: 55));
      expect(seeks, [const Duration(seconds: 70)]);
    },
  );

  test('no seek in the last moment of a segment, and none while a seek is in flight', () async {
    final slow = <Duration>[];
    final c = SkipController(
      seek: (t) async {
        slow.add(t);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      },
    );
    c.segments = [seg(10, 20)];
    await c.onPosition(
      const Duration(seconds: 19, milliseconds: 500),
    ); // within endMargin
    expect(slow, isEmpty);
    final first = c.onPosition(const Duration(seconds: 11));
    await c.onPosition(
      const Duration(seconds: 12),
    ); // position update during the seek
    await first;
    expect(slow, [const Duration(seconds: 20)]);
    await c.dispose();
  });

  test('reset clears undo history', () async {
    ctl.segments = [seg(60, 120)];
    final events = <SkipEvent>[];
    ctl.skipped.listen(events.add);
    await ctl.onPosition(const Duration(seconds: 61));
    await Future<void>.delayed(Duration.zero);
    await ctl.undo(events.single);
    ctl.reset([seg(60, 120)]);
    await ctl.onPosition(const Duration(seconds: 61));
    expect(seeks.last, const Duration(seconds: 120));
  });
}
