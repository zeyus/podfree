import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../domain/ad_marks.dart';
import '../domain/models.dart';
import '../playback/player_service.dart';
import 'widgets.dart';

/// Shows the playing episode's ads, to listen to them, mark one as not an ad,
/// adjust where one starts or ends, or mark one the model missed.
Future<void> showAdsSheet(BuildContext context, PlayerService service) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => AdsSheet(service: service),
    );

/// How far before an ad "listen" starts, to hear it begin.
const _leadIn = Duration(seconds: 3);

class AdsSheet extends StatefulWidget {
  const AdsSheet({super.key, required this.service});
  final PlayerService service;

  @override
  State<AdsSheet> createState() => _AdsSheetState();
}

class _AdsSheetState extends State<AdsSheet> {
  /// The last change, for its Undo.
  (String, List<int>)? _last;

  PlayerService get _service => widget.service;

  Future<void> _mark(
    String done,
    List<(Duration, Duration, MarkLabel)> ranges,
  ) async {
    final ids = await _service.mark(ranges);
    if (mounted && ids.isNotEmpty) setState(() => _last = (done, ids));
  }

  Future<void> _undo() async {
    final last = _last;
    if (last == null) return;
    setState(() => _last = null);
    await _service.unmark(last.$2);
  }

  Future<void> _edit(SkipSegment? seg) async {
    final pos = _service.position.value;
    final ranges =
        await showModalBottomSheet<List<(Duration, Duration, MarkLabel)>>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => AdEditor(
            service: _service,
            segment: seg,
            // A missed ad is usually noticed a few seconds in.
            start: seg?.start ?? _clamp(pos - const Duration(seconds: 10)),
            end: seg?.end ?? pos,
          ),
        );
    if (ranges != null) {
      await _mark(seg == null ? 'Ad marked' : 'Ad adjusted', ranges);
    }
  }

  Duration _clamp(Duration d) => d < Duration.zero ? Duration.zero : d;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return StreamBuilder<NowPlaying?>(
      stream: _service.nowPlaying,
      initialData: _service.current,
      builder: (context, snap) {
        final segs = snap.data?.segments ?? const <SkipSegment>[];
        final questions = snap.data?.questions ?? const <SkipSegment>[];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ads in this episode', style: t.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Tap one to listen. Your marks change what is skipped, '
                    'and help train ad detection.',
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
            Flexible(
              child: ValueListenableBuilder<int>(
                valueListenable: _service.second,
                builder: (context, sec, _) => ListView(
                  shrinkWrap: true,
                  children: [
                    if (segs.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        child: Text('No ads found in this episode.'),
                      ),
                    for (final s in segs)
                      _AdTile(
                        segment: s,
                        playing: s.contains(Duration(seconds: sec)),
                        onListen: () => _service.skip.playFrom(
                          _clamp(s.start - _leadIn),
                          through: s.end,
                        ),
                        onNotAd: () => _mark('Marked as not an ad', [
                          (s.start, s.end, MarkLabel.notAd),
                        ]),
                        onAdjust: () => _edit(s),
                      ),
                    if (questions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                        child: Text(
                          'Maybe ads (not skipped)',
                          style: t.titleSmall,
                        ),
                      ),
                    for (final q in questions)
                      _QuestionTile(
                        question: q,
                        playing: q.contains(Duration(seconds: sec)),
                        onListen: () => _service.skip.playFrom(
                          _clamp(q.start - _leadIn),
                          through: q.end,
                        ),
                        onAnswer: (ad) => _mark(
                          ad ? 'Marked as an ad' : 'Marked as not an ad',
                          [
                            (
                              q.start,
                              q.end,
                              ad ? MarkLabel.ad : MarkLabel.notAd,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_last case (final done, _))
              ListTile(
                dense: true,
                leading: const Icon(Icons.check),
                title: Text(done),
                trailing: TextButton(
                  onPressed: _undo,
                  child: const Text('Undo'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.add),
                label: const Text('Mark a missed ad'),
                onPressed: () => _edit(null),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AdTile extends StatelessWidget {
  const _AdTile({
    required this.segment,
    required this.playing,
    required this.onListen,
    required this.onNotAd,
    required this.onAdjust,
  });

  final SkipSegment segment;
  final bool playing;
  final VoidCallback onListen;
  final VoidCallback onNotAd;
  final VoidCallback onAdjust;

  @override
  Widget build(BuildContext context) {
    final s = segment;
    final scheme = Theme.of(context).colorScheme;
    final by = s.source == SegmentSource.user ? 'marked by you' : 'detected';
    return ListTile(
      selected: playing,
      leading: Icon(
        playing ? Icons.volume_up : Icons.play_circle_outline,
        color: segmentColor(scheme, s.category),
      ),
      title: Text('${formatDuration(s.start)} – ${formatDuration(s.end)}'),
      subtitle: Text('${formatDuration(s.length)} · ${s.category.label} · $by'),
      onTap: onListen,
      trailing: PopupMenuButton<VoidCallback>(
        tooltip: 'Mark',
        onSelected: (f) => f(),
        itemBuilder: (_) => [
          PopupMenuItem(value: onNotAd, child: const Text('Not an ad')),
          PopupMenuItem(
            value: onAdjust,
            child: const Text('Adjust start / end'),
          ),
        ],
      ),
    );
  }
}

/// A stretch the model was unsure about: listen, then ad or not.
class _QuestionTile extends StatelessWidget {
  const _QuestionTile({
    required this.question,
    required this.playing,
    required this.onListen,
    required this.onAnswer,
  });

  final SkipSegment question;
  final bool playing;
  final VoidCallback onListen;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final q = question;
    return ListTile(
      selected: playing,
      leading: Icon(playing ? Icons.volume_up : Icons.help_outline),
      title: Text('${formatDuration(q.start)} – ${formatDuration(q.end)}'),
      subtitle: Text('${formatDuration(q.length)} · is it an ad?'),
      onTap: onListen,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'An ad',
            icon: const Icon(Icons.check),
            onPressed: () => onAnswer(true),
          ),
          IconButton(
            tooltip: 'Not an ad',
            icon: const Icon(Icons.close),
            onPressed: () => onAnswer(false),
          ),
        ],
      ),
    );
  }
}

/// Picks where an ad starts and ends while listening; pops with the marks to
/// store, or null.
class AdEditor extends StatefulWidget {
  const AdEditor({
    super.key,
    required this.service,
    required this.start,
    required this.end,
    this.segment,
  });

  final PlayerService service;

  /// The segment being adjusted; null for a new ad.
  final SkipSegment? segment;
  final Duration start;
  final Duration end;

  @override
  State<AdEditor> createState() => _AdEditorState();
}

class _AdEditorState extends State<AdEditor> {
  late Duration _start = widget.start;
  late Duration _end = widget.end;

  static const _minLength = Duration(seconds: 2);

  PlayerService get _service => widget.service;

  Duration get _length =>
      _service.current?.duration ?? _service.player.duration ?? Duration.zero;

  Duration _bound(Duration d) {
    if (d < Duration.zero) return Duration.zero;
    final len = _length;
    return len > Duration.zero && d > len ? len : d;
  }

  void _setStart(Duration d) => setState(() => _start = _bound(d));
  void _setEnd(Duration d) => setState(() => _end = _bound(d));

  bool get _valid => _end - _start >= _minLength;

  /// Plays [at] onwards without skipping the ad being edited.
  void _listen(Duration at) => unawaited(
    _service.skip.playFrom(_bound(at), through: _end > _start ? _end : _start),
  );

  void _save() {
    final seg = widget.segment;
    Navigator.of(context).pop([
      if (seg != null) (seg.start, seg.end, MarkLabel.notAd),
      (_start, _end, MarkLabel.ad),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final player = _service.player;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.segment == null ? 'Mark a missed ad' : 'Adjust the ad',
            style: t.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Listen, then set the start and end where the ad begins and ends.',
            style: t.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              StreamBuilder<bool>(
                stream: player.playingStream,
                initialData: player.playing,
                builder: (context, snap) => IconButton.filledTonal(
                  tooltip: snap.data! ? 'Pause' : 'Play',
                  icon: Icon(snap.data! ? Icons.pause : Icons.play_arrow),
                  onPressed: snap.data!
                      ? _service.handler.pause
                      : _service.handler.play,
                ),
              ),
              const SizedBox(width: 12),
              ValueListenableBuilder<int>(
                valueListenable: _service.second,
                builder: (_, sec, _) => Text(
                  'Now ${formatDuration(Duration(seconds: sec))}',
                  style: t.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _TimeRow(
            label: 'Start',
            value: _start,
            onChanged: _setStart,
            onNow: () => _setStart(_service.position.value),
            onListen: () => _listen(_start - _leadIn),
          ),
          _TimeRow(
            label: 'End',
            value: _end,
            onChanged: _setEnd,
            onNow: () => _setEnd(_service.position.value),
            onListen: () => _listen(_end - const Duration(seconds: 5)),
          ),
          const SizedBox(height: 4),
          Text(
            _valid
                ? 'Length ${formatDuration(_end - _start)}'
                : 'The end must come at least 2 seconds after the start.',
            style: t.bodySmall?.copyWith(
              color: _valid ? null : Theme.of(context).colorScheme.error,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _valid ? _save : null,
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One end of the ad: its time, nudges, "now", and listen.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onNow,
    required this.onListen,
  });

  final String label;
  final Duration value;
  final ValueChanged<Duration> onChanged;
  final VoidCallback onNow;
  final VoidCallback onListen;

  static const _step = Duration(seconds: 1);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(width: 48, child: Text(label, style: t.labelLarge)),
        IconButton(
          tooltip: '$label 1 s earlier',
          icon: const Icon(Icons.remove),
          onPressed: () => onChanged(value - _step),
        ),
        Expanded(
          child: Text(
            formatDuration(value),
            textAlign: TextAlign.center,
            style: t.titleMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        IconButton(
          tooltip: '$label 1 s later',
          icon: const Icon(Icons.add),
          onPressed: () => onChanged(value + _step),
        ),
        TextButton(onPressed: onNow, child: const Text('Now')),
        IconButton(
          tooltip: 'Listen around the ${label.toLowerCase()}',
          icon: const Icon(Icons.hearing),
          onPressed: onListen,
        ),
      ],
    );
  }
}
