import 'package:easy_shared_preferences/easy_shared_preferences.dart';
import 'package:material_ui/material_ui.dart'
    show Color, ThemeMode, ValueNotifier;

import '../domain/appearance.dart';
import '../domain/models.dart';
import '../domain/control_buttons.dart';
import '../domain/list_order.dart';
import '../domain/duck_behavior.dart';
import '../domain/tracker_links.dart';
import '../domain/search_directory.dart';
import '../data/podcast_search.dart' show PodcastIndexKey;
import '../domain/podcast_prefs.dart';
import '../domain/tab_layout.dart';

/// A gpodder.net (API v2) account.
class SyncAccount {
  const SyncAccount(this.server, this.username, this.password);
  final String server;
  final String username;
  final String password;
}

/// What swiping an episode in a list does.
enum SwipeAction {
  queue('Add to / remove from queue'),
  played('Mark played / unplayed'),
  download('Download / delete download'),
  none('Nothing');

  const SwipeAction(this.label);
  final String label;
}

/// The app's settings, stored with `easy_shared_preferences`.
///
/// Reads are synchronous (cached after [load]); writes persist in the background.
/// Keys are `group.name`; the constants below are the only place they're spelled.
class AppSettings implements PodcastDefaults {
  AppSettings._(this._s);

  final EasySettings _s;

  // ---- keys ---------------------------------------------------------------

  static const _themeMode = 'appearance.themeMode';
  static const _accent = 'appearance.accent';
  static const _skipBack = 'playback.skipBackSeconds';
  static const _skipForward = 'playback.skipForwardSeconds';
  static const _speed = 'playback.speed';
  static const _autoPlayNext = 'playback.autoPlayNext';
  static const _almostDone = 'playback.almostDonePercent';
  static const _normalize = 'playback.normalizeVolume';
  static const _duck = 'playback.whenOthersSpeak';
  static const _lastEpisode = 'playback.lastEpisode';
  static const _buttonLeft = 'controls.left';
  static const _buttonRight = 'controls.right';
  static const _buttonExtras = 'controls.extras';
  static const _deletePlayed = 'downloads.deletePlayed';
  static const _autoDownload = 'downloads.autoDownload';
  static const _keepDownloads = 'downloads.keepDownloads';
  static const _wifiOnly = 'downloads.wifiOnly';
  static const _queueDownloads = 'downloads.addToQueue';
  static const _perServer = 'downloads.perServer';
  static const _trackerLinks = 'downloads.trackerLinks';
  static const _newEpisodes = 'feeds.newEpisodes';
  static const _refreshMinutes = 'feeds.refreshMinutes';
  static const _refreshClosed = 'feeds.refreshInBackground';
  static const _searchDirectory = 'feeds.searchDirectory';
  static const _indexKey = 'feeds.podcastIndexKey';
  static const _indexSecret = 'feeds.podcastIndexSecret';
  static const _syncServer = 'sync.server';
  static const _syncUser = 'sync.username';
  static const _syncPassword = 'sync.password';
  static const _syncDevice = 'sync.deviceId';
  static const _syncSubsSince = 'sync.subscriptionsSince';
  static const _syncActionsSince = 'sync.actionsSince';
  static const _syncKnownFeeds = 'sync.knownFeeds';
  static const _syncLast = 'sync.lastSync';
  static const _syncError = 'sync.lastError';
  static const _syncSummary = 'sync.lastSummary';
  static const _syncMerged = 'sync.mergedAll';
  static const _oldestFirst = 'lists.oldestFirstPodcasts';
  static const _hidePlayedPodcast = 'lists.podcastHidePlayed';
  static const _downloadsSort = 'lists.downloadsSort';
  static const _downloadsHidePlayed = 'lists.downloadsHidePlayed';
  static const _swipeRight = 'lists.swipeRight';
  static const _swipeLeft = 'lists.swipeLeft';
  static const _tabOrder = 'tabs.order';
  static const _tabHidden = 'tabs.hidden';
  static const _tabCounts = 'tabs.counts';
  static const _queueArtwork = 'lists.queueArtwork';
  static const _version = 'app.settingsVersion';
  static const _showAdvanced = 'app.showAdvanced';
  static const _failuresRetriedFor = 'app.failuresRetriedFor';
  static const _checkUpdates = 'app.checkUpdates';
  static const _updateCheckedAt = 'app.updateCheckedAt';
  static const _foundUpdate = 'app.foundUpdate';
  static const _updateAnnounced = 'app.updateAnnounced';
  static String _skipMode(SegmentCategory c) => 'skip.${c.name}';

  static bool Function(String) _nameOf(List<Enum> values) =>
      (v) => values.any((e) => e.name == v);

  static List<SettingsGroup> _groups(SettingsStore store) {
    SettingsGroup group(String key, List<Setting> items) =>
        SettingsGroup(key: key, items: items, store: store);
    return [
      group('appearance', [
        StringSetting(
          key: 'themeMode',
          defaultValue: 'system',
          validator: _nameOf(ThemeMode.values),
        ),
        IntSetting(
          key: 'accent',
          defaultValue: Appearance.defaultAccent.toARGB32(),
        ),
      ]),
      group('playback', [
        IntSetting(
          key: 'skipBackSeconds',
          defaultValue: 15,
          validator: (v) => v >= 5 && v <= 120,
        ),
        IntSetting(
          key: 'skipForwardSeconds',
          defaultValue: 30,
          validator: (v) => v >= 5 && v <= 300,
        ),
        DoubleSetting(
          key: 'speed',
          defaultValue: 1.0,
          validator: (v) => v >= 0.5 && v <= 3.0,
        ),
        BoolSetting(key: 'autoPlayNext', defaultValue: true),
        IntSetting(
          key: 'almostDonePercent',
          defaultValue: 15,
          validator: (v) => v >= 0 && v <= 50,
        ),
        BoolSetting(key: 'normalizeVolume', defaultValue: false),
        StringSetting(
          key: 'whenOthersSpeak',
          defaultValue: DuckBehavior.pause.name,
          validator: _nameOf(DuckBehavior.values),
        ),
        StringSetting(key: 'lastEpisode', defaultValue: ''),
      ]),
      group('controls', [
        StringSetting(
          key: 'left',
          defaultValue: ControlButton.back.name,
          validator: _nameOf(ControlLayout.leftOptions),
        ),
        StringSetting(
          key: 'right',
          defaultValue: ControlButton.forward.name,
          validator: _nameOf(ControlLayout.rightOptions),
        ),
        StringListSetting(
          key: 'extras',
          defaultValue: [
            ControlButton.next.name,
            ControlButton.nextChapter.name,
          ],
        ),
      ]),
      group('downloads', [
        BoolSetting(key: 'deletePlayed', defaultValue: false),
        BoolSetting(key: 'autoDownload', defaultValue: false),
        IntSetting(
          key: 'keepDownloads',
          defaultValue: 3,
          validator: (v) => v >= 1 && v <= 100,
        ),
        BoolSetting(key: 'wifiOnly', defaultValue: true),
        BoolSetting(key: 'addToQueue', defaultValue: true),
        IntSetting(
          key: 'perServer',
          defaultValue: 2,
          validator: (v) => v >= 1 && v <= 10,
        ),
        StringSetting(
          key: 'trackerLinks',
          defaultValue: TrackerLinks.ifNeeded.name,
          validator: _nameOf(TrackerLinks.values),
        ),
      ]),
      group('feeds', [
        BoolSetting(key: 'refreshInBackground', defaultValue: true),
        StringSetting(
          key: 'newEpisodes',
          defaultValue: NewEpisodeAction.inbox.name,
          validator: (v) => NewEpisodeAction.parse(v) != null,
        ),
        IntSetting(
          key: 'refreshMinutes',
          defaultValue: 60,
          validator: (v) => v >= 0 && v <= 24 * 60,
        ),
        StringSetting(
          key: 'searchDirectory',
          defaultValue: SearchDirectory.itunes.name,
          validator: _nameOf(SearchDirectory.values),
        ),
        StringSetting(key: 'podcastIndexKey', defaultValue: ''),
        StringSetting(key: 'podcastIndexSecret', defaultValue: ''),
      ]),
      group('sync', [
        StringSetting(key: 'server', defaultValue: ''),
        StringSetting(key: 'username', defaultValue: ''),
        StringSetting(key: 'password', defaultValue: ''),
        StringSetting(key: 'deviceId', defaultValue: ''),
        IntSetting(key: 'subscriptionsSince', defaultValue: 0),
        IntSetting(key: 'actionsSince', defaultValue: 0),
        StringListSetting(key: 'knownFeeds', defaultValue: const []),
        StringSetting(key: 'lastSync', defaultValue: ''),
        StringSetting(key: 'lastError', defaultValue: ''),
        StringSetting(key: 'lastSummary', defaultValue: ''),
        BoolSetting(key: 'mergedAll', defaultValue: false),
      ]),
      group('lists', [
        StringListSetting(key: 'oldestFirstPodcasts', defaultValue: const []),
        BoolSetting(key: 'podcastHidePlayed', defaultValue: false),
        StringSetting(
          key: 'downloadsSort',
          defaultValue: EpisodeSort.newest.name,
          validator: _nameOf(EpisodeSort.values),
        ),
        BoolSetting(key: 'downloadsHidePlayed', defaultValue: false),
        StringSetting(
          key: 'swipeRight',
          defaultValue: SwipeAction.queue.name,
          validator: (v) => SwipeAction.values.any((a) => a.name == v),
        ),
        StringSetting(
          key: 'swipeLeft',
          defaultValue: SwipeAction.played.name,
          validator: (v) => SwipeAction.values.any((a) => a.name == v),
        ),
        BoolSetting(key: 'queueArtwork', defaultValue: true),
      ]),
      group('tabs', [
        StringListSetting(
          key: 'order',
          defaultValue: [for (final t in AppTab.values) t.name],
        ),
        StringListSetting(key: 'hidden', defaultValue: const []),
        BoolSetting(key: 'counts', defaultValue: true),
      ]),
      group('skip', [
        for (final c in SegmentCategory.values)
          StringSetting(
            key: c.name,
            defaultValue: SkipMode.auto.name,
            validator: (v) => SkipMode.values.any((m) => m.name == v),
          ),
      ]),
      // Bumped by one-off migrations (see [migrateFrom]).
      group('app', [
        IntSetting(key: 'settingsVersion', defaultValue: 0),
        BoolSetting(key: 'showAdvanced', defaultValue: false),
        StringSetting(key: 'failuresRetriedFor', defaultValue: ''),
        BoolSetting(key: 'checkUpdates', defaultValue: true),
        StringSetting(key: 'updateCheckedAt', defaultValue: ''),
        StringSetting(key: 'foundUpdate', defaultValue: ''),
        StringSetting(key: 'updateAnnounced', defaultValue: ''),
      ]),
    ];
  }

  /// Loads the settings. [testing] uses plain `SharedPreferences`, which tests
  /// fake with `SharedPreferences.setMockInitialValues`.
  static Future<AppSettings> load({bool testing = false}) async {
    final store = SettingsStore(forceRegularSharedPreferences: testing);
    final s = EasySettings(store: store);
    _groups(store).forEach(s.register);
    await s.init();
    return AppSettings._(s);
  }

  /// One-off import of values the app kept in its database before version 1
  /// (`settings` table, key `skip.<category>`).
  Future<void> migrateFrom(Future<String?> Function(String key) legacy) async {
    if (_s.getInt(_version) >= 1) return;
    for (final c in SegmentCategory.values) {
      final v = await legacy('skip.${c.name}');
      if (v != null && SkipMode.values.any((m) => m.name == v)) {
        await _s.setString(_skipMode(c), v);
      }
    }
    await _s.setInt(_version, 1);
  }

  // ---- backup -------------------------------------------------------------

  /// Not in a backup's settings: this install's own state (with the password),
  /// and what the backup keeps with the podcasts. A setting added later is
  /// backed up unless it's listed here.
  static bool _notBackedUp(String key) =>
      key.startsWith('sync.') ||
      const {
        // Someone's own key: not for everyone the file is given to.
        _indexKey,
        _indexSecret,
        _version,
        _failuresRetriedFor,
        _updateCheckedAt,
        _foundUpdate,
        _updateAnnounced,
        _lastEpisode,
        _oldestFirst,
      }.contains(key);

  /// Every setting worth a backup, by key.
  Map<String, Object> toBackup() => {
    for (final MapEntry(key: group, value: g) in _s.groups.entries)
      for (final s in g.items)
        if (!_notBackedUp('$group.${s.key}'))
          '$group.${s.key}': _s.get<dynamic>('$group.${s.key}') as Object,
  };

  /// Takes over the settings of a backup. Returns the keys left alone: ones
  /// this version doesn't have, or with values it can't use.
  Future<List<String>> restoreBackup(Map<String, Object?> values) async {
    final known = toBackup();
    final ignored = <String>[];
    for (final MapEntry(:key, :value) in values.entries) {
      // JSON (and browsers) don't tell 1.0 from 1.
      final Object? v = switch ((known[key], value)) {
        (final bool _, final bool v) => v,
        // Doubles first: in a browser every int is one too.
        (final double _, final num v) when _isDouble(key) => v.toDouble(),
        (final int _, final num v) when v.isFinite && v == v.roundToDouble() =>
          v.toInt(),
        (final String _, final String v) => v,
        (final List<String> _, final List<Object?> v)
            when v.every((e) => e is String) =>
          v.cast<String>().toList(),
        _ => null,
      };
      try {
        v == null ? ignored.add(key) : await _s.setValue(key, v);
      } on SettingValidationException {
        ignored.add(key);
      }
    }
    appearance.value = _readAppearance();
    tabs.value = _readTabs();
    queueArtwork.value = _s.getBool(_queueArtwork);
    return ignored;
  }

  bool _isDouble(String key) {
    final [group, name] = key.split('.');
    return _s.groups[group]!.items.any(
      (s) => s.key == name && s is DoubleSetting,
    );
  }

  // ---- appearance ---------------------------------------------------------

  /// The current look; the app rebuilds its theme when this changes.
  late final appearance = ValueNotifier(_readAppearance());

  Appearance _readAppearance() => Appearance(
    mode:
        ThemeMode.values
            .where((m) => m.name == _s.getString(_themeMode))
            .firstOrNull ??
        ThemeMode.system,
    accent: Color(_s.getInt(_accent)),
  );

  Future<void> setThemeMode(ThemeMode m) async {
    appearance.value = appearance.value.copyWith(mode: m);
    await _s.setString(_themeMode, m.name);
  }

  Future<void> setAccent(Color c) async {
    appearance.value = appearance.value.copyWith(accent: c);
    await _s.setInt(_accent, c.toARGB32());
  }

  // ---- tabs ---------------------------------------------------------------

  /// The navigation bar's tabs; the app's frame rebuilds when this changes.
  late final tabs = ValueNotifier(_readTabs());

  TabLayout _readTabs() => TabLayout.parse(
    _s.getStringList(_tabOrder),
    _s.getStringList(_tabHidden),
    counts: _s.getBool(_tabCounts),
  );

  Future<void> setTabs(TabLayout l) async {
    tabs.value = l;
    await _s.setMultiple({
      _tabOrder: [for (final t in l.order) t.name],
      _tabHidden: [
        for (final t in l.order)
          if (l.hidden.contains(t)) t.name,
      ],
      _tabCounts: l.counts,
    });
  }

  // ---- playback -----------------------------------------------------------

  Duration get skipBack => Duration(seconds: _s.getInt(_skipBack));
  Duration get skipForward => Duration(seconds: _s.getInt(_skipForward));
  Future<void> setSkipBack(Duration d) => _s.setInt(_skipBack, d.inSeconds);
  Future<void> setSkipForward(Duration d) =>
      _s.setInt(_skipForward, d.inSeconds);

  @override
  double get speed => _s.getDouble(_speed);
  Future<void> setSpeed(double v) => _s.setDouble(_speed, v);

  /// After an episode ends, play the next one in the queue.
  bool get autoPlayNext => _s.getBool(_autoPlayNext);
  Future<void> setAutoPlayNext(bool v) => _s.setBool(_autoPlayNext, v);

  /// Skipping to the next episode with at most this share left (0 to 1; 0 is
  /// off) counts as having finished it.
  double get almostDone => _s.getInt(_almostDone) / 100;
  Future<void> setAlmostDone(double share) =>
      _s.setInt(_almostDone, (share * 100).round());

  /// Even out loudness between shows and episodes (podcasts can override).
  @override
  bool get normalizeVolume => _s.getBool(_normalize);
  Future<void> setNormalizeVolume(bool v) => _s.setBool(_normalize, v);

  /// When navigation or a spoken notification talks over playback.
  DuckBehavior get duckBehavior => DuckBehavior.parse(_s.getString(_duck));
  Future<void> setDuckBehavior(DuckBehavior b) => _s.setString(_duck, b.name);

  /// The episode in the player, restored at startup (`feedUrl\nguid`).
  (String, String)? get lastEpisode {
    final parts = _s.getString(_lastEpisode).split('\n');
    return parts.length == 2 ? (parts[0], parts[1]) : null;
  }

  Future<void> setLastEpisode((String, String)? key) =>
      _s.setString(_lastEpisode, key == null ? '' : '${key.$1}\n${key.$2}');

  /// The system media controls' buttons.
  ControlLayout get mediaButtons {
    const d = ControlLayout();
    final left = ControlButton.parse(_s.getString(_buttonLeft));
    final right = ControlButton.parse(_s.getString(_buttonRight));
    return d.copyWith(
      left: ControlLayout.leftOptions.contains(left) ? left : null,
      right: ControlLayout.rightOptions.contains(right) ? right : null,
      extras: [
        for (final n in _s.getStringList(_buttonExtras))
          ?ControlButton.parse(n),
      ],
    );
  }

  Future<void> setMediaButtons(ControlLayout l) => _s.setMultiple({
    _buttonLeft: l.left.name,
    _buttonRight: l.right.name,
    _buttonExtras: [for (final b in l.extras) b.name],
  });

  // ---- downloads ----------------------------------------------------------

  /// Delete an episode's download once it's played.
  /// Show technical details (feed and file addresses, ids, detection errors)
  /// in episode and podcast menus.
  bool get showAdvanced => _s.getBool(_showAdvanced);
  Future<void> setShowAdvanced(bool v) => _s.setBool(_showAdvanced, v);

  /// The app version that last cleared ad detection failures, so a new version
  /// (perhaps one that reads more files) tries those episodes again once.
  String get failuresRetriedFor => _s.getString(_failuresRetriedFor);
  Future<void> setFailuresRetriedFor(String v) =>
      _s.setString(_failuresRetriedFor, v);

  /// Look for a new version of the app about once a day (where it updates
  /// itself).
  bool get checkUpdates => _s.getBool(_checkUpdates);
  Future<void> setCheckUpdates(bool v) => _s.setBool(_checkUpdates, v);

  /// When that last worked.
  DateTime? get updateCheckedAt =>
      DateTime.tryParse(_s.getString(_updateCheckedAt));
  Future<void> setUpdateCheckedAt(DateTime t) =>
      _s.setString(_updateCheckedAt, t.toIso8601String());

  /// The update it found (`AppUpdate.encode`); empty if none.
  String get foundUpdate => _s.getString(_foundUpdate);
  Future<void> setFoundUpdate(String v) => _s.setString(_foundUpdate, v);

  /// The last version the listener was told about.
  String get updateAnnounced => _s.getString(_updateAnnounced);
  Future<void> setUpdateAnnounced(String v) =>
      _s.setString(_updateAnnounced, v);

  bool get deletePlayed => _s.getBool(_deletePlayed);
  Future<void> setDeletePlayed(bool v) => _s.setBool(_deletePlayed, v);

  /// Download new episodes automatically (podcasts can override).
  @override
  bool get autoDownload => _s.getBool(_autoDownload);
  Future<void> setAutoDownload(bool v) => _s.setBool(_autoDownload, v);

  /// Auto-download keeps this many unplayed episodes downloaded per podcast.
  @override
  int get keepDownloads => _s.getInt(_keepDownloads);
  Future<void> setKeepDownloads(int v) => _s.setInt(_keepDownloads, v);

  /// Automatic downloads wait for Wi-Fi (on platforms that can tell).
  bool get wifiOnly => _s.getBool(_wifiOnly);
  Future<void> setWifiOnly(bool v) => _s.setBool(_wifiOnly, v);

  /// Episodes you download (yourself) go to the end of the queue.
  bool get queueDownloads => _s.getBool(_queueDownloads);
  Future<void> setQueueDownloads(bool v) => _s.setBool(_queueDownloads, v);

  /// Downloads at once from one server.
  int get downloadsPerServer => _s.getInt(_perServer);

  /// Whether episodes are fetched straight from their podcast's host.
  TrackerLinks get trackerLinks =>
      TrackerLinks.parse(_s.getString(_trackerLinks));
  Future<void> setTrackerLinks(TrackerLinks t) =>
      _s.setString(_trackerLinks, t.name);
  Future<void> setDownloadsPerServer(int n) => _s.setInt(_perServer, n);

  // ---- feeds --------------------------------------------------------------

  @override
  NewEpisodeAction get newEpisodes =>
      NewEpisodeAction.parse(_s.getString(_newEpisodes)) ??
      NewEpisodeAction.inbox;
  Future<void> setNewEpisodes(NewEpisodeAction a) =>
      _s.setString(_newEpisodes, a.name);

  /// Feeds refresh this often while the app runs (0: only by hand).
  /// Also check feeds while the app is closed (Android, iOS).
  bool get refreshInBackground => _s.getBool(_refreshClosed);
  Future<void> setRefreshInBackground(bool v) => _s.setBool(_refreshClosed, v);

  Duration get refreshInterval => Duration(minutes: _s.getInt(_refreshMinutes));

  /// Where podcast search looks.
  SearchDirectory get searchDirectory =>
      SearchDirectory.parse(_s.getString(_searchDirectory));
  Future<void> setSearchDirectory(SearchDirectory d) =>
      _s.setString(_searchDirectory, d.name);

  /// The listener's own Podcast Index key, or null if not given.
  PodcastIndexKey? get podcastIndexKey {
    final key = _s.getString(_indexKey), secret = _s.getString(_indexSecret);
    return key.isEmpty || secret.isEmpty ? null : (key: key, secret: secret);
  }

  Future<void> setPodcastIndexKey(PodcastIndexKey? k) async {
    await _s.setString(_indexKey, k?.key.trim() ?? '');
    await _s.setString(_indexSecret, k?.secret.trim() ?? '');
  }

  Future<void> setRefreshInterval(Duration d) =>
      _s.setInt(_refreshMinutes, d.inMinutes);

  // ---- sync (gpodder.net API v2) -----------------------------------------

  /// Server, username and password; null when sync is off.
  SyncAccount? get syncAccount {
    final server = _s.getString(_syncServer);
    if (server.isEmpty) return null;
    return SyncAccount(
      server,
      _s.getString(_syncUser),
      _s.getString(_syncPassword),
    );
  }

  /// Signs in (or out, with null). Signing in starts from a clean slate.
  Future<void> setSyncAccount(SyncAccount? a) => _s.setMultiple({
    _syncServer: a?.server ?? '',
    _syncUser: a?.username ?? '',
    _syncPassword: a?.password ?? '',
    _syncSubsSince: 0,
    _syncActionsSince: 0,
    _syncKnownFeeds: <String>[],
    _syncLast: '',
    _syncError: '',
    _syncSummary: '',
    _syncMerged: false,
  });

  /// This install's device id on the server (made once).
  String get syncDeviceId => _s.getString(_syncDevice);
  Future<void> setSyncDeviceId(String id) => _s.setString(_syncDevice, id);

  int get syncSubscriptionsSince => _s.getInt(_syncSubsSince);
  int get syncActionsSince => _s.getInt(_syncActionsSince);

  /// The feeds as of the last sync: the baseline local changes are found
  /// against.
  Set<String> get syncKnownFeeds => _s.getStringList(_syncKnownFeeds).toSet();

  /// Whether the account's full subscription list was merged in once.
  bool get syncMergedAll => _s.getBool(_syncMerged);

  Future<void> saveSyncState({
    int? subscriptionsSince,
    int? actionsSince,
    Set<String>? knownFeeds,
    bool? mergedAll,
  }) => _s.setMultiple({
    _syncSubsSince: ?subscriptionsSince,
    _syncActionsSince: ?actionsSince,
    _syncMerged: ?mergedAll,
    if (knownFeeds != null) _syncKnownFeeds: knownFeeds.toList(),
  });

  /// When the last sync finished, and the error if it failed.
  DateTime? get lastSync => DateTime.tryParse(_s.getString(_syncLast));
  String get lastSyncError => _s.getString(_syncError);

  /// What the last successful sync did, for the sync screen.
  String get lastSyncSummary => _s.getString(_syncSummary);
  Future<void> setSyncResult({
    required DateTime at,
    String error = '',
    String? summary,
  }) => _s.setMultiple({
    _syncLast: at.toIso8601String(),
    _syncError: error,
    _syncSummary: ?summary,
  });

  // ---- list order ----------------------------------------------------------

  /// A podcast page's order (serial shows read best oldest first).
  EpisodeSort podcastSort(String feedUrl) =>
      _s.getStringList(_oldestFirst).contains(feedUrl)
      ? EpisodeSort.oldest
      : EpisodeSort.newest;

  Future<void> setPodcastSort(String feedUrl, EpisodeSort sort) {
    final set = _s.getStringList(_oldestFirst).toSet();
    sort == EpisodeSort.oldest ? set.add(feedUrl) : set.remove(feedUrl);
    return _s.setStringList(_oldestFirst, set.toList());
  }

  bool get podcastHidePlayed => _s.getBool(_hidePlayedPodcast);
  Future<void> setPodcastHidePlayed(bool v) =>
      _s.setBool(_hidePlayedPodcast, v);

  EpisodeSort get downloadsSort =>
      EpisodeSort.parse(_s.getString(_downloadsSort));
  Future<void> setDownloadsSort(EpisodeSort s) =>
      _s.setString(_downloadsSort, s.name);

  bool get downloadsHidePlayed => _s.getBool(_downloadsHidePlayed);
  Future<void> setDownloadsHidePlayed(bool v) =>
      _s.setBool(_downloadsHidePlayed, v);

  // ---- lists --------------------------------------------------------------

  SwipeAction get swipeRight => _swipe(_swipeRight);
  SwipeAction get swipeLeft => _swipe(_swipeLeft);
  Future<void> setSwipeRight(SwipeAction a) =>
      _s.setString(_swipeRight, a.name);
  Future<void> setSwipeLeft(SwipeAction a) => _s.setString(_swipeLeft, a.name);

  /// Show episode artwork in the queue (beside the drag handle).
  late final queueArtwork = ValueNotifier(_s.getBool(_queueArtwork));
  Future<void> setQueueArtwork(bool v) async {
    queueArtwork.value = v;
    await _s.setBool(_queueArtwork, v);
  }

  SwipeAction _swipe(String key) {
    final v = _s.getString(key);
    return SwipeAction.values.firstWhere(
      (a) => a.name == v,
      orElse: () => SwipeAction.none,
    );
  }

  // ---- skipping -----------------------------------------------------------

  @override
  SkipMode skipMode(SegmentCategory c) {
    final v = _s.getString(_skipMode(c));
    return SkipMode.values.firstWhere(
      (m) => m.name == v,
      orElse: () => SkipMode.auto,
    );
  }

  Future<void> setSkipMode(SegmentCategory c, SkipMode m) =>
      _s.setString(_skipMode(c), m.name);

  void dispose() {
    appearance.dispose();
    tabs.dispose();
    queueArtwork.dispose();
    _s.dispose();
  }
}
