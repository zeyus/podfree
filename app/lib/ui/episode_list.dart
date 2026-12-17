import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/download_shared.dart';
import '../domain/list_order.dart';
import '../settings/app_settings.dart';
import '../state/episode_actions.dart';
import '../state/providers.dart';
import 'widgets.dart';

/// Which list an episode is shown in: decides what an action removes from it.
enum ListKind { inbox, queue, podcast, downloads }

/// The selected episodes of one list (multi-select). Empty: not selecting.
class EpisodeSelection extends ValueNotifier<Set<EpisodeKey>> {
  EpisodeSelection() : super(const {});

  bool get active => value.isNotEmpty;
  bool contains(EpisodeKey k) => value.contains(k);

  void toggle(EpisodeKey k) =>
      value = value.contains(k) ? ({...value}..remove(k)) : {...value, k};

  void selectAll(Iterable<EpisodeKey> keys) => value = keys.toSet();
  void clear() => value = const {};
}

/// Runs a (bulk) action with an "Undo" snack bar that restores played, New and
/// queue state.
Future<void> runUndoable(
  BuildContext context,
  WidgetRef ref,
  Iterable<EpisodeKey> keys,
  String done,
  Future<void> Function(List<EpisodeKey>) action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final undo = await ref.read(episodeActionsProvider).undoable(keys, action);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(done),
        duration: const Duration(seconds: 4),
        // With an action, snack bars stay until dismissed by default.
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
}

String _n(int n) => n == 1 ? '1 episode' : '$n episodes';

/// A swipe on one episode. Returns whether it leaves the list it's shown in.
Future<bool> runSwipe(
  BuildContext context,
  WidgetRef ref,
  SwipeAction swipe,
  EpisodeRow row,
  ListKind kind, {
  required bool queued,
}) async {
  final a = ref.read(episodeActionsProvider);
  final k = [row.key];
  switch (swipe) {
    case SwipeAction.none:
      return false;
    case SwipeAction.queue:
      await runUndoable(
        context,
        ref,
        k,
        queued ? 'Removed from queue' : 'Added to queue',
        queued ? a.dequeue : a.enqueue,
      );
      // Queued episodes leave New; dequeued ones leave the queue.
      return kind == ListKind.queue && queued ||
          kind == ListKind.inbox && !queued;
    case SwipeAction.played:
      await runUndoable(
        context,
        ref,
        k,
        row.played ? 'Marked unplayed' : 'Marked played',
        (k) => a.markPlayed(k, played: !row.played),
      );
      // Downloads stay listed (unless deleting played ones; the list follows).
      return !row.played &&
          kind != ListKind.podcast &&
          kind != ListKind.downloads;
    case SwipeAction.download:
      final messenger = ScaffoldMessenger.of(context);
      if (row.localPath != null) {
        await a.deleteDownloads(k);
        return kind == ListKind.downloads;
      } else if (await a.download(k) > 0) {
        messenger.showSnackBar(const SnackBar(content: Text(downloadFailed)));
      }
      return false;
  }
}

/// Asks, then deletes [keys]' downloads (not the one playing). Files can't be
/// brought back, so there's no undo; the dialog says how much space it frees.
Future<bool> confirmDeleteDownloads(
  BuildContext context,
  WidgetRef ref,
  List<EpisodeKey> keys,
) async {
  final a = ref.read(episodeActionsProvider);
  final db = ref.read(databaseProvider);
  final messenger = ScaffoldMessenger.of(context);
  final paths = [for (final r in await db.episodesByKeys(keys)) ?r.localPath];
  final bytes = await fileBytes(paths);
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Delete ${_n(paths.length)}?'),
      content: Text(
        'Frees ${formatBytes(bytes)}. The episodes stay in their podcasts and '
        'can be downloaded again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  final deleted = await a.deleteDownloads(keys, keepPlaying: true);
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        deleted < paths.length
            ? 'Deleted ${_n(deleted)} (kept the one playing)'
            : 'Deleted ${_n(deleted)}',
      ),
    ),
  );
  return true;
}

/// Sort and filter choices for an episode list.
class SortMenu extends StatelessWidget {
  const SortMenu({
    required this.sorts,
    required this.sort,
    required this.hidePlayed,
    required this.onSort,
    required this.onHidePlayed,
    super.key,
  });

  final List<EpisodeSort> sorts;
  final EpisodeSort sort;
  final bool hidePlayed;
  final ValueChanged<EpisodeSort> onSort;
  final ValueChanged<bool> onHidePlayed;

  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
    tooltip: 'Sort and filter',
    icon: Icon(hidePlayed ? Icons.filter_list_alt : Icons.sort),
    onSelected: (v) => v is EpisodeSort ? onSort(v) : onHidePlayed(!hidePlayed),
    itemBuilder: (_) => [
      for (final s in sorts)
        CheckedPopupMenuItem(
          value: s,
          checked: s == sort,
          child: Text(s.label),
        ),
      const PopupMenuDivider(),
      CheckedPopupMenuItem(
        value: 'hidePlayed',
        checked: hidePlayed,
        child: const Text('Hide played'),
      ),
    ],
  );
}

/// The app bar while selecting: count, select all, and bulk actions.
class SelectionAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const SelectionAppBar({
    required this.selection,
    required this.all,
    required this.kind,
    super.key,
  });

  final EpisodeSelection selection;

  /// Every episode in the list, for "select all".
  final List<EpisodeKey> all;
  final ListKind kind;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.read(episodeActionsProvider);
    final keys = selection.value.toList();
    Future<void> bulk(
      String done,
      Future<void> Function(List<EpisodeKey>) action,
    ) async {
      selection.clear();
      await runUndoable(context, ref, keys, done, action);
    }

    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close),
        onPressed: selection.clear,
      ),
      title: Text('${keys.length} selected'),
      actions: [
        if (keys.length < all.length)
          IconButton(
            tooltip: 'Select all',
            icon: const Icon(Icons.select_all),
            onPressed: () => selection.selectAll(all),
          ),
        if (kind == ListKind.downloads)
          IconButton(
            tooltip: 'Delete downloads',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (!await confirmDeleteDownloads(context, ref, keys)) return;
              selection.clear();
            },
          ),
        if (kind == ListKind.queue)
          IconButton(
            tooltip: 'Remove from queue',
            icon: const Icon(Icons.playlist_remove),
            onPressed: () =>
                bulk('Removed ${_n(keys.length)} from queue', a.dequeue),
          )
        else
          IconButton(
            tooltip: 'Add to queue',
            icon: const Icon(Icons.playlist_add),
            onPressed: () => bulk('Queued ${_n(keys.length)}', a.enqueue),
          ),
        IconButton(
          tooltip: 'Mark played',
          icon: const Icon(Icons.done_all),
          onPressed: () =>
              bulk('Marked ${_n(keys.length)} played', a.markPlayed),
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) async {
            switch (v) {
              case 'next':
                await bulk('${_n(keys.length)} up next', a.playNext);
              case 'unplayed':
                await bulk(
                  'Marked ${_n(keys.length)} unplayed',
                  (k) => a.markPlayed(k, played: false),
                );
              case 'dismiss':
                await bulk('Removed ${_n(keys.length)} from New', a.dismissNew);
              case 'download':
                selection.clear();
                final messenger = ScaffoldMessenger.of(context);
                final failed = await a.download(keys);
                if (failed > 0) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('${_n(failed)} failed to download')),
                  );
                }
              case 'delete':
                if (await confirmDeleteDownloads(context, ref, keys)) {
                  selection.clear();
                }
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'next', child: Text('Play next')),
            const PopupMenuItem(
              value: 'unplayed',
              child: Text('Mark unplayed'),
            ),
            if (kind == ListKind.inbox)
              const PopupMenuItem(
                value: 'dismiss',
                child: Text('Remove from New'),
              ),
            if (kind != ListKind.downloads) ...[
              const PopupMenuItem(value: 'download', child: Text('Download')),
              const PopupMenuItem(
                value: 'delete',
                child: Text('Delete downloads'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Swaps in [SelectionAppBar] while [selection] is active; rebuilds only the
/// bar when the selection changes.
class SelectableAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SelectableAppBar({
    required this.selection,
    required this.all,
    required this.kind,
    required this.normal,
    super.key,
  });

  final EpisodeSelection selection;
  final List<EpisodeKey> all;
  final ListKind kind;
  final PreferredSizeWidget normal;

  @override
  Size get preferredSize => normal.preferredSize;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: selection,
    builder: (context, selected, _) => selected.isEmpty
        ? normal
        : SelectionAppBar(selection: selection, all: all, kind: kind),
  );
}

/// Back cancels the selection first.
class SelectionPopScope extends StatelessWidget {
  const SelectionPopScope({
    required this.selection,
    required this.child,
    super.key,
  });

  final EpisodeSelection selection;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: selection,
    child: child,
    builder: (context, selected, child) => PopScope(
      canPop: selected.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) selection.clear();
      },
      child: child!,
    ),
  );
}

/// List state shared by the episode lists: the selection, and episodes a swipe
/// just removed (hidden until the database update arrives).
mixin EpisodeListState<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final selection = EpisodeSelection();
  final _hidden = <EpisodeKey>{};

  /// [items] without the ones swiped away; forgets swipes the data caught up on.
  List<E> visible<E>(List<E> items, EpisodeKey Function(E) key) {
    if (_hidden.isEmpty) return items;
    final present = {for (final i in items) key(i)};
    _hidden.retainWhere(present.contains);
    return [
      for (final i in items)
        if (!_hidden.contains(key(i))) i,
    ];
  }

  void hide(EpisodeKey k) => setState(() => _hidden.add(k));

  @override
  void dispose() {
    selection.dispose();
    super.dispose();
  }
}
