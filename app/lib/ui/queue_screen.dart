import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'activity_sheet.dart';
import '../data/database.dart';
import '../state/episode_actions.dart';
import '../state/providers.dart';
import 'episode_list.dart';
import 'episode_tile.dart';

/// What plays next, in order. Drag to reorder.
class QueueScreen extends ConsumerStatefulWidget {
  const QueueScreen({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen>
    with EpisodeListState {
  /// The order shown while a reorder is being written, so the dropped tile
  /// doesn't jump back for a frame.
  List<EpisodeKey>? _pending;

  /// Show artwork beside the drag handles (a setting); the list rebuilds
  /// only when it's switched.
  late final ValueNotifier<bool> _artwork = ref
      .read(settingsProvider)
      .queueArtwork;

  @override
  void initState() {
    super.initState();
    _artwork.addListener(_changed);
  }

  @override
  void dispose() {
    _artwork.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  static Widget _handle(int i) => ReorderableDragStartListener(
    index: i,
    child: const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Icon(Icons.drag_handle),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(queueProvider);
    var list = visible(items.value ?? const <EpisodeItem>[], (i) => i.row.key);
    final pending = _pending;
    if (pending != null) {
      final byKey = {for (final i in list) i.row.key: i};
      final reordered = [for (final k in pending) ?byKey[k]];
      if (reordered.length == list.length) list = reordered;
    }
    final keys = [for (final i in list) i.row.key];
    return SelectionPopScope(
      selection: selection,
      child: Scaffold(
        appBar: SelectableAppBar(
          selection: selection,
          all: keys,
          kind: ListKind.queue,
          normal: AppBar(
            title: const Text('Queue'),
            actions: [
              const ActivityButton(),
              if (list.isNotEmpty) ...[
                IconButton(
                  tooltip: 'Select',
                  icon: const Icon(Icons.checklist),
                  onPressed: () => selection.toggle(keys.first),
                ),
                IconButton(
                  tooltip: 'Clear queue',
                  icon: const Icon(Icons.clear_all),
                  onPressed: () => runUndoable(
                    context,
                    ref,
                    keys,
                    'Queue cleared',
                    ref.read(episodeActionsProvider).dequeue,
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
            : ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: list.length,
                onReorderItem: (from, to) {
                  final order = [...keys];
                  order.insert(to, order.removeAt(from));
                  setState(() => _pending = order);
                  ref.read(databaseProvider).reorderQueue(order).whenComplete(
                    () {
                      if (mounted) setState(() => _pending = null);
                    },
                  );
                },
                itemBuilder: (_, i) => EpisodeTile(
                  key: ValueKey(list[i].key),
                  row: list[i].row,
                  podcastTitle: list[i].podcastTitle,
                  kind: ListKind.queue,
                  selection: selection,
                  onRemoved: () => hide(list[i].row.key),
                  artworkUrl: _artwork.value ? list[i].podcastArtwork : null,
                  leading: _artwork.value ? null : _handle(i),
                  handle: _artwork.value ? _handle(i) : null,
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music,
              size: 56,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('Nothing queued', style: t.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Use "Add to queue" or "Play next" on any episode. '
              'When an episode ends, the next one in the queue starts.',
              style: t.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
