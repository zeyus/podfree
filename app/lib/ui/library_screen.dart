import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'activity_sheet.dart';
import 'add_feed_flow.dart';
import 'backup_flows.dart';
import 'info_sheet.dart';
import '../domain/models.dart';
import '../domain/podcast_prefs.dart';
import '../state/providers.dart';
import 'new_screen.dart';
import 'opml_flows.dart';
import 'podcast_screen.dart';
import 'podcast_settings_screen.dart';
import 'search_screen.dart';
import 'widgets.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final podcasts = ref.watch(podcastsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        actions: [
          const ActivityButton(),
          IconButton(
            tooltip: 'Find podcasts',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(SearchScreen.route()),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) => switch (v) {
              'url' => addFeedByUrlFlow(context, ref),
              'import' => importOpmlFlow(context, ref),
              'export' => exportOpmlFlow(context, ref),
              _ => refreshAll(ref),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('Refresh all')),
              PopupMenuItem(value: 'url', child: Text('Add by feed URL')),
              PopupMenuItem(value: 'import', child: Text('Import (OPML)')),
              PopupMenuItem(value: 'export', child: Text('Export (OPML)')),
            ],
          ),
        ],
      ),
      body: podcasts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load your library: $e')),
        data: (list) => list.isEmpty
            ? const _EmptyLibrary()
            : RefreshIndicator(
                onRefresh: () => refreshAll(ref),
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, i) => _PodcastTile(
                    key: ValueKey(list[i].feedUrl),
                    podcast: list[i],
                  ),
                ),
              ),
      ),
    );
  }
}

enum _Menu { justFollow, settings, refresh, info, unfollow }

class _PodcastTile extends ConsumerWidget {
  const _PodcastTile({required this.podcast, super.key});
  final Podcast podcast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = podcast.feedUrl;
    // Only this tile rebuilds when this podcast's settings change.
    final prefs = ref.watch(
      allPodcastPrefsProvider.select((v) => v.value?[feed]),
    );
    final effective = EffectivePrefs(
      ref.read(settingsProvider),
      prefs ?? PodcastPrefs.none,
    );
    final auto = effective.autoDownload;
    final quiet = effective.justFollow;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      leading: Artwork(url: podcast.artworkUrl),
      title: Text(podcast.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          if (auto) ...[
            Tooltip(
              message: 'Downloads new episodes',
              child: Icon(
                Icons.download_for_offline_outlined,
                size: 14,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (quiet) ...[
            Tooltip(
              message: 'Just following: new episodes stay on its page',
              child: Icon(
                Icons.notifications_paused_outlined,
                size: 14,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (prefs != null && !prefs.isEmpty && !quiet) ...[
            Tooltip(
              message: 'Has its own settings',
              child: Icon(Icons.tune, size: 14, color: scheme.primary),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              podcast.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      trailing: PopupMenuButton<_Menu>(
        tooltip: 'More',
        onSelected: (v) async {
          final messenger = ScaffoldMessenger.of(context);
          switch (v) {
            case _Menu.justFollow:
              await setJustFollow(ref, feed, !quiet);
            case _Menu.settings:
              await Navigator.of(context)
                  .push(PodcastSettingsScreen.route(feed));
            case _Menu.refresh:
              try {
                await ref.read(subscriptionsProvider).refresh(feed);
              } on Object catch (e) {
                messenger.showSnackBar(
                  SnackBar(content: Text('Could not refresh: $e')),
                );
              }
            case _Menu.info:
              await showPodcastInfo(context, ref, feed);
            case _Menu.unfollow:
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text('Unfollow ${podcast.title}?'),
                  content: const Text(
                    'Its episodes, downloads and settings are removed.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Unfollow'),
                    ),
                  ],
                ),
              );
              if (ok ?? false) {
                await ref.read(subscriptionsProvider).unfollow(feed);
              }
          }
        },
        itemBuilder: (_) => [
          CheckedPopupMenuItem(
            value: _Menu.justFollow,
            checked: quiet,
            child: const Text('Just follow'),
          ),
          const PopupMenuItem(
            value: _Menu.settings,
            child: ListTile(
              leading: Icon(Icons.tune),
              title: Text('Podcast settings'),
            ),
          ),
          const PopupMenuItem(
            value: _Menu.refresh,
            child: ListTile(
              leading: Icon(Icons.refresh),
              title: Text('Refresh'),
            ),
          ),
          if (showAdvanced(ref))
            const PopupMenuItem(
              value: _Menu.info,
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Podcast information'),
              ),
            ),
          const PopupMenuItem(
            value: _Menu.unfollow,
            child: ListTile(
              leading: Icon(Icons.remove_circle_outline),
              title: Text('Unfollow'),
            ),
          ),
        ],
      ),
      onTap: () => Navigator.of(context).push(PodcastScreen.route(feed)),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.podcasts,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('No podcasts yet', style: t.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Find a show to follow. Podfree skips its ads for you.',
              style: t.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.search),
              label: const Text('Find podcasts'),
              onPressed: () => Navigator.of(context).push(SearchScreen.route()),
            ),
            const SizedBox(height: 8),
            Consumer(
              builder: (context, ref, _) => TextButton.icon(
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('Import from another app'),
                onPressed: () => importOpmlFlow(context, ref),
              ),
            ),
            Consumer(
              builder: (context, ref, _) => TextButton.icon(
                icon: const Icon(Icons.settings_backup_restore),
                label: const Text('Restore a backup'),
                onPressed: () => importBackupFlow(context, ref),
              ),
            ),
            Consumer(
              builder: (context, ref, _) => TextButton.icon(
                icon: const Icon(Icons.rss_feed),
                label: const Text('Add by feed URL'),
                onPressed: () => addFeedByUrlFlow(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
