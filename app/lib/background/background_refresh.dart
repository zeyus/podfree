import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import '../data/database.dart';
import '../data/downloads.dart';
import '../data/repository.dart';
import '../settings/app_settings.dart';
import '../state/subscriptions.dart';

/// Checks feeds (and starts auto-downloads) while the app is closed, on
/// Android (WorkManager) and iOS (background app refresh; iOS decides when).
/// Desktop apps refresh while open.
abstract final class BackgroundRefresh {
  /// Also the iOS task identifier (Info.plist, AppDelegate).
  static const name = 'com.zeyus.podfree.refresh';

  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Schedules (or cancels) the job to match the settings. Call at startup
  /// and when they change.
  static Future<void> schedule(AppSettings settings) async {
    if (!supported) return;
    try {
      final wm = Workmanager();
      await wm.initialize(backgroundRefreshMain);
      final every = settings.refreshInterval;
      if (every == Duration.zero || !settings.refreshInBackground) {
        await wm.cancelByUniqueName(name);
        return;
      }
      await wm.registerPeriodicTask(
        name,
        name,
        // Android's shortest period is 15 minutes.
        frequency: every < const Duration(minutes: 15)
            ? const Duration(minutes: 15)
            : every,
        constraints: Constraints(
          networkType: NetworkType.connected,
          requiresBatteryNotLow: true,
        ),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } on Object catch (e) {
      debugPrint('Background refresh unavailable ($e)');
    }
  }
}

/// Runs in a background isolate, without the UI.
@pragma('vm:entry-point')
void backgroundRefreshMain() {
  Workmanager().executeTask((task, _) async {
    DartPluginRegistrant.ensureInitialized();
    final db = AppDatabase();
    final settings = await AppSettings.load();
    final client = http.Client();
    try {
      await refreshInBackground(
        db: db,
        settings: settings,
        repo: PodcastRepository(db: db, client: client),
      );
      return true;
    } on Object catch (e) {
      debugPrint('Background refresh failed: $e');
      return false;
    } finally {
      client.close();
      settings.dispose();
      await db.close();
    }
  });
}

/// One background pass: refresh the feeds that are due, applying each
/// podcast's rules (New, queue, auto-download). Downloads are handed to the
/// system and recorded by the app when it next starts.
@visibleForTesting
Future<void> refreshInBackground({
  required AppDatabase db,
  required AppSettings settings,
  required PodcastRepository repo,
  DownloadService? downloads,
}) async {
  final every = settings.refreshInterval;
  if (every == Duration.zero) return;
  final subs = Subscriptions(
    db: db,
    repo: repo,
    downloads:
        downloads ??
        DownloadService(
          db,
          background: true,
          perServer: () => settings.downloadsPerServer,
          trackerLinks: () => settings.trackerLinks,
        ),
    settings: settings,
  );
  // A little slack: the system runs jobs roughly, not to the minute.
  final before = await db.podcastRows();
  await subs.refreshAll(ifOlderThan: every * 0.8);
  final after = await db.podcastRows();
  var refreshed = 0;
  for (var i = 0; i < after.length && i < before.length; i++) {
    if (after[i].refreshedAt != before[i].refreshedAt) refreshed++;
  }
  debugPrint('background refresh: $refreshed of ${after.length} feeds checked');
}
