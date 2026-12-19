import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/ad_marks.dart';
import '../domain/appearance.dart';
import '../playback/player_service.dart';
import '../playback/skip_controller.dart';
import '../state/providers.dart';
import '../update/updater.dart';
import 'shell.dart';
import 'update_ui.dart';
import 'widgets.dart';

class PodfreeApp extends ConsumerStatefulWidget {
  const PodfreeApp({super.key});

  @override
  ConsumerState<PodfreeApp> createState() => _PodfreeAppState();
}

class _PodfreeAppState extends ConsumerState<PodfreeApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<SkipEvent>? _skips;
  StreamSubscription<NowPlaying?>? _episodes;
  late final PlayerService _service = ref.read(playerServiceProvider);
  late final Updater? _updater = ref.read(updaterProvider);

  /// The episode a "Skipped" or "Couldn't play" bar is showing for (null:
  /// none showing).
  String? _skipBarFor;

  /// The last bar shown was about an episode that couldn't be played.
  var _failureBar = false;

  static String? _keyOf(NowPlaying? n) =>
      n == null ? null : '${n.episode.feedUrl}\n${n.episode.guid}';

  @override
  void initState() {
    super.initState();
    final service = _service;
    service.failure.addListener(_onFailure);
    _updater?.status.addListener(_onUpdate);
    // It may be known already, from an earlier run.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onUpdate());
    // One place announces automatic skips, whichever screen is showing.
    // A "Skipped" bar belongs to its episode: gone when another one loads.
    _episodes = service.nowPlaying.listen((n) {
      final bar = _skipBarFor;
      if (bar != null && bar != _keyOf(n)) {
        _messenger.currentState?.hideCurrentSnackBar();
        _skipBarFor = null;
      }
    });
    _skips = service.skip.skipped.listen((e) {
      final episode = _keyOf(service.current);
      _skipBarFor = episode;
      _failureBar = false;
      _messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Skipped ${e.segment.category.label.toLowerCase()} · ${formatDuration(e.to - e.segment.start)}',
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            // With an action, snack bars stay until dismissed by default.
            persist: false,
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () {
                if (_keyOf(service.current) != episode) return;
                service.skip.undo(e);
                _askNotAd(service, e, episode);
              },
            ),
          ),
        );
    });
  }

  /// Says once that there's a new version; after that, Settings shows it.
  void _onUpdate() {
    if (!mounted) return;
    final s = _updater?.status.value;
    final version = s?.update?.version;
    final settings = ref.read(settingsProvider);
    if (version == null ||
        s!.phase != UpdatePhase.available ||
        settings.updateAnnounced == version) {
      return;
    }
    unawaited(settings.setUpdateAnnounced(version));
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text('Podfree $version is available'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          label: "What's new",
          onPressed: () {
            final context = _navigator.currentContext;
            if (context != null) showUpdateSheet(context);
          },
        ),
      ),
    );
  }

  /// An episode couldn't be played: say so on whichever screen is showing. Gone
  /// when something else loads.
  void _onFailure() {
    final failure = _service.failure.value;
    if (failure == null) {
      if (_failureBar) _messenger.currentState?.hideCurrentSnackBar();
      _failureBar = false;
      return;
    }
    _failureBar = true;
    _skipBarFor = _keyOf(_service.current);
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Couldn\'t play "${failure.episode.title}"'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          persist: false,
          action: SnackBarAction(
            label: 'Try again',
            onPressed: () {
              if (_service.failure.value == failure) _service.handler.play();
            },
          ),
        ),
      );
  }

  /// After an Undo: the listener may have undone it because it wasn't an ad.
  void _askNotAd(PlayerService service, SkipEvent e, String? episode) {
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: const Text('Playing it. Was it not an ad?'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        persist: false,
        action: SnackBarAction(
          label: 'Not an ad',
          onPressed: () async {
            if (_keyOf(service.current) != episode) return;
            final ids = await service.mark([
              (e.segment.start, e.to, MarkLabel.notAd),
            ]);
            _messenger.currentState?.showSnackBar(
              SnackBar(
                content: const Text("Marked: it won't be skipped again"),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 4),
                persist: false,
                action: SnackBarAction(
                  label: 'Undo',
                  onPressed: () => service.unmark(ids),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _service.failure.removeListener(_onFailure);
    _updater?.status.removeListener(_onUpdate);
    _skips?.cancel();
    _episodes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only the app (not every screen) rebuilds when the look changes.
    return ValueListenableBuilder<Appearance>(
      valueListenable: ref.read(settingsProvider).appearance,
      builder: (context, look, home) => MaterialApp(
        title: 'Podfree',
        navigatorKey: _navigator,
        scaffoldMessengerKey: _messenger,
        debugShowCheckedModeBanner: false,
        themeMode: look.mode,
        theme: look.theme(Brightness.light),
        darkTheme: look.theme(Brightness.dark),
        home: home,
      ),
      child: const HomeShell(),
    );
  }
}
