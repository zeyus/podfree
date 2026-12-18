import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/repository.dart';
import 'package:podfree/domain/search_directory.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/search_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppSettings settings;
  late AppDatabase db;
  final asked = <String>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await AppSettings.load(testing: true);
    db = AppDatabase(NativeDatabase.memory());
    asked.clear();
  });
  tearDown(() async {
    settings.dispose();
    await db.close();
  });

  // Every directory answers with one show named after itself.
  final client = MockClient((req) async {
    asked.add(req.url.host);
    final show = {'title': 'From ${req.url.host}', 'author': 'Host'};
    final Object body = switch (req.url.host) {
      'itunes.apple.com' => {
        'results': [
          {
            ...show,
            'collectionName': show['title'],
            'feedUrl': 'https://a.example/1',
          },
        ],
      },
      'api.fyyd.de' => {
        'data': [
          {...show, 'xmlURL': 'https://a.example/2'},
        ],
      },
      _ => [
        {...show, 'url': 'https://a.example/3'},
      ],
    };
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWithValue(settings),
          repositoryProvider.overrideWithValue(
            PodcastRepository(db: db, client: client),
          ),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String q) async {
    await tester.enterText(find.byType(TextField), q);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  testWidgets('searches the default, and another for one search', (
    tester,
  ) async {
    await settings.setSearchDirectory(SearchDirectory.fyyd);
    await open(tester);
    expect(find.textContaining('Searching fyyd'), findsOneWidget);
    await type(tester, 'news');
    expect(find.text('From api.fyyd.de'), findsOneWidget);

    // Switching runs the same search there; the default stays.
    await tester.tap(find.text('fyyd'));
    await tester.pumpAndSettle();
    expect(find.text('Podcast Index'), findsNothing, reason: 'no key');
    await tester.tap(find.text('gpodder.net'));
    await tester.pumpAndSettle();
    expect(find.text('From gpodder.net'), findsOneWidget);
    expect(asked, ['api.fyyd.de', 'gpodder.net']);
    expect(settings.searchDirectory, SearchDirectory.fyyd);
  });

  testWidgets('Podcast Index is offered once there is a key', (tester) async {
    await settings.setPodcastIndexKey((key: 'K', secret: 'S'));
    await open(tester);
    await tester.tap(find.text('iTunes'));
    await tester.pumpAndSettle();
    expect(find.text('Podcast Index'), findsOneWidget);
  });
}
