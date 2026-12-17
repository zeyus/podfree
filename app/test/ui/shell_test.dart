import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/podcast_prefs.dart';
import 'package:podfree/domain/tab_layout.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/podcast_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:podfree/ui/shell.dart';

Widget _app({
  required AppSettings settings,
  AppDatabase? db,
  int Function(AppTab)? counts,
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWithValue(settings),
    if (counts != null) tabCountProvider.overrideWith((ref, t) => counts(t)),
    if (db != null) ...[
      databaseProvider.overrideWithValue(db),
      episodeActionsProvider.overrideWithValue(
        EpisodeActions(db, DownloadService(db), settings),
      ),
    ],
    podcastProvider.overrideWith(
      (ref, feed) => Stream.value(
        Podcast(feedUrl: feed, title: 'The Show', author: 'Host'),
      ),
    ),
    episodesProvider.overrideWith((ref, feed) => Stream.value(const [])),
    podcastPrefsProvider.overrideWith(
      (ref, feed) => Stream.value(PodcastPrefs.none),
    ),
    newEpisodesProvider.overrideWith((ref) => Stream.value(const [])),
    queueProvider.overrideWith((ref) => Stream.value(const [])),
    podcastsProvider.overrideWith((ref) => Stream.value(const [])),
    nowPlayingProvider.overrideWith((ref) => Stream.value(null)),
  ],
  child: const MaterialApp(home: HomeShell()),
);

Future<AppSettings> _settings(
  WidgetTester tester, [
  Map<String, Object> values = const {},
]) async {
  final settings = await tester.runAsync(() async {
    SharedPreferences.setMockInitialValues(values);
    return AppSettings.load(testing: true);
  });
  addTearDown(settings!.dispose);
  return settings;
}

void main() {
  testWidgets('phones get a bottom bar; tabs switch and are built lazily', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(settings: await _settings(tester)));
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('You\'re all caught up'), findsOneWidget);
    // Not opened yet, so not built.
    expect(find.text('Nothing queued', skipOffstage: false), findsNothing);

    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing queued'), findsOneWidget);

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('No podcasts yet'), findsOneWidget);
    // The inbox stays built (kept state), just offstage.
    expect(
      find.text('You\'re all caught up', skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('wide windows get a navigation rail', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(settings: await _settings(tester)));
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('showPodcast opens the podcast in the open tab, once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = await _settings(tester);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(_app(settings: settings, db: db));
    await tester.pump();
    HomeShell.showPodcast('https://feed.example/rss');
    await tester.pumpAndSettle();
    expect(find.byType(PodcastScreen), findsOneWidget);
    expect(find.text('The Show'), findsWidgets);
    // Already on top: not pushed again, so one back returns to New.
    HomeShell.showPodcast('https://feed.example/rss');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PodcastScreen), findsNothing);
    expect(find.text('You\'re all caught up'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  testWidgets('hidden tabs are under More, which names the open one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = await _settings(tester);
    await settings.setTabs(
      TabLayout(
        order: [
          AppTab.queue,
          AppTab.inbox,
          AppTab.library,
          AppTab.downloads,
          AppTab.settings,
        ],
        hidden: {AppTab.downloads, AppTab.library},
      ),
    );
    await tester.pumpWidget(_app(settings: settings));
    await tester.pump();
    // The first tab in the bar is home.
    expect(find.text('Nothing queued'), findsOneWidget);
    final bar = find.byType(NavigationBar);
    final labels = tester
        .widgetList<NavigationDestination>(
          find.descendant(
            of: bar,
            matching: find.byType(NavigationDestination),
          ),
        )
        .map((d) => d.label);
    expect(labels, ['Queue', 'New', 'Settings', 'More']);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('No podcasts yet'), findsOneWidget);
    // "More" now names the hidden tab that's open.
    expect(
      find.descendant(of: bar, matching: find.text('Library')),
      findsOneWidget,
    );
    // Back goes home (the first tab), then leaves.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Nothing queued'), findsOneWidget);

    // Showing a tab again puts it back in the bar.
    await settings.setTabs(settings.tabs.value.toggled(AppTab.downloads));
    await tester.pump();
    expect(
      find.descendant(of: bar, matching: find.text('Downloads')),
      findsOneWidget,
    );
  });

  testWidgets('New and Queue show counts, unless switched off', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = await _settings(tester);
    await tester.pumpWidget(
      _app(
        settings: settings,
        counts: (t) => switch (t) {
          AppTab.inbox => 120,
          AppTab.queue => 3,
          _ => 0,
        },
      ),
    );
    await tester.pump();
    expect(find.text('99+'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await settings.setTabs(settings.tabs.value.copyWith(counts: false));
    await tester.pump();
    expect(find.text('99+'), findsNothing);
    expect(find.text('3'), findsNothing);
  });
}
