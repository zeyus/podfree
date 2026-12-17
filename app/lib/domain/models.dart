/// Core value types shared by the data, playback and UI layers.
library;

/// What a skippable segment is: the classes the on-device model reports.
enum SegmentCategory {
  /// Paid ads: host-read sponsor spots and dynamically inserted ads.
  sponsor('Sponsor'),

  /// Self-promotion: merch, Patreon, tour dates, the host's other shows, "like and
  /// subscribe". Not an ad; whether to skip it is the listener's choice.
  selfpromo('Self-promotion');

  const SegmentCategory(this.label);
  final String label;

  /// The category for one of the model's class names (`model.json`), if any.
  static SegmentCategory? fromModel(String name) => switch (name) {
    'sponsor' => sponsor,
    'selfpromo' => selfpromo,
    _ => null,
  };
}

/// Where a segment came from.
enum SegmentSource {
  /// The on-device model: skipped.
  model,

  /// The listener's ad mark: skipped.
  user,

  /// The model was unsure ("maybe an ad"): not skipped; the listener is asked.
  question,
}

/// How a category is handled during playback.
enum SkipMode {
  /// Jump over it automatically, with an Undo option.
  auto,

  /// Show a "Skip" button while it plays.
  manual,

  /// Ignore it.
  off,
}

/// A time range of an episode that can be skipped.
class SkipSegment {
  const SkipSegment({
    required this.start,
    required this.end,
    required this.category,
    required this.source,
  });

  final Duration start;
  final Duration end;
  final SegmentCategory category;
  final SegmentSource source;

  Duration get length => end - start;

  bool contains(Duration t) => t >= start && t < end;

  @override
  bool operator ==(Object other) =>
      other is SkipSegment &&
      other.start == start &&
      other.end == end &&
      other.category == category &&
      other.source == source;

  @override
  int get hashCode => Object.hash(start, end, category, source);

  @override
  String toString() =>
      'SkipSegment(${category.name} $start-$end via ${source.name})';
}

class Podcast {
  const Podcast({
    required this.feedUrl,
    required this.title,
    this.author = '',
    this.description = '',
    this.artworkUrl,
  });

  /// The feed URL identifies a podcast.
  final String feedUrl;
  final String title;
  final String author;
  final String description;
  final String? artworkUrl;

  Podcast copyWith({String? artworkUrl}) => Podcast(
    feedUrl: feedUrl,
    title: title,
    author: author,
    description: description,
    artworkUrl: artworkUrl ?? this.artworkUrl,
  );
}

class Episode {
  const Episode({
    required this.guid,
    required this.feedUrl,
    required this.title,
    required this.audioUrl,
    this.published,
    this.duration,
    this.description = '',
    this.artworkUrl,
    this.chaptersUrl,
    this.localPath,
  });

  final String guid;
  final String feedUrl;
  final String title;
  final String audioUrl;
  final DateTime? published;

  /// As declared by the feed (`itunes:duration`), which is often approximate.
  final Duration? duration;
  final String description;
  final String? artworkUrl;

  /// JSON chapters from the feed (`<podcast:chapters>`), if it links any.
  final String? chaptersUrl;

  /// Set once the episode has been downloaded.
  final String? localPath;

  bool get isDownloaded => localPath != null;
}
