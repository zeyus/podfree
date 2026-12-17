import 'models.dart';

/// Where a refresh puts a podcast's new episodes.
enum NewEpisodeAction {
  inbox('Add to New'),
  queueEnd('Add to the end of the queue'),
  queueNext('Add to the front of the queue'),
  none('Only list them under the podcast');

  const NewEpisodeAction(this.label);
  final String label;

  static NewEpisodeAction? parse(String? name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// The settings one podcast can override. `null` (or a missing skip category)
/// means "use the app-wide default".
class PodcastPrefs {
  const PodcastPrefs({
    this.autoDownload,
    this.keepDownloads,
    this.newEpisodes,
    this.speed,
    this.normalizeVolume,
    this.skipModes = const {},
  });

  /// Download new episodes automatically.
  final bool? autoDownload;

  /// How many unplayed episodes auto-download keeps downloaded.
  final int? keepDownloads;
  final NewEpisodeAction? newEpisodes;
  final double? speed;
  final bool? normalizeVolume;
  final Map<SegmentCategory, SkipMode> skipModes;

  bool get isEmpty =>
      autoDownload == null &&
      keepDownloads == null &&
      newEpisodes == null &&
      speed == null &&
      normalizeVolume == null &&
      skipModes.isEmpty;

  static const none = PodcastPrefs();

  /// [copyWith] can't express "back to the default" with plain nullable
  /// arguments, so each field takes a function giving the new value.
  PodcastPrefs copyWith({
    bool? Function()? autoDownload,
    int? Function()? keepDownloads,
    NewEpisodeAction? Function()? newEpisodes,
    double? Function()? speed,
    bool? Function()? normalizeVolume,
    Map<SegmentCategory, SkipMode>? skipModes,
  }) => PodcastPrefs(
    autoDownload: autoDownload == null ? this.autoDownload : autoDownload(),
    keepDownloads: keepDownloads == null ? this.keepDownloads : keepDownloads(),
    newEpisodes: newEpisodes == null ? this.newEpisodes : newEpisodes(),
    speed: speed == null ? this.speed : speed(),
    normalizeVolume: normalizeVolume == null
        ? this.normalizeVolume
        : normalizeVolume(),
    skipModes: skipModes ?? this.skipModes,
  );

  /// "Just follow" on: new episodes only appear on the podcast's page (not in
  /// New, the queue or downloads). Off: back to the defaults, unless those
  /// would leave it just followed too (then new episodes go to New).
  PodcastPrefs withJustFollow(bool on, PodcastDefaults defaults) => on
      ? copyWith(
          newEpisodes: () => NewEpisodeAction.none,
          autoDownload: () => false,
        )
      : copyWith(
          newEpisodes: () => defaults.newEpisodes == NewEpisodeAction.none
              ? NewEpisodeAction.inbox
              : null,
          autoDownload: () => null,
        );

  /// One skip category set to [mode], or back to the default with `null`.
  PodcastPrefs withSkipMode(SegmentCategory c, SkipMode? mode) {
    final m = {...skipModes};
    mode == null ? m.remove(c) : m[c] = mode;
    return copyWith(skipModes: m);
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastPrefs &&
      other.autoDownload == autoDownload &&
      other.keepDownloads == keepDownloads &&
      other.newEpisodes == newEpisodes &&
      other.speed == speed &&
      other.normalizeVolume == normalizeVolume &&
      _mapEquals(other.skipModes, skipModes);

  @override
  int get hashCode => Object.hash(
    autoDownload,
    keepDownloads,
    newEpisodes,
    speed,
    normalizeVolume,
    Object.hashAllUnordered(skipModes.entries.map((e) => (e.key, e.value))),
  );
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

/// The app-wide defaults a podcast falls back to.
abstract interface class PodcastDefaults {
  bool get autoDownload;
  int get keepDownloads;
  NewEpisodeAction get newEpisodes;
  double get speed;
  bool get normalizeVolume;
  SkipMode skipMode(SegmentCategory c);
}

/// A podcast's settings in effect: its overrides, else the defaults.
class EffectivePrefs {
  const EffectivePrefs(this.defaults, this.overrides);

  final PodcastDefaults defaults;
  final PodcastPrefs overrides;

  bool get autoDownload => overrides.autoDownload ?? defaults.autoDownload;
  int get keepDownloads => overrides.keepDownloads ?? defaults.keepDownloads;
  NewEpisodeAction get newEpisodes =>
      overrides.newEpisodes ?? defaults.newEpisodes;
  double get speed => overrides.speed ?? defaults.speed;
  bool get normalizeVolume =>
      overrides.normalizeVolume ?? defaults.normalizeVolume;
  SkipMode skipMode(SegmentCategory c) =>
      overrides.skipModes[c] ?? defaults.skipMode(c);

  /// Followed, but new episodes go nowhere (see [PodcastPrefs.withJustFollow]).
  bool get justFollow => newEpisodes == NewEpisodeAction.none && !autoDownload;
}
