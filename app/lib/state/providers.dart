import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../analysis/analysis_service.dart';
import '../analysis/detector_download.dart';
import '../data/database.dart';
import '../data/downloads.dart';
import '../data/repository.dart';
import '../domain/models.dart';
import '../playback/player_service.dart';
import '../settings/app_settings.dart';
import '../domain/podcast_prefs.dart';
import 'episode_actions.dart';
import 'subscriptions.dart';
import '../sync/sync_service.dart';
import '../update/updater.dart';

/// App-wide services. [playerServiceProvider] must be overridden in `main()`,
/// because the audio handler is created during startup.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final httpClientProvider = Provider<http.Client>((ref) {
  final c = http.Client();
  ref.onDispose(c.close);
  return c;
});

final repositoryProvider = Provider<PodcastRepository>(
  (ref) => PodcastRepository(
    db: ref.watch(databaseProvider),
    client: ref.watch(httpClientProvider),
  ),
);

/// Downloads; overridden in `main()` (the player and actions share it).
final downloadServiceProvider = Provider<DownloadService>(
  (ref) =>
      throw UnimplementedError('override downloadServiceProvider in main()'),
);

final playerServiceProvider = Provider<PlayerService>(
  (ref) => throw UnimplementedError('override playerServiceProvider in main()'),
);

/// App settings; overridden in `main()`, where they're loaded before the UI.
final settingsProvider = Provider<AppSettings>(
  (ref) => throw UnimplementedError('override settingsProvider in main()'),
);

/// Feed refreshes and per-podcast rules for new episodes; overridden in `main()`.
final subscriptionsProvider = Provider<Subscriptions>(
  (ref) => throw UnimplementedError('override subscriptionsProvider in main()'),
);

/// gpodder.net API v2 sync; overridden in `main()`.
final syncServiceProvider = Provider<SyncService>(
  (ref) => throw UnimplementedError('override syncServiceProvider in main()'),
);

/// A podcast's own settings (overrides only).
final podcastPrefsProvider = StreamProvider.family<PodcastPrefs, String>(
  (ref, feedUrl) => ref.watch(databaseProvider).watchPrefs(feedUrl),
);

/// Every podcast's overrides, for badges in the library.
final allPodcastPrefsProvider = StreamProvider<Map<String, PodcastPrefs>>(
  (ref) => ref.watch(databaseProvider).watchAllPrefs(),
);

/// What can be done to episodes; overridden in `main()`.
final episodeActionsProvider = Provider<EpisodeActions>(
  (ref) =>
      throw UnimplementedError('override episodeActionsProvider in main()'),
);

/// On-device ad detection; overridden in `main()`, where the model is loaded.
final analysisServiceProvider = Provider<AnalysisService>(
  (ref) =>
      throw UnimplementedError('override analysisServiceProvider in main()'),
);

/// The ad detector's download, where it isn't built in (the web); overridden in
/// `main()`.
final detectorDownloadProvider = Provider<DetectorDownload?>((ref) => null);

/// Updates of the app itself, where it does that (Android); overridden in
/// `main()`.
final updaterProvider = Provider<Updater?>((ref) => null);

// ---- data streams ---------------------------------------------------------

final podcastsProvider = StreamProvider<List<Podcast>>(
  (ref) => ref.watch(databaseProvider).watchPodcasts(),
);

final podcastProvider = StreamProvider.family<Podcast?, String>(
  (ref, feedUrl) => ref.watch(databaseProvider).watchPodcast(feedUrl),
);

final episodesProvider = StreamProvider.family<List<EpisodeRow>, String>(
  (ref, feedUrl) => ref.watch(databaseProvider).watchEpisodes(feedUrl),
);

final episodeProvider = StreamProvider.family<EpisodeRow?, (String, String)>(
  (ref, id) => ref.watch(databaseProvider).watchEpisode(id.$1, id.$2),
);

/// The "New" inbox, newest first.
final newEpisodesProvider = StreamProvider<List<EpisodeItem>>(
  (ref) => ref.watch(databaseProvider).watchNew(),
);

/// Downloaded episodes, newest first.
final downloadedEpisodesProvider = StreamProvider<List<EpisodeItem>>(
  (ref) => ref.watch(databaseProvider).watchDownloaded(),
);

/// The play queue in order.
final queueProvider = StreamProvider<List<EpisodeItem>>(
  (ref) => ref.watch(databaseProvider).watchQueue(),
);

/// Which episodes are queued, for tiles to show it cheaply.
final queueKeysProvider = Provider<AsyncValue<Set<EpisodeKey>>>(
  (ref) => ref
      .watch(queueProvider)
      .whenData((items) => {for (final i in items) i.row.key}),
);

final analysisProgressProvider = StreamProvider<Map<String, double>>((
  ref,
) async* {
  final s = ref.watch(analysisServiceProvider);
  yield s.current;
  yield* s.progress;
});

final detectorStatusProvider = StreamProvider<DetectorStatus?>((ref) async* {
  final d = ref.watch(detectorDownloadProvider);
  yield d?.status;
  if (d != null) yield* d.changes;
});

final downloadsProvider = StreamProvider<DownloadProgress>((ref) async* {
  final s = ref.watch(downloadServiceProvider);
  yield s.current;
  yield* s.progress;
});

final nowPlayingProvider = StreamProvider<NowPlaying?>((ref) async* {
  final p = ref.watch(playerServiceProvider);
  yield p.current;
  yield* p.nowPlaying;
});
