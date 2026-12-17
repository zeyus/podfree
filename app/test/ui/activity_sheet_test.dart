import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/analysis/analysis_service.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/activity_sheet.dart';

class _Downloads extends Mock implements DownloadService {}

class _Analysis extends Mock implements AnalysisService {}

Episode _ep(String guid) => Episode(
  guid: guid,
  feedUrl: 'https://feed.example/rss',
  title: 'Episode $guid',
  audioUrl: 'https://cdn.example/$guid.mp3',
  localPath: '/tmp/$guid.mp3',
);

String _key(Episode e) => '${e.feedUrl}\n${e.guid}';

void main() {
  setUpAll(() => registerFallbackValue(_ep('x')));

  testWidgets('hidden when idle; lists downloads and ad detection with stop '
      'buttons', (tester) async {
    // Tall enough for the half-open sheet to show every row.
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dl = _Downloads();
    final an = _Analysis();
    final downloads = StreamController<Map<String, double>>.broadcast();
    final analysis = StreamController<Map<String, double>>.broadcast();
    addTearDown(() {
      unawaited(downloads.close());
      unawaited(analysis.close());
    });
    final a = _ep('a'), b = _ep('b'), c = _ep('c');
    when(() => dl.titleOf(any())).thenAnswer(
      (i) =>
          'Episode ${(i.positionalArguments.first as String).split('\n').last}',
    );
    when(() => dl.hasStarted(_key(c))).thenReturn(true);
    when(() => dl.hasStarted(_key(_ep('d')))).thenReturn(false);
    when(() => dl.cancel(any())).thenAnswer((_) async {});
    when(() => an.running).thenReturn(a);
    when(() => an.waiting).thenReturn([b]);
    when(() => an.cancel(any(), remember: any(named: 'remember')))
        .thenAnswer((_) async {});
    when(an.cancelAll).thenAnswer((_) async {});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadServiceProvider.overrideWithValue(dl),
          analysisServiceProvider.overrideWithValue(an),
          downloadsProvider.overrideWith((ref) => downloads.stream),
          analysisProgressProvider.overrideWith((ref) => analysis.stream),
        ],
        child: MaterialApp(
          home: Scaffold(appBar: AppBar(actions: const [ActivityButton()])),
        ),
      ),
    );
    // Stream events reach the widgets a frame or two later.
    Future<void> flush() async {
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }
    }

    downloads.add({});
    analysis.add({});
    await flush();
    expect(find.byType(IconButton), findsNothing);

    downloads.add({_key(c): 0.5, _key(_ep('d')): 0});
    analysis.add({_key(a): 0.25, _key(b): 0});
    await flush();
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.byTooltip('In progress'));
    await tester.pumpAndSettle();

    expect(find.text('Downloading (2)'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Waiting for a free slot on its server'), findsOneWidget);
    expect(find.text('Finding ads (2)'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('Waiting'), findsOneWidget);

    // A progress tick updates the row.
    analysis.add({_key(a): 0.75, _key(b): 0});
    await flush();
    expect(find.text('75%'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancel download').first);
    verify(() => dl.cancel(_key(c))).called(1);
    await tester.tap(find.byTooltip('Stop detecting ads').last);
    verify(() => an.cancel(b, remember: true)).called(1);
    await tester.tap(find.text('Stop all'));
    verify(an.cancelAll).called(1);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(seconds: 30)));
}
