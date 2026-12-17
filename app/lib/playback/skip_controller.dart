import 'dart:async';

import '../domain/models.dart';

/// An automatic skip that happened, for the "Skipped sponsor · Undo" message.
class SkipEvent {
  const SkipEvent(this.segment, this.to);

  /// The first segment of the skipped stretch.
  final SkipSegment segment;

  /// Where playback continued (the end of the last chained segment).
  final Duration to;
}

/// Decides when to skip, from the playback position and the episode's segments.
///
/// It doesn't depend on any player: feed it positions with [onPosition] and give it
/// a [seek] callback. Rules:
/// * a segment whose category is [SkipMode.auto] is jumped over as soon as
///   playback is inside it. Back-to-back or overlapping segments (e.g. the
///   model's and the listener's marks of the same ad break) are chained into one jump;
/// * a [SkipMode.manual] segment is offered through [prompt], and [skipPrompted]
///   jumps over it;
/// * [undo] goes back to the start of a skipped stretch and lets it play once:
///   once playback has been inside and then leaves it (played through or
///   seeked away), it's skipped again next time;
/// * a segment ending within [endMargin] of the position isn't worth a seek.
class SkipController {
  SkipController({
    required this._seek,
    Map<SegmentCategory, SkipMode>? modes,
    this.endMargin = const Duration(milliseconds: 750),
  }) : _modes = {
         for (final c in SegmentCategory.values) c: SkipMode.auto,
         ...?modes,
       };

  final Future<void> Function(Duration) _seek;
  final Map<SegmentCategory, SkipMode> _modes;
  final Duration endMargin;

  List<SkipSegment> _segments = const [];

  /// Undone segments, and whether playback has been inside them since.
  final Map<SkipSegment, bool> _ignored = {};
  bool _seeking = false;

  List<SkipSegment> _questions = const [];
  SkipSegment? _currentQuestion;
  final _asking = StreamController<SkipSegment?>.broadcast();

  final _skipped = StreamController<SkipEvent>.broadcast();
  final _prompt = StreamController<SkipSegment?>.broadcast();
  SkipSegment? _currentPrompt;

  /// Automatic skips as they happen.
  Stream<SkipEvent> get skipped => _skipped.stream;

  /// The manual-mode segment currently playing (or `null`), for a "Skip" button.
  Stream<SkipSegment?> get prompt => _prompt.stream;
  SkipSegment? get currentPrompt => _currentPrompt;

  List<SkipSegment> get segments => _segments;

  /// "Maybe an ad" stretches: never skipped; [asking] reports the one playing.
  List<SkipSegment> get questions => _questions;
  set questions(List<SkipSegment> value) {
    _questions = value;
    if (!value.contains(_currentQuestion)) _setQuestion(null);
  }

  /// The question playing now (or `null`), for an "Is this an ad?" prompt.
  Stream<SkipSegment?> get asking => _asking.stream;
  SkipSegment? get currentQuestion => _currentQuestion;

  /// Replaces the segments, e.g. when the model returns results.
  set segments(List<SkipSegment> value) {
    _segments = [...value]..sort((a, b) => a.start.compareTo(b.start));
    _setPrompt(null);
  }

  /// Resets per-episode state ([undo] history); call when another episode loads.
  void reset(List<SkipSegment> segments) {
    _ignored.clear();
    this.segments = segments;
  }

  SkipMode modeOf(SegmentCategory c) => _modes[c] ?? SkipMode.off;

  void setMode(SegmentCategory c, SkipMode mode) => _modes[c] = mode;

  /// Call on every position update from the player.
  Future<void> onPosition(Duration position) async {
    if (_seeking) return;
    _setQuestion(_questionAt(position));
    _expireUndo(position);
    final seg = _active(position);
    if (seg == null) {
      _setPrompt(null);
      return;
    }
    switch (modeOf(seg.category)) {
      case SkipMode.auto:
        _setPrompt(null);
        await _jump(seg, auto: true);
      case SkipMode.manual:
        _setPrompt(seg);
      case SkipMode.off:
        _setPrompt(null);
    }
  }

  /// Skips the segment offered by [prompt].
  Future<void> skipPrompted() async {
    final seg = _currentPrompt;
    if (seg == null) return;
    _setPrompt(null);
    await _jump(seg, auto: false);
  }

  /// Undoes an automatic skip: back to the start of [event]'s stretch, and those
  /// segments play from now on.
  Future<void> undo(SkipEvent event) =>
      playFrom(event.segment.start, through: event.to);

  /// Seeks to [at] and lets the segments overlapping `[at, through]` play
  /// (like [undo]), e.g. to listen to an ad before marking it.
  Future<void> playFrom(Duration at, {required Duration through}) async {
    for (final s in _segments) {
      if (s.end > at && s.start <= through) _ignored[s] = false;
    }
    _setPrompt(null);
    _seeking = true;
    try {
      await _seek(at);
    } finally {
      _seeking = false;
    }
  }

  /// An undone segment counts again once playback has been in it and left.
  /// (Positions from before the undo's seek landed are never "inside", so a
  /// stale one can't end the undo early.)
  void _expireUndo(Duration t) {
    if (_ignored.isEmpty) return;
    _ignored.updateAll(
      (s, seen) => seen || (t >= s.start - endMargin && t < s.end),
    );
    _ignored.removeWhere(
      (s, seen) => seen && (t < s.start - endMargin || t >= s.end),
    );
  }

  SkipSegment? _active(Duration t) {
    for (final s in _segments) {
      if (s.start > t) break;
      if (_ignored.containsKey(s) || modeOf(s.category) == SkipMode.off) {
        continue;
      }
      if (t >= s.start && t < s.end - endMargin) return s;
    }
    return null;
  }

  /// End of the stretch starting at [seg]: follow segments that start before
  /// (or within [endMargin] of) the current end.
  Duration _chainEnd(SkipSegment seg) {
    var end = seg.end;
    var extended = true;
    while (extended) {
      extended = false;
      for (final s in _segments) {
        if (_ignored.containsKey(s) || modeOf(s.category) == SkipMode.off) {
          continue;
        }
        if (s.start <= end + endMargin && s.end > end) {
          end = s.end;
          extended = true;
        }
      }
    }
    return end;
  }

  Future<void> _jump(SkipSegment seg, {required bool auto}) async {
    final to = _chainEnd(seg);
    _seeking = true;
    try {
      await _seek(to);
    } finally {
      _seeking = false;
    }
    if (auto) _skipped.add(SkipEvent(seg, to));
  }

  SkipSegment? _questionAt(Duration t) {
    for (final q in _questions) {
      if (q.contains(t)) return q;
    }
    return null;
  }

  void _setQuestion(SkipSegment? q) {
    if (q == _currentQuestion) return;
    _currentQuestion = q;
    _asking.add(q);
  }

  void _setPrompt(SkipSegment? s) {
    if (s == _currentPrompt) return;
    _currentPrompt = s;
    _prompt.add(s);
  }

  Future<void> dispose() async {
    await _skipped.close();
    await _prompt.close();
    await _asking.close();
  }
}
