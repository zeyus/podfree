import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/ui/segment_seek_bar.dart';
import 'package:podfree/ui/widgets.dart';

void main() {
  Future<List<Duration>> pump(WidgetTester tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: SegmentSeekBar(
                position: ValueNotifier(const Duration(minutes: 10)),
                duration: const Duration(minutes: 40),
                segments: const [
                  SkipSegment(
                    start: Duration(minutes: 20),
                    end: Duration(minutes: 22),
                    category: SegmentCategory.sponsor,
                    source: SegmentSource.model,
                  ),
                ],
                onSeek: seeks.add,
              ),
            ),
          ),
        ),
      ),
    );
    return seeks;
  }

  testWidgets('tap seeks proportionally', (tester) async {
    final seeks = await pump(tester);
    final box = tester.getRect(find.byType(SegmentSeekBar));
    await tester.tapAt(Offset(box.left + box.width * 0.75, box.center.dy));
    expect(seeks.single.inSeconds, closeTo(30 * 60, 2));
  });

  testWidgets('drag seeks once, on release', (tester) async {
    final seeks = await pump(tester);
    final box = tester.getRect(find.byType(SegmentSeekBar));
    final g = await tester.startGesture(
      Offset(box.left + box.width * 0.25, box.center.dy),
    );
    await g.moveBy(const Offset(60, 0));
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(seeks, isEmpty);
    await g.up();
    expect(seeks.single.inSeconds, closeTo(20 * 60, 10));
  });

  testWidgets('exposes slider semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.byType(SegmentSeekBar)),
      matchesSemantics(
        label: 'Playback position',
        value: '10:00',
        increasedValue: '10:15',
        decreasedValue: '9:45',
        isSlider: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    handle.dispose();
  });

  test('duration formatting', () {
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
    expect(formatDuration(const Duration(minutes: 4, seconds: 5)), '4:05');
    expect(formatDuration(const Duration(seconds: -75)), '-1:15');
    expect(formatLength(const Duration(minutes: 65)), '1 h 5 min');
    expect(formatLength(const Duration(seconds: 20)), '1 min');
  });
}
