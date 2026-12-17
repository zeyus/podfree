import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'activity_sheet.dart';
import '../data/database.dart';
import '../domain/list_order.dart';
import '../state/episode_actions.dart';
import '../state/providers.dart';
import 'episode_list.dart';
import 'episode_tile.dart';
import 'widgets.dart';

/// Space the downloads take, refreshed whenever the list changes.
final _downloadBytesProvider = FutureProvider.autoDispose<int>((ref) async {
  final items = await ref.watch(downloadedEpisodesProvider.future);
  return fileBytes([for (final i in items) ?i.row.localPath]);
});

/// Episodes on this device: how much space they take, and deleting them one
/// at a time, several, or all.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen>
    with EpisodeListState {
  @override
  Widget build(BuildContext context) {
    final items = ref.watch(downloadedEpisodesProvider);
    final settings = ref.read(settingsProvider);
    final sort = settings.downloadsSort;
    final hidePlayed = settings.downloadsHidePlayed;
    final list = visible(
      orderEpisodes(
        items.value ?? const <EpisodeItem>[],
        row: (i) => i.row,
        sort: sort,
        hidePlayed: hidePlayed,
        podcastOf: (i) => i.podcastTitle,
      ),
      (i) => i.row.key,
    );
    final keys = [for (final i in list) i.row.key];
    final bytes = ref.watch(_downloadBytesProvider).value;
    final t = Theme.of(context).textTheme;
    return SelectionPopScope(
      selection: selection,
      child: Scaffold(
        appBar: SelectableAppBar(
          selection: selection,
          all: keys,
          kind: ListKind.downloads,
          normal: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Downloads'),
                if (list.isNotEmpty)
                  Text(
                    [
                      list.length == 1
                          ? '1 episode'
                          : '${list.length} episodes',
                      if (bytes != null) formatBytes(bytes),
                    ].join(' · '),
                    style: t.bodySmall,
                  ),
              ],
            ),
            actions: [
              const ActivityButton(),
              SortMenu(
                sorts: EpisodeSort.values,
                sort: sort,
                hidePlayed: hidePlayed,
                onSort: (s) async {
                  await settings.setDownloadsSort(s);
                  setState(() {});
                },
                onHidePlayed: (v) async {
                  await settings.setDownloadsHidePlayed(v);
                  setState(() {});
                },
              ),
              if (list.isNotEmpty) ...[
                IconButton(
                  tooltip: 'Select',
                  icon: const Icon(Icons.checklist),
                  onPressed: () => selection.toggle(keys.first),
                ),
                IconButton(
                  tooltip: 'Delete all',
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: () => confirmDeleteDownloads(context, ref, keys),
                ),
              ],
            ],
          ),
        ),
        body: items.isLoading && !items.hasValue
            ? const Center(child: CircularProgressIndicator())
            : items.hasError
            ? Center(child: Text('${items.error}'))
            : list.isEmpty
            ? const _Empty()
            : ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => EpisodeTile(
                  key: ValueKey(list[i].key),
                  row: list[i].row,
                  podcastTitle: list[i].podcastTitle,
                  artworkUrl: list[i].podcastArtwork,
                  kind: ListKind.downloads,
                  selection: selection,
                  onRemoved: () => hide(list[i].row.key),
                ),
              ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(
      children: [
        const SizedBox(height: 120),
        Icon(
          Icons.download_done_outlined,
          size: 56,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Nothing downloaded',
          style: t.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Downloaded episodes play offline and get their ads found.',
          style: t.bodyMedium,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
