import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/ad_marks.dart';
import 'package:podfree/domain/models.dart';

const _s = Duration(seconds: 1);

SkipSegment seg(
  int a,
  int b, [
  SegmentCategory c = SegmentCategory.sponsor,
  SegmentSource src = SegmentSource.model,
]) => SkipSegment(start: _s * a, end: _s * b, category: c, source: src);

AdMark mark(int a, int b, MarkLabel label, {int? file}) => AdMark(
  feedUrl: 'f',
  guid: 'g',
  start: _s * a,
  end: _s * b,
  label: label,
  fileDuration: file == null ? null : _s * file,
);

List<(int, int, SegmentSource)> spans(List<SkipSegment> segs) => [
  for (final s in segs) (s.start.inSeconds, s.end.inSeconds, s.source),
];

void main() {
  const model = SegmentSource.model, user = SegmentSource.user;

  test('no marks: the model segments as they are', () {
    expect(spans(applyMarks([seg(10, 20)], const [])), [(10, 20, model)]);
  });

  test('not an ad removes a segment, or the part of it marked', () {
    final segs = [seg(10, 70), seg(100, 160)];
    expect(spans(applyMarks(segs, [mark(10, 70, MarkLabel.notAd)])), [
      (100, 160, model),
    ]);
    // The middle of a break, then its first half-second edge (dropped).
    expect(
      spans(
        applyMarks(segs, [
          mark(30, 40, MarkLabel.notAd),
          mark(95, 100, MarkLabel.notAd),
          mark(159, 200, MarkLabel.notAd),
        ]),
      ),
      [(10, 30, model), (40, 70, model), (100, 159, model)],
    );
    expect(
      spans(
        applyMarks(
          [seg(10, 70)],
          [
            AdMark(
              feedUrl: 'f',
              guid: 'g',
              start: Duration.zero,
              end: const Duration(seconds: 69, milliseconds: 500),
              label: MarkLabel.notAd,
            ),
          ],
        ),
      ),
      isEmpty,
      reason: 'a piece under a second is not worth skipping',
    );
  });

  test('an ad mark is skipped as a sponsor from the listener', () {
    final out = applyMarks([seg(10, 20)], [mark(300, 360, MarkLabel.ad)]);
    expect(spans(out), [(10, 20, model), (300, 360, user)]);
    expect(out.last.category, SegmentCategory.sponsor);
  });

  test('adjusting = not ad over the old range, then ad over the new one', () {
    final out = applyMarks(
      [seg(100, 160, SegmentCategory.selfpromo)],
      [mark(100, 160, MarkLabel.notAd), mark(95, 150, MarkLabel.ad)],
    );
    expect(spans(out), [(95, 150, user)]);
  });

  test('a later mark overrides an earlier one', () {
    expect(
      spans(
        applyMarks(const [], [
          mark(10, 40, MarkLabel.ad),
          mark(10, 40, MarkLabel.notAd),
        ]),
      ),
      isEmpty,
    );
    expect(
      spans(
        applyMarks(
          [seg(10, 40)],
          [mark(10, 40, MarkLabel.notAd), mark(20, 30, MarkLabel.ad)],
        ),
      ),
      [(20, 30, user)],
    );
  });

  test('a mark fits audio of the same length only', () {
    final m = mark(1, 2, MarkLabel.ad, file: 3600);
    expect(m.fits(_s * 3600), isTrue);
    expect(m.fits(_s * 3601), isTrue);
    expect(m.fits(_s * 3630), isFalse, reason: 'other inserted ads');
    expect(m.fits(null), isTrue);
    expect(mark(1, 2, MarkLabel.ad).fits(_s * 10), isTrue);
  });
}
