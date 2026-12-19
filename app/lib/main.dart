import 'dart:async';

import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_service_mpris/audio_service_mpris.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'analysis/detector_download.dart';
import 'analysis/analysis_service.dart';
import 'analysis/load_detector.dart';
import 'background/background_refresh.dart';
import 'data/artwork_cache.dart';
import 'data/database.dart';
import 'data/downloads.dart';
import 'data/repository.dart';
import 'playback/audio_handler.dart';
import 'playback/interruptions.dart';
import 'playback/player_service.dart';
import 'playback/web_player.dart';
import 'settings/app_settings.dart';
import 'about/licenses.dart';
import 'state/episode_actions.dart';
import 'state/subscriptions.dart';
import 'sync/sync_service.dart';
import 'state/providers.dart';
import 'ui/app.dart';
import 'update/load_updater.dart';
import 'update/updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  // Desktop playback goes through libmpv (media_kit); mobile uses the platform players.
  if (!kIsWeb) {
    JustAudioMediaKit.ensureInitialized(linux: true, windows: true);
  }
  useWebPlayer();

  final db = AppDatabase();
  final settings = await AppSettings.load();
  await settings.migrateFrom(db.setting);

  final handler = await _initAudio(settings);

  // A new version may read files an older one couldn't: try failures again once.
  try {
    final p = await PackageInfo.fromPlatform();
    final version = '${p.version}+${p.buildNumber}';
    if (settings.failuresRetriedFor != version) {
      await db.clearAnalysisFailures();
      await settings.setFailuresRetriedFor(version);
    }
  } on Object catch (e) {
    debugPrint('Could not check the app version ($e)');
  }

  // On-device ad detection (Rust core). The model loads in the background; if the
  // native library or model is unavailable, the app works without it. On the
  // web it's a separate download, when the listener asks.
  final (analyzer: analyzer, download: detector) = loadDetector();
  final analysis = AnalysisService(
    db: db,
    analyzer: analyzer,
    needsFetch: detector == null
        ? null
        : () => switch (detector.status.phase) {
            DetectorPhase.ready || DetectorPhase.absent => false,
            _ => true,
          },
  );
  final downloads = DownloadService(
    db,
    onDownloaded: analysis.enqueue,
    perServer: () => settings.downloadsPerServer,
    trackerLinks: () => settings.trackerLinks,
  );
  // Downloads that finished while the app was closed.
  unawaited(
    downloads.start().catchError(
      (Object e) => debugPrint('Download tracking unavailable ($e)'),
    ),
  );
  final actions = EpisodeActions(db, downloads, settings);
  final player = PlayerService(
    handler: handler,
    db: db,
    settings: settings,
    actions: actions,
  )..init();
  analysis.completed.listen(player.onSegmentsChanged);
  unawaited(player.restore()); // the episode that was loaded, paused
  // Calls, alarms, navigation prompts, unplugged headphones.
  try {
    await Interruptions.start(
      handler,
      duckBehavior: () => settings.duckBehavior,
    );
  } on Object catch (e) {
    debugPrint('Audio session unavailable ($e)');
  }

  final client = http.Client();
  final repo = PodcastRepository(db: db, client: client);
  // Browsers cache images themselves.
  if (!kIsWeb) {
    try {
      final cache = ArtworkCache(
        Directory('${(await getApplicationCacheDirectory()).path}/artwork'),
        client: client,
      );
      ArtworkCache.instance = cache;
      unawaited(cache.trim());
    } on Object catch (e) {
      debugPrint('No artwork cache ($e)');
    }
  }
  final subscriptions = Subscriptions(
    db: db,
    repo: repo,
    downloads: downloads,
    settings: settings,
  )..start();

  // Sync with a gpodder.net API v2 server, if an account is set.
  final recorder = SyncRecorder(db, settings);
  actions.recorder = recorder;
  player.recorder = recorder;
  final sync =
      SyncService(
          db: db,
          settings: settings,
          subscriptions: subscriptions,
          recorder: recorder,
        )
        ..playing = (() => player.currentKey)
        ..onPlayed = actions.playedAlready;
  sync.start();
  unawaited(BackgroundRefresh.schedule(settings));

  Updater? updater;
  try {
    updater = await loadUpdater(settings, client);
    unawaited(updater?.start());
  } on Object catch (e) {
    debugPrint('No updates ($e)');
  }

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        settingsProvider.overrideWithValue(settings),
        playerServiceProvider.overrideWithValue(player),
        downloadServiceProvider.overrideWithValue(downloads),
        episodeActionsProvider.overrideWithValue(actions),
        repositoryProvider.overrideWithValue(repo),
        subscriptionsProvider.overrideWithValue(subscriptions),
        syncServiceProvider.overrideWithValue(sync),
        analysisServiceProvider.overrideWithValue(analysis),
        detectorDownloadProvider.overrideWithValue(detector),
        updaterProvider.overrideWithValue(updater),
      ],
      child: const PodfreeApp(),
    ),
  );
}

/// The system media session on every platform: Android notification, lock
/// screen and Android Auto; iOS/macOS Now Playing; Linux MPRIS (desktop media
/// widgets, media keys); Windows media overlay (SMTC). If the session can't
/// start (e.g. no D-Bus session on Linux), playback still works without it.
Future<PodfreeAudioHandler> _initAudio(AppSettings settings) async {
  if (!kIsWeb && Platform.isLinux) {
    AudioServiceMpris.init(
      dBusName: 'podfree',
      identity: 'Podfree',
      desktopEntry: 'com.zeyus.podfree',
      minimumRate: 0.5,
      maximumRate: 3.0,
      canControl: true,
      canPlay: true,
      canPause: true,
      canGoNext: true,
      canGoPrevious: true,
    );
  }
  try {
    return await AudioService.init(
      builder: PodfreeAudioHandler.platform,
      config: AudioServiceConfig(
        androidNotificationChannelId: 'com.zeyus.podfree.playback',
        androidNotificationChannelName: 'Playback',
        androidStopForegroundOnPause: true,
        fastForwardInterval: settings.skipForward,
        rewindInterval: settings.skipBack,
        // Android Auto shows the browse tree as lists, artwork as grid tiles.
        androidBrowsableRootExtras: const {
          'android.media.browse.CONTENT_STYLE_SUPPORTED': true,
          'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT': 1,
          'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT': 1,
        },
      ),
    );
  } on Object catch (e) {
    debugPrint('Media session unavailable ($e); playing without it');
    return PodfreeAudioHandler.platform();
  }
}
