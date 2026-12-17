import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/data/backup.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/list_order.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/playback/player_service.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/state/subscriptions.dart';
import 'package:podfree/sync/sync_service.dart';
import 'package:podfree/ui/backup_flows.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Mock implements PlayerService {}

class _Subs extends Mock implements Subscriptions {}

class _Downloads extends Mock implements DownloadService {}

class _Sync extends Mock implements SyncService {}

class _Ep extends Fake implements Episode {}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => registerFallbackValue(_Ep()));
  const one = 'https://one.example/rss';
  final file = File('test/data/fixtures/backup_v1.json').readAsBytesSync();
  Future<Backup> backup(WidgetTester tester) async =>
      (await tester.runAsync(() => Backup.read(file)))!;

  Future<Future<RestoreChoice?>> open(
    WidgetTester tester, {
    bool newer = false,
    bool signedIn = false,
  }) async {
    final b = await backup(tester);
    final result = Completer<RestoreChoice?>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result.complete(
              await showDialog<RestoreChoice>(
                context: context,
                builder: (_) =>
                    RestoreDialog(backup: b, newer: newer, signedIn: signedIn),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result.future;
  }

  testWidgets('says what is in it; downloads only when asked', (tester) async {
    final choice = await open(tester);
    expect(find.textContaining('Podfree 0.6.0'), findsOneWidget);
    expect(find.textContaining('2 podcasts'), findsOneWidget);
    expect(find.textContaining('newer version'), findsNothing);
    await tester.tap(find.text('Restore'));
    final c = (await choice)!;
    expect([
      c.podcasts,
      c.progress,
      c.queue,
      c.marks,
      c.settings,
      c.account,
    ], everyElement(isTrue));
    expect(c.downloads, isFalse);
  });

  testWidgets('only the podcasts; another account is not replaced unasked', (
    tester,
  ) async {
    final choice = await open(tester, newer: true, signedIn: true);
    expect(find.textContaining('newer version'), findsOneWidget);
    for (final t in ['Listening progress', 'Queue', 'Ad marks']) {
      await tester.ensureVisible(find.text(t));
      await tester.tap(find.text(t));
    }
    await tester.ensureVisible(find.text('App settings'));
    await tester.tap(find.text('App settings'));
    await tester.pump();
    await tester.tap(find.text('Restore'));
    final c = (await choice)!;
    expect(c.podcasts, isTrue);
    expect([
      c.progress,
      c.queue,
      c.marks,
      c.settings,
      c.account,
      c.downloads,
    ], everyElement(isFalse));
  });

  testWidgets('the running app takes over what was restored', (tester) async {
    final b = await backup(tester);
    final player = _Player(), subs = _Subs(), downloads = _Downloads();
    final sync = _Sync();
    when(() => player.currentKey).thenReturn(null);
    when(() => player.current).thenReturn(null);
    when(player.restore).thenAnswer((_) async {});
    when(player.reloadPrefs).thenAnswer((_) async {});
    when(() => subs.refreshAll(ifOlderThan: any(named: 'ifOlderThan')))
        .thenAnswer((_) async {});
    when(() => downloads.download(any(), wifiOnly: any(named: 'wifiOnly')))
        .thenAnswer((_) async {});
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase(NativeDatabase.memory());
      final settings = await AppSettings.load(testing: true);
      late WidgetRef ref;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            settingsProvider.overrideWithValue(settings),
            playerServiceProvider.overrideWithValue(player),
            subscriptionsProvider.overrideWithValue(subs),
            downloadServiceProvider.overrideWithValue(downloads),
            syncServiceProvider.overrideWithValue(sync),
          ],
          child: Consumer(
            builder: (_, r, _) {
              ref = r;
              return const SizedBox();
            },
          ),
        ),
      );
      final ignored = await restoreBackup(
        ref,
        b,
        const RestoreChoice(account: true, downloads: true),
      );
      expect(ignored, isEmpty);
      expect(settings.podcastSort(one), EpisodeSort.oldest);
      expect(settings.lastEpisode, (one, 'a'));
      expect(settings.syncAccount!.username, 'me');
      expect(settings.speed, 1.25);
      final got = verify(
        () => downloads.download(captureAny(), wifiOnly: false),
      ).captured;
      expect((got.single as Episode).guid, 'a');
      verify(player.restore).called(1);
      verify(player.init).called(1); // skip buttons and modes
      verify(subs.start).called(1);
      verify(sync.start).called(1);
      settings.dispose();
      await db.close();
    });
  });
}
