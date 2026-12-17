import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import 'widgets.dart';

/// A seek bar that shows skippable segments on its track.
///
/// Playback position arrives several times a second; it only repaints the track
/// (through the painter's `repaint` listenable) and rebuilds nothing. The
/// accessibility value updates once per whole second.
class SegmentSeekBar extends StatefulWidget {
  const SegmentSeekBar({
    required this.position,
    required this.duration,
    required this.segments,
    required this.onSeek,
    this.buffered,
    this.chapters = const [],
    super.key,
  });

  final ValueListenable<Duration> position;
  final Duration duration;
  final ValueListenable<Duration>? buffered;
  final List<SkipSegment> segments;

  /// Chapter starts, drawn as small gaps in the track.
  final List<Duration> chapters;
  final ValueChanged<Duration> onSeek;

  @override
  State<SegmentSeekBar> createState() => _SegmentSeekBarState();
}

class _SegmentSeekBarState extends State<SegmentSeekBar> {
  /// While dragging, the bar follows the finger and seeks on release.
  final _drag = ValueNotifier<double?>(null);
  final _second = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_tick);
    _tick();
  }

  @override
  void didUpdateWidget(SegmentSeekBar old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_tick);
      widget.position.addListener(_tick);
      _tick();
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_tick);
    _drag.dispose();
    _second.dispose();
    super.dispose();
  }

  void _tick() => _second.value = widget.position.value.inSeconds;

  double get _total => widget.duration.inMilliseconds.toDouble();

  double _fraction(Duration d) =>
      _total <= 0 ? 0 : (d.inMilliseconds / _total).clamp(0.0, 1.0);

  Duration _at(double f) =>
      Duration(milliseconds: (f.clamp(0.0, 1.0) * _total).round());

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const step = Duration(seconds: 15);
    final buffered = widget.buffered;
    final track = LayoutBuilder(
      builder: (context, box) {
        double f(Offset local) => (local.dx / box.maxWidth).clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => widget.onSeek(_at(f(d.localPosition))),
          onHorizontalDragStart: (d) => _drag.value = f(d.localPosition),
          onHorizontalDragUpdate: (d) => _drag.value = f(d.localPosition),
          onHorizontalDragEnd: (_) {
            final target = _drag.value;
            _drag.value = null;
            if (target != null) widget.onSeek(_at(target));
          },
          child: SizedBox(
            height: 32,
            width: box.maxWidth,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _TrackPainter(
                  value: () => _drag.value ?? _fraction(widget.position.value),
                  buffered: () =>
                      buffered == null ? 0 : _fraction(buffered.value),
                  dragging: () => _drag.value != null,
                  repaint: Listenable.merge([
                    widget.position,
                    ?buffered,
                    _drag,
                  ]),
                  segments: [
                    for (final s in widget.segments)
                      (
                        _fraction(s.start),
                        _fraction(s.end),
                        segmentColor(scheme, s.category),
                      ),
                  ],
                  chapters: [
                    for (final c in widget.chapters)
                      if (c > Duration.zero) _fraction(c),
                  ],
                  gap: scheme.surface,
                  active: scheme.primary,
                  inactive: scheme.surfaceContainerHighest,
                  bufferedColor: scheme.outlineVariant,
                ),
              ),
            ),
          ),
        );
      },
    );
    // The gesture handler's own tap/scroll actions would make no sense to a
    // screen reader; the slider actions are the accessible way to seek.
    return ValueListenableBuilder<int>(
      valueListenable: _second,
      child: ExcludeSemantics(child: track),
      builder: (context, sec, child) {
        final pos = Duration(seconds: sec);
        return Semantics(
          slider: true,
          label: 'Playback position',
          value: formatDuration(pos),
          increasedValue: formatDuration(pos + step),
          decreasedValue: formatDuration(pos - step),
          onIncrease: () => widget.onSeek(widget.position.value + step),
          onDecrease: () => widget.onSeek(widget.position.value - step),
          child: child,
        );
      },
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.value,
    required this.buffered,
    required this.dragging,
    required this.segments,
    required this.chapters,
    required this.gap,
    required this.active,
    required this.inactive,
    required this.bufferedColor,
    required Listenable repaint,
  }) : super(repaint: repaint);

  /// Read at paint time, so position updates need no rebuild.
  final double Function() value;
  final double Function() buffered;
  final bool Function() dragging;
  final List<(double, double, Color)> segments;
  final List<double> chapters;
  final Color gap;
  final Color active;
  final Color inactive;
  final Color bufferedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final value = this.value();
    final buffered = this.buffered();
    final dragging = this.dragging();
    const h = 6.0;
    final y = size.height / 2;
    RRect bar(double a, double b) => RRect.fromLTRBR(
      a * size.width,
      y - h / 2,
      b * size.width,
      y + h / 2,
      const Radius.circular(h / 2),
    );

    canvas.drawRRect(bar(0, 1), Paint()..color = inactive);
    if (buffered > value) {
      canvas.drawRRect(bar(value, buffered), Paint()..color = bufferedColor);
    }
    canvas.drawRRect(bar(0, value), Paint()..color = active);
    final gapPaint = Paint()
      ..color = gap
      ..strokeWidth = 2;
    for (final c in chapters) {
      final x = c * size.width;
      canvas.drawLine(Offset(x, y - h / 2), Offset(x, y + h / 2), gapPaint);
    }
    // Segments sit on top as slightly taller marks, so they stay visible over the played part.
    for (final (a, b, color) in segments) {
      final r = RRect.fromLTRBR(
        a * size.width,
        y - h / 2 - 2,
        (b * size.width).clamp(a * size.width + 2, size.width),
        y + h / 2 + 2,
        const Radius.circular(2),
      );
      canvas.drawRRect(r, Paint()..color = color.withValues(alpha: 0.85));
      // And in a lane under the track, where the thumb can't hide it (an ad in
      // the first seconds sits right under the thumb once it's been skipped).
      final x0 = a * size.width;
      final lane = RRect.fromLTRBR(
        x0,
        y + h / 2 + 6,
        (b * size.width).clamp(x0 + 3, size.width),
        y + h / 2 + 9,
        const Radius.circular(1.5),
      );
      canvas.drawRRect(lane, Paint()..color = color);
    }
    canvas.drawCircle(
      Offset(value * size.width, y),
      dragging ? 10 : 8,
      Paint()..color = active,
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      !listEquals(old.segments, segments) ||
      !listEquals(old.chapters, chapters) ||
      old.active != active ||
      old.inactive != inactive;
}
