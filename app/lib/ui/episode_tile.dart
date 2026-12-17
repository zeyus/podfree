import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../analysis/analysis_service.dart';
import '../data/database.dart';
import '../data/downloads.dart';
import '../domain/models.dart';
import '../settings/app_settings.dart';
import '../state/episode_actions.dart';
import '../state/providers.dart';
import 'episode_list.dart';
import 'info_sheet.dart';
import 'player_screen.dart';
import 'podcast_screen.dart';
import 'shell.dart';
import 'widgets.dart';

/// One episode in any list (a podcast's episodes, New, Queue).
///
/// Watches only its own download/analysis progress and queue membership, so a
/// progress tick rebuilds one tile, not the list.
class EpisodeTile extends ConsumerWidget {
  const EpisodeTile({
    required this.row,
    this.podcastTitle,
    this.artworkUrl,
    this.leading,
    this.handle,
    this.kind = ListKind.podcast,
    this.selection,
    this.onRemoved,
    super.key,
  });

  final EpisodeRow row;

  /// Shown above the title in lists that mix podcasts.
  final String? podcastTitle;

  /// Episode or podcast artwork, for lists that mix podcasts.
  final String? artworkUrl;

  /// Replaces the artwork.
  final Widget? leading;

  /// Shown before the artwork, e.g. the queue's drag handle.
  final Widget? handle;

  /// The list it's in, for what swipes and menus remove from it.
  final ListKind kind;

  /// Multi-select: long-press starts it, taps then toggle.
  final EpisodeSelection? selection;

  /// Called when a swipe took the episode out of this list, so the list can
  /// drop it at once (before the database update arrives).
  final VoidCallback? onRemoved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ep = row.toEpisode();
    final key = DownloadService.key(ep);
    final download = ref.watch(downloadsProvider.select((v) => v.value?[key]));
    final detecting = ref.watch(
      analysisProgressProvider.select((v) => v.value?[AnalysisService.key(ep)]),
    );
    final queued = ref.watch(
      queueKeysProvider.select((v) => v.value?.contains(row.key) ?? false),
    );
    // Only the rows that change rebuild when another episode loads.
    final loaded = ref.watch(
      nowPlayingProvider.select((v) {
        final e = v.value?.episode;
        return e != null && (e.feedUrl, e.guid) == row.key;
      }),
    );
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    // Played episodes are faded, so what's left to hear stands out.
    final played = row.played;
    Color fade(Color c) => played ? c.withValues(alpha: 0.55) : c;
    final muted = t.bodySmall?.copyWith(color: fade(scheme.onSurfaceVariant));
    final left = _remaining(row);
    final meta = [
      if (ep.published != null) formatDate(ep.published!),
      if (left != null)
        '${formatLength(left)} left'
      else if (ep.duration != null)
        formatLength(ep.duration!),
    ].join(' · ');
    final art =
        leading ??
        (artworkUrl != null || ep.artworkUrl != null
            ? Artwork(
                url: ep.artworkUrl ?? artworkUrl,
                size: 48,
                radius: 8,
                dimmed: played,
              )
            : null);
    final start = handle == null
        ? art
        : art == null
        ? handle
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [handle!, const SizedBox(width: 8), art],
          );
    Widget tile({required bool selecting, required bool selected}) => ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      selected: selected,
      selectedTileColor: scheme.secondaryContainer.withValues(alpha: 0.5),
      tileColor: loaded ? scheme.primary.withValues(alpha: 0.1) : null,
      leading: selecting
          ? SizedBox.square(
              dimension: 48,
              child: Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: selected ? scheme.primary : scheme.outline,
              ),
            )
          : start,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (podcastTitle != null)
            // Tapping the podcast's name opens the podcast (not while
            // selecting: then the whole tile toggles).
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: selecting
                  ? null
                  : () => PodcastScreen.push(Navigator.of(context), ep.feedUrl),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  podcastTitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.labelMedium?.copyWith(color: fade(scheme.primary)),
                ),
              ),
            ),
          Text(
            ep.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: loaded
                ? t.bodyLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  )
                : played
                ? t.bodyLarge?.copyWith(color: fade(scheme.onSurfaceVariant))
                : null,
          ),
        ],
      ),
      subtitle: Row(
        children: [
          if (loaded) ...[
            Icon(
              Icons.play_circle,
              size: 16,
              color: scheme.primary,
              semanticLabel: 'In the player',
            ),
            const SizedBox(width: 4),
          ],
          if (row.isNew) ...[
            Icon(Icons.fiber_new, size: 16, color: scheme.primary),
            const SizedBox(width: 4),
          ],
          if (queued && !loaded) ...[
            Icon(Icons.queue_music, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          if (row.played) ...[
            Icon(Icons.check, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ),
          if (detecting != null) ...[
            const SizedBox(width: 8),
            Text(
              'Detecting ads ${(detecting * 100).round()}%',
              style: t.bodySmall?.copyWith(color: scheme.primary),
            ),
          ] else if (row.analyzedModel != null &&
              row.analysisError == null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: 'Checked for ads on this device',
              child: Icon(
                Icons.shield_outlined,
                size: 14,
                color: scheme.primary,
              ),
            ),
          ],
        ],
      ),
      trailing: selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DownloadButton(episode: ep, progress: download),
                _Menu(
                  row: row,
                  queued: queued,
                  detecting: detecting != null,
                  showPodcast: kind != ListKind.podcast,
                ),
              ],
            ),
      onTap: selecting
          ? () => selection!.toggle(row.key)
          : () => playAndOpen(context, ref, ep),
      onLongPress: selection == null ? null : () => selection!.toggle(row.key),
    );

    final sel = selection;
    if (sel == null) {
      return _swipeable(
        context,
        ref,
        queued,
        tile(selecting: false, selected: false),
      );
    }
    // Rebuilds on selection changes only (taps), never on playback ticks.
    return ValueListenableBuilder<Set<EpisodeKey>>(
      valueListenable: sel,
      builder: (context, selected, _) {
        final selecting = selected.isNotEmpty;
        final w = tile(
          selecting: selecting,
          selected: selected.contains(row.key),
        );
        return selecting ? w : _swipeable(context, ref, queued, w);
      },
    );
  }

  Widget _swipeable(
    BuildContext context,
    WidgetRef ref,
    bool queued,
    Widget child,
  ) {
    final settings = ref.read(settingsProvider);
    final right = settings.swipeRight, left = settings.swipeLeft;
    if (right == SwipeAction.none && left == SwipeAction.none) return child;
    final scheme = Theme.of(context).colorScheme;
    Widget bg(SwipeAction a, Alignment align) => Container(
      color: switch (a) {
        SwipeAction.played => scheme.tertiaryContainer,
        SwipeAction.download => scheme.secondaryContainer,
        _ => scheme.primaryContainer,
      },
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Icon(_swipeIcon(a, queued), color: scheme.onPrimaryContainer),
    );
    return Dismissible(
      key: ValueKey(('swipe', row.key)),
      direction: switch ((right, left)) {
        (SwipeAction.none, _) => DismissDirection.endToStart,
        (_, SwipeAction.none) => DismissDirection.startToEnd,
        _ => DismissDirection.horizontal,
      },
      background: bg(right, Alignment.centerLeft),
      secondaryBackground: bg(left, Alignment.centerRight),
      confirmDismiss: (dir) async {
        final a = dir == DismissDirection.startToEnd ? right : left;
        final leaves = await runSwipe(
          context,
          ref,
          a,
          row,
          kind,
          queued: queued,
        );
        return leaves && onRemoved != null;
      },
      onDismissed: (_) => onRemoved?.call(),
      child: child,
    );
  }

  IconData _swipeIcon(SwipeAction a, bool queued) => switch (a) {
    SwipeAction.queue => queued ? Icons.playlist_remove : Icons.playlist_add,
    SwipeAction.played => row.played ? Icons.remove_done : Icons.done_all,
    SwipeAction.download =>
      row.localPath != null ? Icons.delete_outline : Icons.download_outlined,
    SwipeAction.none => Icons.block,
  };

  static Duration? _remaining(EpisodeRow r) {
    if (r.played || r.positionMs <= 0 || r.durationMs == null) return null;
    final left = Duration(milliseconds: r.durationMs! - r.positionMs);
    return left > Duration.zero ? left : null;
  }
}

/// Starts [episode] and shows the full player above the tabs, unless it's
/// docked beside them.
void playAndOpen(BuildContext context, WidgetRef ref, Episode episode) {
  ref.read(playerServiceProvider).playEpisode(episode);
  if (HomeShell.docksPlayer(context)) return;
  Navigator.of(context, rootNavigator: true).push(PlayerScreen.route());
}

enum _Action {
  playNext,
  enqueue,
  dequeue,
  played,
  unplayed,
  dismiss,
  podcast,
  detect,
  stopDetecting,
  info,
}

class _Menu extends ConsumerWidget {
  const _Menu({
    required this.row,
    required this.queued,
    required this.detecting,
    required this.showPodcast,
  });
  final EpisodeRow row;
  final bool queued;

  /// Ad detection is queued or running for it.
  final bool detecting;

  /// Offer "Go to podcast" (not in the podcast's own list).
  final bool showPodcast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.read(episodeActionsProvider);
    final k = [row.key];
    // Read when the menu opens, not on every build.
    AnalysisService analysis() => ref.read(analysisServiceProvider);
    return PopupMenuButton<_Action>(
      tooltip: 'More',
      onSelected: (v) => switch (v) {
        _Action.playNext => a.playNext(k),
        _Action.enqueue => a.enqueue(k),
        _Action.dequeue => a.dequeue(k),
        _Action.played => a.markPlayed(k),
        _Action.unplayed => a.markPlayed(k, played: false),
        _Action.dismiss => a.dismissNew(k),
        _Action.podcast => PodcastScreen.push(
          Navigator.of(context),
          row.feedUrl,
        ),
        _Action.detect => analysis().retry(row.toEpisode()),
        _Action.stopDetecting => analysis().cancel(
          row.toEpisode(),
          remember: true,
        ),
        _Action.info => showEpisodeInfo(context, ref, row),
      },
      itemBuilder: (_) => [
        if (showPodcast)
          const PopupMenuItem(
            value: _Action.podcast,
            child: ListTile(
              leading: Icon(Icons.podcasts),
              title: Text('Go to podcast'),
            ),
          ),
        const PopupMenuItem(
          value: _Action.playNext,
          child: ListTile(
            leading: Icon(Icons.playlist_play),
            title: Text('Play next'),
          ),
        ),
        if (queued)
          const PopupMenuItem(
            value: _Action.dequeue,
            child: ListTile(
              leading: Icon(Icons.playlist_remove),
              title: Text('Remove from queue'),
            ),
          )
        else
          const PopupMenuItem(
            value: _Action.enqueue,
            child: ListTile(
              leading: Icon(Icons.playlist_add),
              title: Text('Add to queue'),
            ),
          ),
        if (row.played)
          const PopupMenuItem(
            value: _Action.unplayed,
            child: ListTile(
              leading: Icon(Icons.remove_done),
              title: Text('Mark unplayed'),
            ),
          )
        else
          const PopupMenuItem(
            value: _Action.played,
            child: ListTile(
              leading: Icon(Icons.done_all),
              title: Text('Mark played'),
            ),
          ),
        if (row.isNew)
          const PopupMenuItem(
            value: _Action.dismiss,
            child: ListTile(
              leading: Icon(Icons.inbox_outlined),
              title: Text('Remove from New'),
            ),
          ),
        if (detecting)
          const PopupMenuItem(
            value: _Action.stopDetecting,
            child: ListTile(
              leading: Icon(Icons.stop_circle_outlined),
              title: Text('Stop detecting ads'),
            ),
          )
        // Detection runs on downloads only, and needs the model.
        else if (row.localPath != null && analysis().available == true)
          PopupMenuItem(
            value: _Action.detect,
            child: ListTile(
              leading: const Icon(Icons.youtube_searched_for),
              title: Text(
                row.analyzedModel == null ? 'Detect ads' : 'Detect ads again',
              ),
            ),
          ),
        if (showAdvanced(ref))
          const PopupMenuItem(
            value: _Action.info,
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Episode information'),
            ),
          ),
      ],
    );
  }
}

/// Download, progress, or "remove download".
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    required this.episode,
    required this.progress,
    super.key,
  });
  final Episode episode;
  final double? progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.read(downloadServiceProvider);
    final actions = ref.read(episodeActionsProvider);
    if (progress != null) {
      return SizedBox.square(
        dimension: 40,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: CircularProgressIndicator(
            value: progress! > 0 ? progress : null,
            strokeWidth: 2.5,
          ),
        ),
      );
    }
    if (episode.isDownloaded) {
      return IconButton(
        tooltip: 'Remove download',
        icon: const Icon(Icons.download_done),
        onPressed: () => downloads.delete(episode),
      );
    }
    return IconButton(
      tooltip: 'Download',
      icon: const Icon(Icons.download_outlined),
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        // Through the actions, so "add downloads to the queue" applies.
        if (await actions.download([(episode.feedUrl, episode.guid)]) > 0) {
          messenger.showSnackBar(const SnackBar(content: Text(downloadFailed)));
        }
      },
    );
  }
}
