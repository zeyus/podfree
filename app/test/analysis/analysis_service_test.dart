import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/analysis/ad_analyzer.dart';
import 'package:podfree/analysis/analysis_service.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/ui/ad_status.dart';

/// An analyzer the test drives by hand.
class FakeAnalyzer implements AdAnalyzer {
  FakeAnalyzer([this.modelId = 'model-a']);

  @override
  final String modelId;

  final calls = <String, StreamController<AnalyzerUpdate>>{};
  final cancelled = <String>[];

  @override
  Stream<AnalyzerUpdate> analyze(String path) {
    final c = StreamController<AnalyzerUpdate>(
      onCancel: () => cancelled.add(path),
    );
    calls[path] = c;
    return c.stream;
  }

  void finish(String path, List<SkipSegment> segments) {
    calls[path]!
      ..add(const AnalyzerUpdate(0.5))
      ..add(AnalyzerUpdate(1, segments, -21.5))
      ..close();
  }
}

const feed = 'https://feed.example/rss';
const ad = SkipSegment(
  start: Duration(seconds: 60),
  end: Duration(seconds: 120),
  category: SegmentCategory.sponsor,
  source: SegmentSource.model,
);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('podfree_analysis');
    await db.upsertPodcast(
      const Podcast(feedUrl: feed, title: 'Show', author: 'Host'),
    );
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  /// A downloaded episode (with a real file) stored in the database.
  Future<Episode> downloaded(String guid) async {
    final path = '${dir.path}/$guid.mp3';
    await File(path).writeAsBytes([0]);
    await db.upsertEpisodes([
      Episode(
        guid: guid,
        feedUrl: feed,
        title: guid,
        audioUrl: 'https://cdn/$guid.mp3',
      ),
    ]);
    await db.setLocalPath(feed, guid, path);
    return (await db.episode(feed, guid))!.toEpisode();
  }

  test('analyses a downloaded episode and stores the segments', () async {
    final fake = FakeAnalyzer();
    final s = AnalysisService(db: db, analyzer: Future.value(fake));
    final done = <String>[];
    s.completed.listen(done.add);
    final progress = <Map<String, double>>[];
    s.progress.listen(progress.add);
    await settle();

    final e = await downloaded('1');
    s.enqueue(e);
    await settle();
    expect(s.stateOf((await db.episode(feed, '1'))!), AnalysisState.running);
    fake.finish(e.localPath!, [ad]);
    await settle();

    expect(await db.segmentsFor(feed, '1'), [ad]);
    final row = (await db.episode(feed, '1'))!;
    expect(row.analyzedModel, 'model-a');
    expect(row.loudness, -21.5);
    expect(s.stateOf(row), AnalysisState.done);
    expect(done, [AnalysisService.key(e)]);
    expect(progress.any((p) => p[AnalysisService.key(e)] == 0.5), isTrue);
    expect(s.current, isEmpty);
    await s.dispose();
  });

  test(
    'picks up unanalysed downloads at startup, and redoes older models',
    () async {
      final a = await downloaded('fresh');
      final b = await downloaded('old-model');
      await downloaded('current');
      await db.saveAnalysis(feed, 'old-model', modelId: 'model-old');
      await db.saveAnalysis(feed, 'current', modelId: 'model-a');
      await downloaded('failed');
      await db.saveAnalysis(feed, 'failed', modelId: null, error: 'boom');

      final fake = FakeAnalyzer();
      final s = AnalysisService(db: db, analyzer: Future.value(fake));
      await settle();
      fake.finish(fake.calls.keys.single, []); // one at a time
      await settle();
      expect(fake.calls.keys.toSet(), {a.localPath, b.localPath});
      await s.dispose();
    },
  );

  test('a failure is stored and can be retried', () async {
    final fake = FakeAnalyzer();
    final s = AnalysisService(db: db, analyzer: Future.value(fake));
    await settle();
    final e = await downloaded('1');
    s.enqueue(e);
    await settle();
    fake.calls[e.localPath]!.addError(Exception('unsupported codec'));
    await settle();
    final row = (await db.episode(feed, '1'))!;
    expect(row.analysisError, contains('unsupported codec'));
    expect(s.stateOf(row), AnalysisState.failed);

    await s.retry(e);
    await settle();
    fake.finish(e.localPath!, [ad]);
    await settle();
    expect((await db.episode(feed, '1'))!.analysisError, isNull);
    expect(await db.segmentsFor(feed, '1'), [ad]);
    await s.dispose();
  });

  test('cancelling stops the analysis and the queue moves on', () async {
    final fake = FakeAnalyzer();
    final s = AnalysisService(db: db, analyzer: Future.value(fake));
    await settle();
    final e1 = await downloaded('1');
    final e2 = await downloaded('2');
    s
      ..enqueue(e1)
      ..enqueue(e2);
    await settle();
    expect(fake.calls.keys, [e1.localPath]);
    await s.cancel(e1);
    await settle();
    expect(fake.cancelled, [e1.localPath]);
    expect(fake.calls.keys, [e1.localPath, e2.localPath]);
    expect((await db.episode(feed, '1'))!.analyzedModel, isNull);
    await s.dispose();
  });

  test('stopped by the listener: stays stopped after a restart until asked, '
      'and keeps its old segments meanwhile', () async {
    final fake = FakeAnalyzer();
    final e = await downloaded('1');
    // Analysed by an older model: a restart would redo it.
    await db.saveAnalysis(feed, '1', modelId: 'model-old', segments: [ad]);
    final s = AnalysisService(db: db, analyzer: Future.value(fake));
    await settle();
    expect(fake.calls.keys, [e.localPath]);
    await s.cancel(e, remember: true);
    await settle();
    var row = (await db.episode(feed, '1'))!;
    expect(s.stateOf(row), AnalysisState.stopped);
    expect(await db.segmentsFor(feed, '1'), [ad]);
    await s.dispose();

    final fake2 = FakeAnalyzer();
    final s2 = AnalysisService(db: db, analyzer: Future.value(fake2));
    await settle();
    expect(fake2.calls, isEmpty);

    await s2.retry(e);
    await settle();
    expect(fake2.calls.keys, [e.localPath]);
    row = (await db.episode(feed, '1'))!;
    expect(s2.stateOf(row), AnalysisState.running);
    expect(await db.segmentsFor(feed, '1'), [ad], reason: 'kept while redoing');
    fake2.finish(e.localPath!, []);
    await settle();
    row = (await db.episode(feed, '1'))!;
    expect((row.analyzedModel, row.analysisError), ('model-a', null));
    expect(await db.segmentsFor(feed, '1'), isEmpty);
    await s2.dispose();
  });

  test('a download deleted during analysis gets no segments', () async {
    final fake = FakeAnalyzer();
    final s = AnalysisService(db: db, analyzer: Future.value(fake));
    await settle();
    final e = await downloaded('1');
    s.enqueue(e);
    await settle();
    await db.setLocalPath(feed, '1', null);
    fake.finish(e.localPath!, [ad]);
    await settle();
    expect(await db.segmentsFor(feed, '1'), isEmpty);
    await s.dispose();
  });

  test('without a model nothing is queued and the state says so', () async {
    final s = AnalysisService(
      db: db,
      analyzer: Future.error(StateError('no native library')),
    );
    await settle();
    final e = await downloaded('1');
    s.enqueue(e);
    expect(s.available, isFalse);
    expect(s.current, isEmpty);
    expect(
      s.stateOf((await db.episode(feed, '1'))!),
      AnalysisState.unavailable,
    );
    await s.dispose();
  });

  test('a model that is a separate download is offered first', () async {
    final model = Completer<AdAnalyzer?>();
    final fake = FakeAnalyzer();
    var missing = true;
    final s = AnalysisService(
      db: db,
      analyzer: model.future,
      needsFetch: () => missing,
    );
    await settle();
    final e = await downloaded('1');
    s.enqueue(e);
    final row = (await db.episode(feed, '1'))!;
    expect(s.stateOf(row), AnalysisState.notFetched);

    // Once fetched, the episodes downloaded meanwhile are analysed.
    missing = false;
    model.complete(fake);
    await settle();
    expect(fake.calls.keys, [e.localPath]);
    expect(s.stateOf(row), AnalysisState.running);
    await s.dispose();
  });

  group('adStatus', () {
    String text(int n, AnalysisState a, {double? p}) =>
        adStatus(segments: n, analysis: a, progress: p).$2;

    test('reports segments, progress and what to do next', () {
      expect(text(2, AnalysisState.done), '2 ad segments will be skipped');
      expect(
        text(0, AnalysisState.running, p: 0.42),
        'Detecting ads on this device… 42%',
      );
      expect(
        text(1, AnalysisState.running, p: 0.5),
        '1 ad segment will be skipped · checking for more… 50%',
      );
      expect(text(0, AnalysisState.done), 'No ads detected');
      expect(
        text(0, AnalysisState.notDownloaded),
        'Download this episode to detect ads on this device',
      );
    });
  });
}
