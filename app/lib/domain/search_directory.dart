/// Where podcast search looks. There's no open standard for it: each
/// directory has its own way.
enum SearchDirectory {
  itunes('iTunes', 'The largest directory'),
  fyyd('fyyd', 'An open directory'),
  gpodder('gpodder.net', 'An open directory, not as up to date'),
  podcastIndex('Podcast Index', 'The open index, with your own free key');

  const SearchDirectory(this.label, this.about);
  final String label;
  final String about;

  /// The ones that can be searched here: Podcast Index only with a key, and
  /// not from a browser (its server doesn't let web pages search it).
  static List<SearchDirectory> usable({
    required bool web,
    required bool hasIndexKey,
  }) => [
    for (final d in values)
      if (d != podcastIndex || (!web && hasIndexKey)) d,
  ];

  static SearchDirectory parse(String? name) =>
      values.where((v) => v.name == name).firstOrNull ?? itunes;
}
