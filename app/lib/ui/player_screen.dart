import 'dart:math' show max;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../analysis/analysis_service.dart';
import '../data/database.dart';
import '../domain/chapters.dart';
import '../domain/show_notes.dart';
import '../domain/models.dart';
import '../playback/player_service.dart';
import '../playback/sleep_timer.dart';
import '../state/providers.dart';
import 'ad_marks_sheet.dart';
import 'ad_status.dart';
import 'detector_tile.dart';
import 'segment_seek_bar.dart';
import 'shell.dart';
import 'widgets.dart';

/// The full player: slides up over the app, and goes back down (to the mini
/// player) with back, the chevron, or a pull down that follows the finger.
class PlayerRoute extends PageRoute<void> {
  PlayerRoute();

  @override
  bool get opaque => true;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> a,
    Animation<double> s,
  ) => const PlayerScreen();

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => ValueListenableBuilder<bool>(
    // While dragging, the sheet follows the finger exactly (no easing).
    valueListenable: navigator!.userGestureInProgressNotifier,
    builder: (context, dragging, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
        dragging
            ? animation
            : CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ),
      ),
      child: child,
    ),
    child: child,
  );

  var _dragging = false;

  void _dragStart() {
    if (_dragging) return;
    _dragging = true;
    navigator!.didStartUserGesture();
  }

  void _dragUpdate(double dy, double height) {
    if (_dragging) controller!.value -= dy / height;
  }

  /// Also for a cancelled drag (velocity 0): it settles where it's closer to.
  /// A touch cancelled before it became a drag never started one: no-op.
  void _dragEnd(double velocity) {
    if (!_dragging) return;
    _dragging = false;
    final close =
        velocity > 700 || (velocity > -300 && controller!.value < 0.7);
    if (close) {
      navigator!.pop();
    } else {
      controller!.forward();
    }
    navigator!.didStopUserGesture();
  }
}

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({this.docked = false, super.key});

  /// Beside the tabs on wide windows: always there, so nothing to close.
  final bool docked;

  static Route<void> route() => PlayerRoute();

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  /// Show notes in place of the artwork.
  var _notes = false;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowPlayingProvider).value;
    if (widget.docked) {
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: SafeArea(
          left: false,
          child: now == null ? const SizedBox.expand() : _content(now, null),
        ),
      );
    }
    final modal = ModalRoute.of(context);
    final route = modal is PlayerRoute ? modal : null;
    if (route != null && route.isCurrent && HomeShell.docksPlayer(context)) {
      // The window grew: the docked player takes over.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    final page = Scaffold(
      body: SafeArea(
        child: now == null
            ? const Center(child: CircularProgressIndicator())
            : _content(now, route),
      ),
    );
    if (route == null) return page;
    // Pull down anywhere but the notes (which scroll) to close.
    return LayoutBuilder(
      builder: (context, c) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (_) => route._dragStart(),
        onVerticalDragUpdate: (d) =>
            route._dragUpdate(d.primaryDelta ?? 0, c.maxHeight),
        onVerticalDragEnd: (d) => route._dragEnd(d.primaryVelocity ?? 0),
        onVerticalDragCancel: () => route._dragEnd(0),
        child: page,
      ),
    );
  }

  Widget _content(NowPlaying now, PlayerRoute? route) {
    final header = _Header(
      onClose: widget.docked ? null : () => Navigator.of(context).maybePop(),
      trailing: _SleepButton(timer: ref.read(playerServiceProvider).sleep),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // A phone on its side: too low to stack everything.
        if (box.maxHeight < 520 && box.maxWidth >= 560) {
          return Column(
            children: [
              header,
              Expanded(
                child: Row(
                  children: [
                    Expanded(flex: 2, child: _picture(now, route)),
                    Expanded(
                      flex: 3,
                      child: Center(
                        child: SingleChildScrollView(child: _details(now)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                header,
                Expanded(child: _picture(now, route)),
                // Scrolls only if it doesn't fit (large text in a low window).
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: max(0, box.maxHeight - _Header.height),
                  ),
                  child: SingleChildScrollView(child: _details(now)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The artwork, or the show notes.
  Widget _picture(NowPlaying now, PlayerRoute? route) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 200),
    child: _notes
        ? _ShowNotes(
            key: const ValueKey('notes'),
            sheet: route,
            text: now.episode.description,
            onSeek: ref.read(playerServiceProvider).handler.seek,
          )
        : Padding(
            key: const ValueKey('art'),
            padding: const EdgeInsets.all(24),
            child: LayoutBuilder(
              builder: (context, c) => Center(
                child: Artwork(
                  url: now.episode.artworkUrl ?? now.podcastArtwork,
                  size: c.biggest.shortestSide.clamp(96, 420),
                  radius: 24,
                ),
              ),
            ),
          ),
  );

  /// Everything else: titles, ads, chapters, position and controls.
  Widget _details(NowPlaying now) {
    final service = ref.read(playerServiceProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            now.episode.title,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          _PodcastLink(
            title: now.podcastTitle,
            onTap: () {
              // Docked, there's nothing to close (a pop would leave the page).
              if (!widget.docked) Navigator.of(context).maybePop();
              HomeShell.showPodcast(now.episode.feedUrl);
            },
          ),
          const SizedBox(height: 4),
          ValueListenableBuilder<PlaybackFailure?>(
            valueListenable: service.failure,
            builder: (_, failure, _) => failure == null
                ? _AdStatus(now: now)
                : _Failure(failure, onRetry: service.handler.play),
          ),
          if (now.episode.description.isNotEmpty)
            TextButton.icon(
              icon: Icon(_notes ? Icons.image_outlined : Icons.notes),
              label: Text(_notes ? 'Artwork' : 'Show notes'),
              onPressed: () => setState(() => _notes = !_notes),
            ),
          _ChapterBar(service: service),
          ValueListenableBuilder<List<Chapter>>(
            valueListenable: service.chapters,
            builder: (_, chapters, _) => _Position(
              service: service,
              segments: now.segments,
              chapters: chapters,
            ),
          ),
          const SizedBox(height: 4),
          _Controls(service: service),
          _SkipPrompt(service: service),
          _QuestionPrompt(service: service),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// The grab handle and the chevron that closes the player (neither when docked).
class _Header extends StatelessWidget {
  const _Header({required this.onClose, required this.trailing});
  static const height = 48.0;

  final VoidCallback? onClose;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (onClose != null) ...[
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.keyboard_arrow_down),
                onPressed: onClose,
              ),
            ),
          ],
          Align(alignment: Alignment.centerRight, child: trailing),
        ],
      ),
    );
  }
}

/// The sleep timer: a moon, or the time left once it's set.
class _SleepButton extends StatelessWidget {
  const _SleepButton({required this.timer});
  final SleepTimer timer;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SleepState?>(
    valueListenable: timer.state,
    builder: (context, s, _) {
      void open() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => _SleepSheet(timer: timer),
      );
      if (s == null) {
        return IconButton(
          tooltip: 'Sleep timer',
          icon: const Icon(Icons.bedtime_outlined),
          onPressed: open,
        );
      }
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: TextButton.icon(
          icon: const Icon(Icons.bedtime),
          label: Text(
            s.endOfEpisode ? 'End of episode' : formatClock(s.remaining!),
          ),
          onPressed: open,
        ),
      );
    },
  );
}

/// "14:05" (or "1:02:05") for the time left.
String formatClock(Duration d) {
  final s = (d.inMilliseconds / 1000).ceil();
  final h = s ~/ 3600, m = (s ~/ 60) % 60, sec = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

String _minutes(Duration d) => d.inMinutes % 60 == 0 && d.inHours > 0
    ? (d.inHours == 1 ? '1 hour' : '${d.inHours} hours')
    : d.inMinutes >= 60
    ? '${d.inHours} h ${d.inMinutes % 60} min'
    : '${d.inMinutes} minutes';

class _SleepSheet extends StatelessWidget {
  const _SleepSheet({required this.timer});
  final SleepTimer timer;

  @override
  Widget build(BuildContext context) {
    final on = timer.state.value;
    void pick(VoidCallback f) {
      f();
      Navigator.of(context).pop();
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Stop playing after',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (on != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    if (on.remaining != null)
                      Expanded(
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.add),
                          label: const Text('5 minutes'),
                          onPressed: () => pick(
                            () => timer.extend(const Duration(minutes: 5)),
                          ),
                        ),
                      ),
                    if (on.remaining != null) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.close),
                        label: const Text('Turn off'),
                        onPressed: () => pick(timer.cancel),
                      ),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final d in SleepTimer.presets)
                  ActionChip(
                    label: Text(_minutes(d)),
                    onPressed: () => pick(() => timer.start(d)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.last_page),
              title: const Text('End of this episode'),
              selected: on?.endOfEpisode ?? false,
              onTap: () => pick(timer.endOfEpisode),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Other time…'),
              onTap: () async {
                final d = await showDialog<Duration>(
                  context: context,
                  builder: (_) => const _SleepMinutesDialog(),
                );
                if (d != null && context.mounted) pick(() => timer.start(d));
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Counts only while playing, and fades out at the end.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SleepMinutesDialog extends StatefulWidget {
  const _SleepMinutesDialog();

  @override
  State<_SleepMinutesDialog> createState() => _SleepMinutesDialogState();
}

class _SleepMinutesDialogState extends State<_SleepMinutesDialog> {
  double _minutes = 20;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Stop playing after'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _minutesLabel(_minutes.round()),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Slider(
          value: _minutes,
          min: 1,
          max: 180,
          divisions: 179,
          onChanged: (v) => setState(() => _minutes = v),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.of(context).pop(Duration(minutes: _minutes.round())),
        child: const Text('Start'),
      ),
    ],
  );

  static String _minutesLabel(int m) => m < 60
      ? '$m min'
      : m % 60 == 0
      ? '${m ~/ 60} h'
      : '${m ~/ 60} h ${m % 60} min';
}

/// The episode's show notes as text; times like 12:34 seek when tapped.
class _ShowNotes extends StatefulWidget {
  const _ShowNotes({
    required this.text,
    required this.onSeek,
    this.sheet,
    super.key,
  });

  /// Pulling down past the top of the notes moves this sheet.
  final PlayerRoute? sheet;
  final String text;
  final Future<void> Function(Duration) onSeek;

  @override
  State<_ShowNotes> createState() => _ShowNotesState();
}

class _ShowNotesState extends State<_ShowNotes> {
  late String _plain = showNotesText(widget.text);
  final _taps = <TapGestureRecognizer>[];

  @override
  void didUpdateWidget(_ShowNotes old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _plain = showNotesText(widget.text);
  }

  @override
  void dispose() {
    for (final r in _taps) {
      r.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _spans(TextStyle link) {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in timestampPattern.allMatches(_plain)) {
      spans.add(TextSpan(text: _plain.substring(at, m.start)));
      final tap = TapGestureRecognizer()
        ..onTap = () => widget.onSeek(timestampOf(m));
      _taps.add(tap);
      spans.add(TextSpan(text: m[0], style: link, recognizer: tap));
      at = m.end;
    }
    spans.add(TextSpan(text: _plain.substring(at)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SelectionArea(
      child: NotificationListener<ScrollNotification>(
        onNotification: _handOff,
        child: ListView(
          // Clamping, so a pull at the top reports overscroll (not a bounce).
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          children: [
            Text.rich(
              TextSpan(
                children: _spans(
                  TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
                ),
              ),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  /// At the top of the notes, a pull down moves the sheet instead.
  bool _handOff(ScrollNotification n) {
    final sheet = widget.sheet;
    if (sheet == null) return false;
    final height = MediaQuery.sizeOf(context).height;
    switch (n) {
      case OverscrollNotification(:final dragDetails?) when n.overscroll < 0:
        sheet._dragStart();
        sheet._dragUpdate(dragDetails.delta.dy, height);
      case ScrollUpdateNotification(:final dragDetails?) when sheet._dragging:
        sheet._dragUpdate(dragDetails.delta.dy, height);
      case ScrollEndNotification(:final dragDetails):
        sheet._dragEnd(dragDetails?.primaryVelocity ?? 0);
      default:
    }
    return false;
  }
}

/// The podcast's name; tapping it opens the podcast.
class _PodcastLink extends StatelessWidget {
  const _PodcastLink({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.primary),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}

/// One line explaining where the ad segments come from.
/// Why the episode isn't playing, in place of the line about ads.
class _Failure extends StatelessWidget {
  const _Failure(this.failure, {required this.onRetry});
  final PlaybackFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 18, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  failure.message,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
            ],
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _AdStatus extends ConsumerWidget {
  const _AdStatus({required this.now});
  final NowPlaying now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ep = now.episode;
    final row = ref.watch(episodeProvider((ep.feedUrl, ep.guid))).value;
    final progress = ref
        .watch(analysisProgressProvider)
        .value?[AnalysisService.key(ep)];
    final analysis = ref.read(analysisServiceProvider);
    ref.watch(detectorStatusProvider); // part of the state below
    final state = row == null
        ? AnalysisState.unavailable
        : analysis.stateOf(row);
    final (icon, text) = adStatus(
      segments: now.segments.length,
      analysis: state,
      progress: progress,
    );
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Tap to review the ads: listen, mark not an ad, adjust, add a missed one.
        Semantics(
          button: true,
          hint: 'Review and mark ads',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => showAdsSheet(context, ref.read(playerServiceProvider)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      text,
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.edit_outlined, size: 14, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
        switch (state) {
          AnalysisState.failed || AnalysisState.stopped => TextButton(
            onPressed: () => analysis.retry(row?.toEpisode() ?? ep),
            child: Text(
              state == AnalysisState.failed ? 'Try again' : 'Detect ads',
            ),
          ),
          AnalysisState.queued || AnalysisState.running => TextButton(
            onPressed: () =>
                analysis.cancel(row?.toEpisode() ?? ep, remember: true),
            child: const Text('Stop'),
          ),
          AnalysisState.notFetched => const DetectorTile(untilReady: true),
          _ => const SizedBox.shrink(),
        },
      ],
    );
  }
}

class _Position extends StatelessWidget {
  const _Position({
    required this.service,
    required this.segments,
    required this.chapters,
  });
  final PlayerService service;
  final List<SkipSegment> segments;
  final List<Chapter> chapters;

  @override
  Widget build(BuildContext context) {
    final player = service.player;
    // Rebuilds only when the episode's length becomes known; position updates
    // repaint the bar and rebuild just the two time labels, once a second.
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      initialData: service.duration,
      builder: (context, snap) {
        final dur = snap.data ?? service.duration ?? Duration.zero;
        final t = Theme.of(context).textTheme.labelMedium;
        return Column(
          children: [
            SegmentSeekBar(
              position: service.position,
              buffered: service.buffered,
              duration: dur,
              segments: segments,
              chapters: [for (final c in chapters) c.start],
              onSeek: service.handler.seek,
            ),
            ValueListenableBuilder<int>(
              valueListenable: service.second,
              builder: (context, sec, _) {
                final pos = Duration(seconds: sec);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(formatDuration(pos), style: t),
                    Text(formatDuration(pos - dur), style: t),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// The chapter playing, with previous/next; tap for the list. Hidden without
/// chapters. Rebuilds once a second at most, and only this row.
class _ChapterBar extends StatelessWidget {
  const _ChapterBar({required this.service});
  final PlayerService service;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Chapter>>(
      valueListenable: service.chapters,
      builder: (context, chapters, _) {
        if (chapters.isEmpty) return const SizedBox(height: 8);
        return ValueListenableBuilder<int>(
          valueListenable: service.second,
          builder: (context, sec, _) {
            final i = chapterAt(chapters, Duration(seconds: sec));
            final title = i < 0
                ? 'Chapters'
                : (chapters[i].title.isEmpty
                      ? 'Chapter ${i + 1}'
                      : chapters[i].title);
            return Row(
              children: [
                IconButton(
                  tooltip: 'Previous chapter',
                  icon: const Icon(Icons.skip_previous),
                  onPressed: service.previous,
                ),
                Expanded(
                  child: TextButton(
                    onPressed: () => _showChapters(context, chapters, i),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next chapter',
                  icon: const Icon(Icons.skip_next),
                  onPressed: i + 1 < chapters.length
                      ? service.nextChapter
                      : null,
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showChapters(BuildContext context, List<Chapter> chapters, int at) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, scroll) => ListView.builder(
          controller: scroll,
          itemCount: chapters.length,
          itemBuilder: (context, i) {
            final c = chapters[i];
            return ListTile(
              selected: i == at,
              leading: Text(formatDuration(c.start)),
              title: Text(c.title.isEmpty ? 'Chapter ${i + 1}' : c.title),
              onTap: () {
                service.handler.seek(c.start);
                Navigator.of(context).pop();
              },
            );
          },
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.service});
  final PlayerService service;

  @override
  Widget build(BuildContext context) {
    final h = service.handler;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _SpeedButton(service: service),
        IconButton(
          iconSize: 36,
          tooltip: 'Back ${h.skipBack.inSeconds} seconds',
          icon: Icon(switch (h.skipBack.inSeconds) {
            5 => Icons.replay_5,
            10 => Icons.replay_10,
            30 => Icons.replay_30,
            _ => Icons.replay,
          }),
          onPressed: h.rewind,
        ),
        StreamBuilder<PlayerState>(
          stream: service.player.playerStateStream,
          builder: (context, snap) {
            final state = snap.data;
            final loading =
                state?.processingState == ProcessingState.loading ||
                state?.processingState == ProcessingState.buffering;
            final playing = state?.playing ?? false;
            return IconButton.filled(
              iconSize: 48,
              tooltip: playing ? 'Pause' : 'Play',
              icon: loading
                  ? const SizedBox.square(
                      dimension: 48,
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : Icon(playing ? Icons.pause : Icons.play_arrow),
              onPressed: playing ? h.pause : h.play,
            );
          },
        ),
        IconButton(
          iconSize: 36,
          tooltip: 'Forward ${h.skipForward.inSeconds} seconds',
          icon: Icon(switch (h.skipForward.inSeconds) {
            10 => Icons.forward_10,
            30 => Icons.forward_30,
            _ => Icons.forward,
          }),
          onPressed: h.fastForward,
        ),
        IconButton(
          tooltip: 'Next in queue',
          icon: const Icon(Icons.skip_next),
          onPressed: h.skipToNext,
        ),
      ],
    );
  }
}

class _SpeedButton extends StatelessWidget {
  const _SpeedButton({required this.service});
  final PlayerService service;

  static const speeds = [0.8, 1.0, 1.2, 1.5, 1.8, 2.0];

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: service.player.speedStream,
      builder: (context, snap) {
        final s = snap.data ?? 1.0;
        return TextButton(
          onPressed: () {
            final next =
                speeds[(speeds.indexWhere((v) => v >= s - 0.01) + 1) %
                    speeds.length];
            service.setSpeed(next);
          },
          child: Text('${s.toStringAsFixed(s == s.roundToDouble() ? 0 : 1)}×'),
        );
      },
    );
  }
}

/// "Skip sponsor" for categories set to manual.
class _SkipPrompt extends StatelessWidget {
  const _SkipPrompt({required this.service});
  final PlayerService service;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SkipSegment?>(
      stream: service.skip.prompt,
      initialData: service.skip.currentPrompt,
      builder: (context, snap) {
        final seg = snap.data;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: seg == null
              ? const SizedBox(height: 40)
              : FilledButton.tonalIcon(
                  key: ValueKey(seg),
                  icon: const Icon(Icons.fast_forward),
                  label: Text('Skip ${seg.category.label.toLowerCase()}'),
                  onPressed: service.skip.skipPrompted,
                ),
        );
      },
    );
  }
}

/// "Is this an ad?" while a stretch the model was unsure about plays. The
/// answers are training labels; "yes" also skips the rest of it.
class _QuestionPrompt extends StatelessWidget {
  const _QuestionPrompt({required this.service});
  final PlayerService service;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SkipSegment?>(
      stream: service.skip.asking,
      initialData: service.skip.currentQuestion,
      builder: (context, snap) {
        final q = snap.data;
        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: q == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: ValueKey(q),
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Is this an ad?',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(width: 12),
                      FilledButton.tonal(
                        onPressed: () => service.answer(q, ad: true),
                        child: const Text('Yes, skip'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => service.answer(q, ad: false),
                        child: const Text('No'),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// Compact player shown at the bottom of other screens.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({this.bottomInset = false, super.key});

  /// Pad for the system's gesture bar: only when nothing (no navigation bar)
  /// sits below it.
  final bool bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowPlayingProvider).value;
    if (now == null) return const SizedBox.shrink();
    final service = ref.read(playerServiceProvider);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        bottom: bottomInset,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Progress: repaints with the position, rebuilds nothing.
            RepaintBoundary(
              child: CustomPaint(
                size: const Size.fromHeight(2),
                painter: _ProgressLine(
                  service,
                  scheme.primary,
                  scheme.surfaceContainerHighest,
                ),
              ),
            ),
            InkWell(
              onTap: () => Navigator.of(
                context,
                rootNavigator: true,
              ).push(PlayerScreen.route()),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(
                  children: [
                    Artwork(
                      url: now.episode.artworkUrl ?? now.podcastArtwork,
                      size: 44,
                      radius: 8,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            now.episode.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            now.podcastTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<bool>(
                      stream: service.player.playingStream,
                      builder: (context, snap) {
                        final playing = snap.data ?? false;
                        return IconButton(
                          tooltip: playing ? 'Pause' : 'Play',
                          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                          onPressed: playing
                              ? service.handler.pause
                              : service.handler.play,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressLine extends CustomPainter {
  _ProgressLine(this.service, this.active, this.track)
    : super(repaint: service.position);
  final PlayerService service;
  final Color active;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    final d = service.duration;
    if (d == null || d <= Duration.zero) return;
    final f = (service.position.value.inMilliseconds / d.inMilliseconds).clamp(
      0.0,
      1.0,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * f, size.height),
      Paint()..color = active,
    );
  }

  @override
  bool shouldRepaint(_ProgressLine old) =>
      old.active != active || old.track != track || old.service != service;
}
