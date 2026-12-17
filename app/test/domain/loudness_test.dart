import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/control_buttons.dart';
import 'package:podfree/domain/loudness.dart';

void main() {
  test('gain brings shows to the target, within limits', () {
    expect(normalizationGain(null), 0);
    expect(normalizationGain(-19), 0);
    expect(normalizationGain(-25), 6);
    expect(normalizationGain(-13), -6);
    expect(normalizationGain(-60), maxGainDb);
    expect(normalizationGain(double.nan), 0);
  });

  test('cuts use the volume; boosts need an enhancer', () {
    final cut = applyGain(-6, canBoost: true);
    expect(cut.volume, closeTo(0.501, 0.001));
    expect(cut.boostDb, 0);
    expect(applyGain(6, canBoost: true), (volume: 1.0, boostDb: 6.0));
    expect(applyGain(6, canBoost: false), (volume: 1.0, boostDb: 0.0));
  });

  test('a control layout never repeats a button, and has at most 2 extras', () {
    const l = ControlLayout();
    final moved = l.copyWith(right: ControlButton.next);
    expect(moved.extras, [ControlButton.nextChapter]);
    expect(moved.extraOptions, isNot(contains(ControlButton.next)));
    final many = l.copyWith(
      extras: [
        ControlButton.previous,
        ControlButton.next,
        ControlButton.nextChapter,
      ],
    );
    expect(many.extras, [ControlButton.previous, ControlButton.next]);
  });
}
