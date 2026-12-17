import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/library_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

late AppSettings _settings;

Widget _app(List<Podcast> podcasts) => ProviderScope(
  overrides: [
    podcastsProvider.overrideWith((ref) => Stream.value(podcasts)),
    allPodcastPrefsProvider.overrideWith((ref) => Stream.value(const {})),
    settingsProvider.overrideWithValue(_settings),
    nowPlayingProvider.overrideWith((ref) => Stream.value(null)),
  ],
  child: const MaterialApp(home: LibraryScreen()),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _settings = await AppSettings.load(testing: true);
  });
  tearDown(() => _settings.dispose());

  testWidgets('empty library invites a search', (tester) async {
    await tester.pumpWidget(_app(const []));
    await tester.pump();
    expect(find.text('No podcasts yet'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Find podcasts'), findsOneWidget);
  });

  testWidgets('lists followed podcasts', (tester) async {
    await tester.pumpWidget(
      _app(const [
        Podcast(feedUrl: 'a', title: 'Alpha Show', author: 'Ann'),
        Podcast(feedUrl: 'b', title: 'Beta Cast', author: 'Bob'),
      ]),
    );
    await tester.pump();
    expect(find.text('Alpha Show'), findsOneWidget);
    expect(find.text('Beta Cast'), findsOneWidget);
  });
}
