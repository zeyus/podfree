/// The README's screenshots: the app's real screens with invented shows and
/// artwork, in light and dark. From app/: `flutter test tool/screenshots.dart`
/// (or `melos run app:screenshots`) writes src-res/screenshots/*.png.
library;

import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, debugDisableShadows;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:podfree/analysis/analysis_service.dart';
import 'package:podfree/data/artwork_cache.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/data/downloads.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/playback/audio_handler.dart';
import 'package:podfree/playback/player_service.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:podfree/state/episode_actions.dart';
import 'package:podfree/state/providers.dart';
import 'package:podfree/ui/app.dart';
import 'package:podfree/ui/player_screen.dart';
import 'package:podfree/ui/shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = '../src-res/screenshots';

// ---- invented shows --------------------------------------------------------

typedef _Show = ({
  String id,
  String title,
  String author,
  List<Color> colors,
  void Function(Canvas, Paint) draw,
  List<(String, int)> episodes, // title, minutes
});

String _feed(String id) => 'https://$id.example/feed.xml';
String _art(String id) => 'https://$id.example/art.png';

/// Artwork is drawn on a 100 x 100 canvas, in the last colour.
final _shows = <_Show>[
  (
    id: 'planetarium',
    title: 'Paper Planetarium',
    author: 'Ines Okafor-Lindqvist',
    colors: [
      const Color(0xFF1B1464),
      const Color(0xFF6A3FA0),
      const Color(0xFFFFD27A),
    ],
    draw: (c, p) {
      c.drawCircle(const Offset(50, 52), 19, p);
      c.save();
      c.translate(50, 52);
      c.rotate(-0.35);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 78, height: 20),
        Paint()
          ..color = p.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      c.restore();
      for (final (x, y, r) in [
        (18.0, 20.0, 1.6),
        (80.0, 16.0, 2.2),
        (86.0, 78.0, 1.4),
        (24.0, 84.0, 2.0),
        (60.0, 12.0, 1.1),
      ]) {
        c.drawCircle(Offset(x, y), r, p);
      }
    },
    episodes: [
      ('How to fold a comet', 58),
      ('The moon that wasn\'t on the map', 47),
      ('A short history of looking up', 52),
      ('Saturn, cut along the dotted line', 61),
      ('Twelve ways to lose a satellite', 44),
      ('The quietest place in orbit', 49),
    ],
  ),
  (
    id: 'limpets',
    title: 'Lanterns and Limpets',
    author: 'Harbour Lane Audio',
    colors: [
      const Color(0xFF0B486B),
      const Color(0xFF3B8D99),
      const Color(0xFFFDF3D8),
    ],
    draw: (c, p) {
      c.drawPath(
        Path()
          ..moveTo(42, 78)
          ..lineTo(46, 34)
          ..lineTo(56, 34)
          ..lineTo(60, 78)
          ..close(),
        p,
      );
      c.drawRect(const Rect.fromLTWH(44, 24, 14, 8), p);
      final beam = Paint()..color = p.color.withValues(alpha: 0.35);
      c.drawPath(
        Path()
          ..moveTo(58, 28)
          ..lineTo(100, 14)
          ..lineTo(100, 42)
          ..close(),
        beam,
      );
      c.drawPath(
        Path()
          ..moveTo(44, 28)
          ..lineTo(0, 14)
          ..lineTo(0, 42)
          ..close(),
        beam,
      );
      c.drawRect(const Rect.fromLTWH(0, 82, 100, 3), p);
      c.drawRect(const Rect.fromLTWH(0, 89, 100, 2), beam);
    },
    episodes: [
      ('The keeper who counted waves', 41),
      ('Low tide, long memory', 36),
      ('What the fog was for', 39),
    ],
  ),
  (
    id: 'engines',
    title: 'Tiny Engine Club',
    author: 'Bo and Marguerite',
    colors: [
      const Color(0xFFE65C2C),
      const Color(0xFFF2A03D),
      const Color(0xFF3A1B12),
    ],
    draw: (c, p) {
      for (final (x, y, r, n) in [
        (40.0, 56.0, 20.0, 10),
        (71.0, 33.0, 12.0, 8),
      ]) {
        for (var i = 0; i < n; i++) {
          c.save();
          c.translate(x, y);
          c.rotate(2 * pi * i / n);
          c.drawRect(Rect.fromLTWH(-r * 0.16, -r * 1.3, r * 0.32, r * 0.5), p);
          c.restore();
        }
        c.drawCircle(
          Offset(x, y),
          r * 0.78,
          Paint()
            ..color = p.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.5,
        );
      }
    },
    episodes: [
      ('The clock that ran on gossip', 72),
      ('Steam, but smaller', 65),
      ('Listener repairs: the toaster episode', 80),
    ],
  ),
  (
    id: 'moss',
    title: 'Moss Department',
    author: 'Department of Moss',
    colors: [
      const Color(0xFF1E5631),
      const Color(0xFF76A646),
      const Color(0xFFF1F7DC),
    ],
    draw: (c, p) {
      for (final (x, h) in [(26.0, 30.0), (50.0, 48.0), (74.0, 36.0)]) {
        c.drawRect(Rect.fromLTWH(x - 1.2, 80 - h, 2.4, h), p);
        for (var k = 0; k < 3; k++) {
          final y = 80 - h + 6 + k * h / 4;
          c.drawOval(
            Rect.fromCenter(center: Offset(x - 7, y), width: 13, height: 6),
            p,
          );
          c.drawOval(
            Rect.fromCenter(center: Offset(x + 7, y), width: 13, height: 6),
            p,
          );
        }
      }
      c.drawRect(const Rect.fromLTWH(10, 80, 80, 3), p);
    },
    episodes: [
      ('Minutes of the lichen meeting', 33),
      ('A complaint about the fern', 28),
    ],
  ),
  (
    id: 'owls',
    title: 'Owl Office Hours',
    author: 'Prof. Tamsin Reed',
    colors: [
      const Color(0xFF2C2A4A),
      const Color(0xFF7F5A83),
      const Color(0xFFF7E7CE),
    ],
    draw: (c, p) {
      final ring = Paint()
        ..color = p.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4;
      for (final x in [34.0, 66.0]) {
        c.drawCircle(Offset(x, 46), 14, ring);
        c.drawCircle(Offset(x, 46), 6, p);
      }
      c.drawPath(
        Path()
          ..moveTo(45, 58)
          ..lineTo(55, 58)
          ..lineTo(50, 70)
          ..close(),
        p,
      );
      c.drawPath(
        Path()
          ..moveTo(18, 22)
          ..lineTo(38, 29)
          ..lineTo(21, 38)
          ..close(),
        p,
      );
      c.drawPath(
        Path()
          ..moveTo(82, 22)
          ..lineTo(62, 29)
          ..lineTo(79, 38)
          ..close(),
        p,
      );
    },
    episodes: [
      ('Is it too late to ask about sleep?', 55),
      ('Extensions, excuses and echolocation', 50),
    ],
  ),
  (
    id: 'kettle',
    title: 'The Kettle Committee',
    author: 'Second Cup Radio',
    colors: [
      const Color(0xFFB3314F),
      const Color(0xFFE88F7A),
      const Color(0xFFFFF4E6),
    ],
    draw: (c, p) {
      c.drawRRect(
        RRect.fromLTRBAndCorners(
          28,
          46,
          66,
          78,
          bottomLeft: const Radius.circular(14),
          bottomRight: const Radius.circular(14),
        ),
        p,
      );
      final line = Paint()
        ..color = p.color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4;
      c.drawArc(const Rect.fromLTWH(58, 51, 18, 17), -pi / 2, pi, false, line);
      for (final x in [38.0, 47.0, 56.0]) {
        c.drawPath(
          Path()
            ..moveTo(x, 38)
            ..cubicTo(x - 6, 32, x + 6, 27, x, 20),
          line..strokeWidth = 2.6,
        );
      }
    },
    episodes: [('Motion to warm the pot', 38), ('The biscuit amendment', 42)],
  ),
];

Future<List<int>> _drawArt(_Show s) async {
  const size = 900.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(size / 100);
  c.drawRect(
    const Rect.fromLTWH(0, 0, 100, 100),
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(100, 100), [
        s.colors[0],
        s.colors[1],
      ]),
  );
  s.draw(c, Paint()..color = s.colors[2]);
  final img = await rec.endRecording().toImage(size.toInt(), size.toInt());
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

// ---- the app around them ---------------------------------------------------

class _Audio extends Mock implements AudioPlayer {}

class _Source extends Fake implements AudioSource {}

const _length = Duration(minutes: 58, seconds: 12);
const _position = Duration(minutes: 21, seconds: 37);

SkipSegment _ad(
  int from,
  int to, [
  SegmentCategory c = SegmentCategory.sponsor,
]) => SkipSegment(
  start: Duration(seconds: from),
  end: Duration(seconds: to),
  category: c,
  source: SegmentSource.model,
);

_Audio _audio() {
  final a = _Audio();
  when(() => a.playbackEventStream).thenAnswer((_) => const Stream.empty());
  when(() => a.positionStream).thenAnswer((_) => Stream.value(_position));
  when(() => a.errorStream).thenAnswer((_) => const Stream.empty());
  when(() => a.bufferedPositionStream).thenAnswer((_) => Stream.value(_length));
  when(() => a.processingStateStream).thenAnswer((_) => const Stream.empty());
  when(() => a.playingStream).thenAnswer((_) => Stream.value(true));
  when(
    () => a.playerStateStream,
  ).thenAnswer((_) => Stream.value(PlayerState(true, ProcessingState.ready)));
  when(() => a.durationStream).thenAnswer((_) => Stream.value(_length));
  when(() => a.position).thenReturn(_position);
  when(() => a.duration).thenReturn(_length);
  when(() => a.playing).thenReturn(true);
  when(() => a.playbackEvent).thenReturn(PlaybackEvent());
  when(() => a.processingState).thenReturn(ProcessingState.ready);
  when(() => a.bufferedPosition).thenReturn(_length);
  when(() => a.speed).thenReturn(1.0);
  when(() => a.speedStream).thenAnswer((_) => Stream.value(1.0));
  when(() => a.setVolume(any())).thenAnswer((_) async {});
  when(() => a.setSpeed(any())).thenAnswer((_) async {});
  when(
    () => a.setAudioSource(
      any(),
      initialPosition: any(named: 'initialPosition'),
      preload: any(named: 'preload'),
    ),
  ).thenAnswer((_) async => _length);
  return a;
}

Future<void> _fill(AppDatabase db) async {
  final today = DateTime.now();
  for (final (i, s) in _shows.indexed) {
    await db.upsertPodcast(
      Podcast(
        feedUrl: _feed(s.id),
        title: s.title,
        author: s.author,
        description: 'An invented show for the screenshots.',
        artworkUrl: _art(s.id),
      ),
    );
    await db.upsertEpisodes([
      for (final (k, (title, minutes)) in s.episodes.indexed)
        Episode(
          guid: '$k',
          feedUrl: _feed(s.id),
          title: title,
          audioUrl: 'https://${s.id}.example/$k.mp3',
          published: today.subtract(Duration(days: i + 7 * k, hours: 3)),
          duration: Duration(minutes: minutes, seconds: 12),
          description: k == 0 ? '<p>Scissors, glue and a long tail.</p>' : '',
        ),
    ]);
  }
  final first = _feed(_shows.first.id);
  for (final (guid, ads) in [
    (
      '0',
      [
        _ad(0, 34),
        _ad(764, 858),
        _ad(1902, 2031),
        _ad(3330, 3418, SegmentCategory.selfpromo),
      ],
    ),
    ('1', [_ad(0, 41), _ad(1310, 1420)]),
    ('2', [_ad(0, 30), _ad(1505, 1610), _ad(2400, 2475)]),
  ]) {
    await db.setLocalPath(first, guid, '/episodes/$guid.mp3');
    await db.saveAnalysis(first, guid, modelId: 'shown', segments: ads);
  }
  await db.savePosition(first, '0', _position);
  await db.savePosition(first, '1', const Duration(minutes: 12));
  await db.setPlayed([(first, '4'), (first, '5')], true);
  await db.enqueue([
    (first, '0'),
    (_feed('limpets'), '0'),
    (_feed('engines'), '0'),
    (_feed('moss'), '0'),
  ]);
}

Future<void> _loadFonts() async {
  final bin = File(Platform.resolvedExecutable).parent.path;
  // <flutter>/bin/cache/dart-sdk/bin or .../artifacts/engine/<platform>.
  final cache = bin.substring(0, bin.indexOf('/cache/') + '/cache'.length);
  final dir = '$cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(
        File('$dir/$f').readAsBytes().then((b) => b.buffer.asByteData()),
      );
    }
    await l.load();
  }

  await load('Roboto', [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory tmp;
  setUpAll(() async {
    registerFallbackValue(_Source());
    await _loadFonts();
    tmp = Directory.systemTemp.createTempSync('podfree-shots');
    ArtworkCache.instance = ArtworkCache(tmp);
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  final frame = GlobalKey();

  /// Runs the app at [size] and saves what it shows once [go] is done.
  Future<void> shoot(
    WidgetTester tester,
    String name, {
    required Size size,
    required double scale,
    required double corner,
    required Future<void> Function() go,
  }) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      tester.view
        ..physicalSize = size * scale
        ..devicePixelRatio = scale;
      late AppDatabase db;
      late AppSettings settings;
      late PlayerService player;
      late AnalysisService analysis;
      late DownloadService downloads;
      await tester.runAsync(() async {
        for (final s in _shows) {
          final f = ArtworkCache.instance!.fileFor(_art(s.id));
          if (!f.existsSync()) f.writeAsBytesSync(await _drawArt(s));
        }
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues({});
        db = AppDatabase(NativeDatabase.memory());
        await _fill(db);
        settings = await AppSettings.load(testing: true);
        await settings.setThemeMode(mode);
        downloads = DownloadService(db);
        final actions = EpisodeActions(db, downloads, settings);
        player = PlayerService(
          handler: PodfreeAudioHandler(_audio()),
          db: db,
          settings: settings,
          actions: actions,
        )..init();
        final row = await db.episode(_feed(_shows.first.id), '0');
        await player.playEpisode(row!.toEpisode(), play: false);
        analysis = AnalysisService(db: db, analyzer: Future.value());
      });
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(corner),
            ),
            // So the light ones stand out from a white page.
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(corner),
              border: Border.all(color: const Color(0x66808080)),
            ),
            child: ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(db),
                settingsProvider.overrideWithValue(settings),
                playerServiceProvider.overrideWithValue(player),
                downloadServiceProvider.overrideWithValue(downloads),
                analysisServiceProvider.overrideWithValue(analysis),
                episodeActionsProvider.overrideWithValue(
                  EpisodeActions(db, downloads, settings),
                ),
              ],
              child: const PodfreeApp(),
            ),
          ),
        ),
      );
      // Database reads and images load outside the fake clock.
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      await settle();
      await go();
      await settle();
      await tester.runAsync(() async {
        final box =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: scale);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$_out/$name-${mode.name}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
      await tester.runAsync(() async {
        await player.dispose();
        await db.close();
      });
    }
    tester.view.reset();
  }

  testWidgets('screenshots', (tester) async {
    debugDisableShadows = false;
    const phone = Size(400, 840);
    await shoot(
      tester,
      'player',
      size: phone,
      scale: 2,
      corner: 28,
      go: () async {
        await tester.tap(find.byType(MiniPlayer));
        await tester.pump();
      },
    );
    await shoot(
      tester,
      'library',
      size: phone,
      scale: 2,
      corner: 28,
      go: () => tester.tap(find.text('Library')),
    );
    await shoot(
      tester,
      'desktop',
      size: const Size(1280, 760),
      scale: 1.5,
      corner: 12,
      go: () async {
        await tester.tap(find.text('Library'));
        await tester.pump();
        HomeShell.showPodcast(_feed(_shows.first.id));
      },
    );
    debugDisableShadows = true;
  });
}
