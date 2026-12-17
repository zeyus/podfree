/// The listener's own ad / not-ad marks, and how they change what is skipped.
library;

import 'models.dart';

/// What the listener said about a stretch of an episode.
enum MarkLabel {
  /// "This is an ad": skipped like the model's segments.
  ad,

  /// "This isn't an ad": the model's segments there are not skipped.
  notAd,
}

/// One mark, made on one audio file of an episode.
///
/// Marks are kept after the download is deleted and across model updates: they
/// are the listener's labels, for training (exported from Settings) as well as
/// for skipping.
class AdMark {
  const AdMark({
    this.id,
    required this.feedUrl,
    required this.guid,
    required this.start,
    required this.end,
    required this.label,
    this.fileDuration,
    this.modelId,
    this.created,
  });

  /// Database id (null before it is stored).
  final int? id;
  final String feedUrl;
  final String guid;
  final Duration start;
  final Duration end;
  final MarkLabel label;

  /// Length of the audio the mark was made on. Inserted ads differ from one
  /// download to the next; a mark only applies to audio of the same length.
  final Duration? fileDuration;

  /// The model whose segments were shown when the mark was made.
  final String? modelId;
  final DateTime? created;

  /// Whether this mark was made on audio of length [duration] (unknown counts
  /// as the same).
  bool fits(Duration? duration) =>
      duration == null ||
      fileDuration == null ||
      (duration - fileDuration!).abs() <= fileTolerance;

  static const fileTolerance = Duration(milliseconds: 1500);

  @override
  String toString() => 'AdMark(${label.name} $start-$end)';
}

/// Pieces shorter than this, left over when a mark cuts a segment, are dropped.
const minPiece = Duration(seconds: 1);

/// The segments in effect: the model's [segments] with the [marks] replayed on
/// top in the order they were made, so a later mark overrides an earlier one.
/// "Not an ad" cuts the range out of every segment; "ad" does the same and then
/// adds the range as a [SegmentSource.user] sponsor segment.
List<SkipSegment> applyMarks(
  List<SkipSegment> segments,
  Iterable<AdMark> marks,
) {
  var out = [...segments];
  for (final mk in marks) {
    if (mk.end <= mk.start) continue;
    out = [for (final s in out) ..._cut(s, mk.start, mk.end)];
    if (mk.label == MarkLabel.ad) {
      out.add(
        SkipSegment(
          start: mk.start,
          end: mk.end,
          category: SegmentCategory.sponsor,
          source: SegmentSource.user,
        ),
      );
    }
  }
  return out..sort((a, b) => a.start.compareTo(b.start));
}

/// [s] without `[from, to)`: zero, one or two pieces.
Iterable<SkipSegment> _cut(SkipSegment s, Duration from, Duration to) sync* {
  if (to <= s.start || from >= s.end) {
    yield s;
    return;
  }
  SkipSegment piece(Duration a, Duration b) =>
      SkipSegment(start: a, end: b, category: s.category, source: s.source);
  if (from - s.start >= minPiece) yield piece(s.start, from);
  if (s.end - to >= minPiece) yield piece(to, s.end);
}
