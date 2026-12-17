import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/analysis/detector_download.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/detector_tile.dart';

class _Download implements DetectorDownload {
  _Download(this.status);

  @override
  DetectorStatus status;
  final _changes = StreamController<DetectorStatus>.broadcast();
  int fetches = 0;

  @override
  Stream<DetectorStatus> get changes => _changes.stream;

  @override
  Future<void> fetch() async => fetches++;

  void set(DetectorStatus s) => _changes.add(status = s);
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    DetectorDownload? d, {
    bool untilReady = false,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [detectorDownloadProvider.overrideWithValue(d)],
      child: MaterialApp(
        home: Scaffold(body: DetectorTile(untilReady: untilReady)),
      ),
    ),
  );

  testWidgets('shows nothing where the detector is built in', (tester) async {
    await pump(tester, null);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('is offered with its size, then shows progress', (tester) async {
    final d = _Download(
      const DetectorStatus(DetectorPhase.missing, total: 14 << 20),
    );
    await pump(tester, d, untilReady: true);
    await tester.pump();
    expect(find.textContaining('14 MB'), findsOneWidget);
    await tester.tap(find.text('Get it'));
    expect(d.fetches, 1);

    d.set(
      const DetectorStatus(
        DetectorPhase.fetching,
        done: 7 << 20,
        total: 14 << 20,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Downloading: 7 MB of 14 MB'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.5,
    );

    d.set(const DetectorStatus(DetectorPhase.ready));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('a failure can be tried again', (tester) async {
    final d = _Download(
      const DetectorStatus(DetectorPhase.failed, error: 'offline'),
    );
    await pump(tester, d);
    await tester.pump();
    expect(find.textContaining('offline'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(d.fetches, 1);
  });
}
