import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../domain/list_order.dart';
import '../domain/models.dart';
import '../domain/podcast_prefs.dart';
import '../state/episode_actions.dart';
import '../state/providers.dart';
import 'episode_list.dart';
import 'episode_tile.dart';
import 'info_sheet.dart';
import 'podcast_settings_screen.dart';
import 'widgets.dart';

class PodcastScreen extends ConsumerStatefulWidget {
  const PodcastScreen({required this.feedUrl, super.key});

  final String feedUrl;

  static const routeName = 'podcast';

  static Route<void> route(String feedUrl) => MaterialPageRoute(
    settings: RouteSettings(name: routeName, arguments: feedUrl),
    builder: (_) => PodcastScreen(feedUrl: feedUrl),
  );

  /// Opens [feedUrl]'s page on [nav], unless it is already the page on top.
  static void push(NavigatorState nav, String feedUrl) {
    Route<dynamic>? top;
    nav.popUntil((r) {
      top = r;
      return true;
    });
    final s = top?.settings;
    if (s?.name == routeName && s?.arguments == feedUrl) return;
    unawaited(nav.push(route(feedUrl)));
  }

  @override
  ConsumerState<PodcastScreen> createState() => _PodcastScreenState();
}

class _PodcastScreenState extends ConsumerState<PodcastScreen>
    with EpisodeListState {
  @override
  Widget build(BuildContext context) {
    final feedUrl = widget.feedUrl;
    final podcast = ref.watch(podcastProvider(feedUrl)).value;
    final episodes = ref.watch(episodesProvider(feedUrl));
    final settings = ref.read(settingsProvider);
    final quiet = EffectivePrefs(
      settings,
      ref.watch(podcastPrefsProvider(feedUrl)).value ?? PodcastPrefs.none,
    ).justFollow;
    final sort = settings.podcastSort(feedUrl);
    final hidePlayed = settings.podcastHidePlayed;
    List<EpisodeRow> order(List<EpisodeRow> r) =>
        orderEpisodes(r, row: (e) => e, sort: sort, hidePlayed: hidePlayed);
    final rows = order(episodes.value ?? const <EpisodeRow>[]);
    final a = ref.read(episodeActionsProvider);
    return SelectionPopScope(
      selection: selection,
      child: Scaffold(
        appBar: SelectableAppBar(
          selection: selection,
          all: [for (final r in rows) r.key],
          kind: ListKind.podcast,
          normal: AppBar(
            actions: [
              SortMenu(
                sorts: const [EpisodeSort.newest, EpisodeSort.oldest],
                sort: sort,
                hidePlayed: hidePlayed,
                onSort: (s) async {
                  await settings.setPodcastSort(feedUrl, s);
                  setState(() {});
                },
                onHidePlayed: (v) async {
                  await settings.setPodcastHidePlayed(v);
                  setState(() {});
                },
              ),
              IconButton(
                tooltip: 'Podcast settings',
                icon: const Icon(Icons.tune),
                onPressed: () =>
                    Navigator.of(context)
                        .push(PodcastSettingsScreen.route(feedUrl)),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'select':
                      if (rows.isNotEmpty) selection.toggle(rows.first.key);
                    case 'played':
                      final keys = [
                        for (final r in rows)
                          if (!r.played) r.key,
                      ];
                      if (keys.isEmpty) return;
                      await runUndoable(
                        context,
                        ref,
                        keys,
                        'Marked ${keys.length} played',
                        a.markPlayed,
                      );
                    case 'justFollow':
                      await setJustFollow(ref, feedUrl, !quiet);
                    case 'info':
                      await showPodcastInfo(context, ref, feedUrl);
                    case 'unfollow':
                      Navigator.of(context).pop();
                      await ref.read(subscriptionsProvider).unfollow(feedUrl);
                  }
                },
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: 'justFollow',
                    checked: quiet,
                    child: const Text('Just follow'),
                  ),
                  const PopupMenuItem(
                    value: 'select',
                    child: ListTile(
                      leading: Icon(Icons.checklist),
                      title: Text('Select episodes'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'played',
                    child: ListTile(
                      leading: Icon(Icons.done_all),
                      title: Text('Mark all played'),
                    ),
                  ),
                  if (showAdvanced(ref))
                    const PopupMenuItem(
                      value: 'info',
                      child: ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text('Podcast information'),
                      ),
                    ),
                  const PopupMenuItem(
                    value: 'unfollow',
                    child: ListTile(
                      leading: Icon(Icons.remove_circle_outline),
                      title: Text('Unfollow'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        body: RefreshIndicator(
          onRefresh: () => ref.read(subscriptionsProvider).refresh(feedUrl),
          child: CustomScrollView(
            slivers: [
              if (podcast != null)
                SliverToBoxAdapter(child: _Header(podcast: podcast)),
              episodes.when(
                loading: () => const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) =>
                    SliverFillRemaining(child: Center(child: Text('$e'))),
                data: (all) => SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) => EpisodeTile(
                    key: ValueKey(rows[i].key),
                    row: rows[i],
                    selection: selection,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.podcast});
  final Podcast podcast;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Artwork(url: podcast.artworkUrl, size: 112, radius: 16),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  podcast.title,
                  style: t.titleLarge,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  podcast.author,
                  style: t.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
