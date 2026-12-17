import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'activity_sheet.dart';
import '../data/database.dart';
import '../state/episode_actions.dart';
import '../state/providers.dart';
import 'episode_list.dart';
import 'episode_tile.dart';

/// The inbox: episodes that arrived since you last looked, newest first.
class NewScreen extends ConsumerStatefulWidget {
  const NewScreen({super.key});

  @override
  ConsumerState<NewScreen> createState() => _NewScreenState();
}

class _NewScreenState extends ConsumerState<NewScreen> with EpisodeListState {
  @override
  Widget build(BuildContext context) {
    final items = ref.watch(newEpisodesProvider);
    final list = visible(
      items.value ?? const <EpisodeItem>[],
      (i) => i.row.key,
    );
    final keys = [for (final i in list) i.row.key];
    return SelectionPopScope(
      selection: selection,
      child: Scaffold(
        appBar: SelectableAppBar(
          selection: selection,
          all: keys,
          kind: ListKind.inbox,
          normal: AppBar(
            title: const Text('New'),
            actions: [
              const ActivityButton(),
              if (list.isNotEmpty) ...[
                IconButton(
                  tooltip: 'Select',
                  icon: const Icon(Icons.checklist),
                  onPressed: () => selection.toggle(keys.first),
                ),
                IconButton(
                  tooltip: 'Clear New',
                  icon: const Icon(Icons.clear_all),
                  onPressed: () => runUndoable(
                    context,
                    ref,
                    keys,
                    'Cleared ${keys.length} from New',
                    ref.read(episodeActionsProvider).dismissNew,
                  ),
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
            : RefreshIndicator(
                onRefresh: () => refreshAll(ref),
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => EpisodeTile(
                    key: ValueKey(list[i].key),
                    row: list[i].row,
                    podcastTitle: list[i].podcastTitle,
                    artworkUrl: list[i].podcastArtwork,
                    kind: ListKind.inbox,
                    selection: selection,
                    onRemoved: () => hide(list[i].row.key),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Refreshes every followed feed (pull to refresh).
Future<void> refreshAll(WidgetRef ref) =>
    ref.read(subscriptionsProvider).refreshAll();

class _Empty extends ConsumerWidget {
  const _Empty();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () => refreshAll(ref),
      child: ListView(
        children: [
          const SizedBox(height: 120),
          Icon(
            Icons.inbox_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'You\'re all caught up',
            style: t.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'New episodes of the shows you follow show up here.',
            style: t.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
