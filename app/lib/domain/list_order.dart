import '../data/database.dart';

/// How an episode list is ordered.
enum EpisodeSort {
  newest('Newest first'),
  oldest('Oldest first'),
  podcast('By podcast');

  const EpisodeSort(this.label);
  final String label;

  static EpisodeSort parse(String? name, [EpisodeSort or = newest]) =>
      values.where((v) => v.name == name).firstOrNull ?? or;
}

/// [items] sorted by [sort] (ties: newest first), without played episodes if
/// [hidePlayed]. [podcastOf] gives the podcast title for [EpisodeSort.podcast].
List<T> orderEpisodes<T>(
  Iterable<T> items, {
  required EpisodeRow Function(T) row,
  required EpisodeSort sort,
  bool hidePlayed = false,
  String Function(T)? podcastOf,
}) {
  final list = [
    for (final i in items)
      if (!hidePlayed || !row(i).played) i,
  ];
  // Newest (or oldest) first; undated episodes go last either way.
  int byDate(T a, T b, {bool oldest = false}) {
    final x = row(a).published, y = row(b).published;
    if (x == null || y == null) {
      return (x == null ? 1 : 0) - (y == null ? 1 : 0);
    }
    return oldest ? x.compareTo(y) : y.compareTo(x);
  }

  list.sort(switch (sort) {
    EpisodeSort.newest => byDate,
    EpisodeSort.oldest => (a, b) => byDate(a, b, oldest: true),
    EpisodeSort.podcast => (a, b) {
      final p = (podcastOf?.call(a) ?? '').toLowerCase().compareTo(
        (podcastOf?.call(b) ?? '').toLowerCase(),
      );
      return p != 0 ? p : byDate(a, b);
    },
  });
  return list;
}
