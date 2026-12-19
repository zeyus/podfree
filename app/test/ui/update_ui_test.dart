import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/update_ui.dart';
import 'package:podfree/update/updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../update/updater_test.dart' show release;

void main() {
  late AppSettings settings;
  late String latest;

  Future<Updater?> pump(WidgetTester tester, {bool updates = true}) async {
    settings = (await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      return AppSettings.load(testing: true);
    }))!;
    addTearDown(settings.dispose);
    final updater = !updates
        ? null
        : Updater(
            settings: settings,
            client: MockClient(
              (_) async => http.Response(jsonEncode(release(latest)), 200),
            ),
            installed: '0.6.2',
            abi: 'arm64-v8a',
            folder: Directory('/nonexistent/updates'),
            download: (_, _, _) async => throw const HttpException('offline'),
            open: (_) async => true,
          );
    if (updater != null) addTearDown(updater.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWithValue(settings),
          updaterProvider.overrideWithValue(updater),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                UpdateTile(),
                UpdateSettings(),
                UpdateDot(child: Icon(Icons.settings)),
              ],
            ),
          ),
        ),
      ),
    );
    return updater;
  }

  testWidgets("shows nothing where the app doesn't update itself", (
    tester,
  ) async {
    await pump(tester, updates: false);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets('says when there is nothing newer', (tester) async {
    latest = '0.6.2';
    await pump(tester);
    expect(find.text('You have 0.6.2'), findsOneWidget);
    await tester.tap(find.text('Check for updates now'));
    await tester.pumpAndSettle();
    expect(find.text('You have the latest version'), findsOneWidget);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
  });

  testWidgets('shows an update with its notes; a failure can be repeated', (
    tester,
  ) async {
    latest = '0.7.0';
    await pump(tester);
    await tester.tap(find.text('Check for updates now'));
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    expect(find.textContaining('• One thing.'), findsOneWidget);
    // Real files, so outside the test's fake time.
    await tester.runAsync(() async {
      await tester.tap(find.textContaining('Download and install'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text("Couldn't download it. Try again."), findsOneWidget);
    expect(find.textContaining('Download and install'), findsOneWidget);
  });

  testWidgets('the daily look can be turned off', (tester) async {
    latest = '0.6.2';
    await pump(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(settings.checkUpdates, isFalse);
  });
}
