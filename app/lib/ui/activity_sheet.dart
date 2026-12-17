import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import '../state/providers.dart';

/// Downloads plus episodes waiting for (or in) ad detection.
final activityCountProvider = Provider<int>(
  (ref) =>
      ref.watch(downloadsProvider.select((v) => v.value?.length ?? 0)) +
      ref.watch(analysisProgressProvider.select((v) => v.value?.length ?? 0)),
);

/// Shown in the tabs' app bars only while something is downloading or being
/// analysed; opens [ActivityList]. Rebuilds only when the count changes.
class ActivityButton extends ConsumerWidget {
  const ActivityButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(activityCountProvider);
    if (n == 0) return const SizedBox.shrink();
    final downloading = ref.watch(
      downloadsProvider.select((v) => v.value?.isNotEmpty ?? false),
    );
    return IconButton(
      tooltip: 'In progress',
      icon: Badge(
        label: Text(countLabel(n)),
        child: Icon(downloading ? Icons.downloading : Icons.graphic_eq),
      ),
      onPressed: () => showActivitySheet(context),
    );
  }
}

/// A badge count: "99+" past 99.
String countLabel(int n) => n > 99 ? '99+' : '$n';

Future<void> showActivitySheet(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.5,
    maxChildSize: 0.9,
    builder: (_, controller) => ActivityList(controller: controller),
  ),
);

/// What's downloading and what's waiting for ad detection, each with a stop
/// button. The list rebuilds only when jobs come or go; each row watches its
/// own progress.
class ActivityList extends ConsumerWidget {
  const ActivityList({super.key, this.controller});

  final ScrollController? controller;

  /// Keys of a progress map, as one value that compares equal while the jobs
  /// stay the same (so progress ticks don't rebuild the list).
  static String _keys(AsyncValue<Map<String, double>> v) =>
      (v.value?.keys ?? const <String>[]).join('\u0000');

  static List<String> _split(String s) =>
      s.isEmpty ? const [] : s.split('\u0000');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = _split(ref.watch(downloadsProvider.select(_keys)));
    // Re-read the analysis queue whenever its membership changes.
    ref.watch(analysisProgressProvider.select(_keys));
    final dl = ref.read(downloadServiceProvider);
    final an = ref.read(analysisServiceProvider);
    final analysing = [?an.running, ...an.waiting];
    final t = Theme.of(context).textTheme;

    final rows = <Widget>[
      if (downloads.isNotEmpty) _Header('Downloading (${downloads.length})'),
      for (final k in downloads)
        _DownloadRow(
          key: ValueKey('dl:$k'),
          k: k,
          title: dl.titleOf(k) ?? 'Episode',
        ),
      if (analysing.isNotEmpty)
        _Header(
          'Finding ads (${analysing.length})',
          action: analysing.length > 1
              ? TextButton(
                  onPressed: an.cancelAll,
                  child: const Text('Stop all'),
                )
              : null,
        ),
      for (final e in analysing)
        _AnalysisRow(key: ValueKey('an:${_key(e)}'), episode: e),
    ];
    if (rows.isEmpty) {
      return ListView(
        controller: controller,
        children: [
          const SizedBox(height: 32),
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Nothing in progress',
            style: t.titleMedium,
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i],
    );
  }

  static String _key(Episode e) => '${e.feedUrl}\n${e.guid}';
}

class _DownloadRow extends ConsumerWidget {
  const _DownloadRow({super.key, required this.k, required this.title});
  final String k;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(downloadsProvider.select((v) => v.value?[k]));
    final dl = ref.read(downloadServiceProvider);
    return _Row(
      title: title,
      progress: dl.hasStarted(k) ? p ?? 0 : null,
      waiting: 'Waiting for a free slot on its server',
      stopTooltip: 'Cancel download',
      onStop: () => dl.cancel(k),
    );
  }
}

class _AnalysisRow extends ConsumerWidget {
  const _AnalysisRow({super.key, required this.episode});
  final Episode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = ActivityList._key(episode);
    final p = ref.watch(analysisProgressProvider.select((v) => v.value?[k]));
    final an = ref.read(analysisServiceProvider);
    final running = an.running;
    final now = running != null && ActivityList._key(running) == k;
    return _Row(
      title: episode.title,
      progress: now ? p ?? 0 : null,
      waiting: 'Waiting',
      stopTooltip: 'Stop detecting ads',
      onStop: () => an.cancel(episode, remember: true),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text, {this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.progress,
    required this.waiting,
    required this.stopTooltip,
    required this.onStop,
  });

  final String title;

  /// `null`: not started yet.
  final double? progress;
  final String waiting;
  final String stopTooltip;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return ListTile(
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: p == null
          ? Text(waiting)
          : Row(
              children: [
                Expanded(child: LinearProgressIndicator(value: p)),
                const SizedBox(width: 12),
                Text('${(p * 100).round()}%'),
              ],
            ),
      trailing: IconButton(
        tooltip: stopTooltip,
        icon: const Icon(Icons.close),
        onPressed: onStop,
      ),
    );
  }
}
