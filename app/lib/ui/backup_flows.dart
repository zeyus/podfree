import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../background/background_refresh.dart';
import '../data/backup.dart';
import '../data/database.dart';
import '../domain/list_order.dart';
import '../state/providers.dart';

/// Saves a backup file, after saying what's in it.
Future<void> exportBackupFlow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final settings = ref.read(settingsProvider);
  final withAccount = await showDialog<bool>(
    context: context,
    builder: (_) => _ExportDialog(account: settings.syncAccount?.username),
  );
  if (withAccount == null) return;
  try {
    final json = await Backup.write(
      ref.read(databaseProvider),
      settings,
      app: (await PackageInfo.fromPlatform()).version,
      withAccount: withAccount,
    );
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save the backup',
      fileName: 'podfree-backup-$day.json',
      bytes: utf8.encode(json),
      mimeType: 'application/json',
    );
    if (saved != null) {
      messenger.showSnackBar(const SnackBar(content: Text('Backup saved')));
    }
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
  }
}

/// Picks a backup file, asks what to take from it, and restores that.
Future<void> importBackupFlow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  // Any file: some pickers don't offer .json ones otherwise.
  final files = await FilePicker.pickFiles(dialogTitle: 'Open a backup');
  if (files.isEmpty || !context.mounted) return;
  final Backup backup;
  final String app;
  try {
    final file = files.single;
    if ((await file.length() ?? 0) > Backup.maxBytes) {
      throw const BackupException('This file is too big to be a backup.');
    }
    backup = await Backup.read(await file.readAsBytes());
    app = (await PackageInfo.fromPlatform()).version;
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
    return;
  }
  if (!context.mounted) return;
  // Not in the builder: it may run again when [ref]'s widget is gone.
  final signedIn = ref.read(settingsProvider).syncAccount != null;
  final choice = await showDialog<RestoreChoice>(
    context: context,
    builder: (_) => RestoreDialog(
      backup: backup,
      newer: isNewerVersion(backup.app, app),
      signedIn: signedIn,
    ),
  );
  if (choice == null || !context.mounted) return;
  // [context] may go with what's restored (the empty library's button).
  final root = Navigator.of(context, rootNavigator: true).context;

  final List<String> ignored;
  try {
    ignored = await restoreBackup(ref, backup, choice);
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not restore: $e')));
    return;
  }
  if (ignored.isEmpty || !root.mounted) {
    messenger.showSnackBar(const SnackBar(content: Text('Backup restored')));
    return;
  }
  await showDialog<void>(
    context: root,
    builder: (context) => AlertDialog(
      title: const Text('Backup restored'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("This version couldn't use a few things in it:"),
            const SizedBox(height: 8),
            for (final i in ignored.take(50)) Text('• $i'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// What to take from a backup.
class RestoreChoice {
  const RestoreChoice({
    this.podcasts = true,
    this.progress = true,
    this.queue = true,
    this.marks = true,
    this.settings = true,
    this.account = false,
    this.downloads = false,
  });
  final bool podcasts, progress, queue, marks, settings, account, downloads;
}

/// Restores [choice] from [backup] and lets the running app know. Returns what
/// was left out.
Future<List<String>> restoreBackup(
  WidgetRef ref,
  Backup backup,
  RestoreChoice choice,
) async {
  final db = ref.read(databaseProvider);
  final settings = ref.read(settingsProvider);
  final player = ref.read(playerServiceProvider);
  final subscriptions = ref.read(subscriptionsProvider);
  final downloads = ref.read(downloadServiceProvider);
  final sync = ref.read(syncServiceProvider);

  await backup.restoreLibrary(
    db,
    podcasts: choice.podcasts,
    progress: choice.progress,
    queue: choice.queue,
    marks: choice.marks,
    downloads: choice.downloads,
    playing: player.currentKey,
  );
  final ignored = [...backup.skipped];
  if (choice.settings) {
    ignored.addAll([
      for (final k in await settings.restoreBackup(backup.settings))
        'Setting "${k.length > 60 ? '${k.substring(0, 60)}…' : k}"',
    ]);
  }
  if (choice.podcasts) {
    for (final p in backup.podcasts) {
      if (p.oldestFirst) {
        await settings.setPodcastSort(p.podcast.feedUrl, EpisodeSort.oldest);
      }
    }
    final last = backup.player;
    if (choice.progress && last != null && player.current == null) {
      await settings.setLastEpisode(last);
      unawaited(player.restore());
    }
  }
  if (choice.account && backup.account != null) {
    await settings.setSyncAccount(backup.account);
  }

  // The rest of the app catches up.
  player.init();
  await player.reloadPrefs();
  unawaited(BackgroundRefresh.schedule(settings));
  subscriptions.start();
  // Also when feeds are only checked by hand: the new ones have never been.
  unawaited(subscriptions.refreshAll(ifOlderThan: const Duration(days: 9999)));
  sync.start();
  if (choice.podcasts && choice.downloads) {
    for (final r in await db.episodesByKeys(backup.downloaded)) {
      if (r.localPath != null) continue;
      unawaited(
        downloads
            .download(r.toEpisode(), wifiOnly: settings.wifiOnly)
            .catchError((Object _) {}),
      );
    }
  }
  return ignored;
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.account});

  /// The sync account's username (null: not signed in).
  final String? account;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  var _withAccount = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Back up'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Saves your podcasts, queue, listening progress, ad marks and '
                'settings to a file. Downloaded episodes are not in it.',
              ),
              const SizedBox(height: 12),
              const Text(
                'If you follow private or paid feeds, their addresses can '
                'contain your personal key. Only share the file with people '
                'you trust with that.',
              ),
              if (widget.account != null) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Include my sync account'),
                  subtitle: const Text('Server, username and password'),
                  value: _withAccount,
                  onChanged: (v) => setState(() => _withAccount = v ?? false),
                ),
                if (_withAccount)
                  Text(
                    'The password is not encrypted in the file. Anyone who '
                    'has the file can use your account.',
                    style: TextStyle(color: scheme.error),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_withAccount),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// What's in a backup, and what to take from it. Pops a [RestoreChoice].
class RestoreDialog extends StatefulWidget {
  const RestoreDialog({
    required this.backup,
    required this.newer,
    required this.signedIn,
    super.key,
  });
  final Backup backup;

  /// It's from a newer version of the app than this.
  final bool newer;

  /// There's a sync account here already.
  final bool signedIn;

  @override
  State<RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<RestoreDialog> {
  Backup get _b => widget.backup;
  late var _podcasts = _b.podcasts.isNotEmpty;
  var _progress = true;
  var _queue = true;
  late var _marks = _b.marks.isNotEmpty;
  late var _settings = _b.settings.isNotEmpty;
  late var _account = _b.account != null && !widget.signedIn;
  var _downloads = false;

  static String _n(int n, String one, [String? many]) =>
      '$n ${n == 1 ? one : many ?? '${one}s'}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = _b;
    final l = MaterialLocalizations.of(context);
    Widget tile(
      String title,
      String subtitle,
      bool value,
      ValueChanged<bool> set, {
      bool enabled = true,
      bool indent = false,
    }) => CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.only(left: indent ? 24 : 0),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(title),
      subtitle: Text(subtitle),
      value: value && enabled,
      onChanged: enabled ? (v) => setState(() => set(v ?? false)) : null,
    );
    return AlertDialog(
      title: const Text('Restore a backup'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (b.created case final d?) 'From ${l.formatShortDate(d)}',
                  if (b.app.isNotEmpty) 'Podfree ${b.app}',
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              if (widget.newer) ...[
                const SizedBox(height: 8),
                Text(
                  'It was made by a newer version. What this one doesn\'t '
                  'know is left out.',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: 8),
              const Text('It is added to what you have. Nothing is removed.'),
              const SizedBox(height: 8),
              if (b.podcasts.isNotEmpty) ...[
                tile(
                  'Podcasts',
                  '${_n(b.podcasts.length, 'podcast')}, with their own '
                      'settings',
                  _podcasts,
                  (v) => _podcasts = v,
                ),
                tile(
                  'Listening progress',
                  'What\'s played, started and new',
                  _progress,
                  (v) => _progress = v,
                  enabled: _podcasts,
                  indent: true,
                ),
                if (b.queue.isNotEmpty)
                  tile(
                    'Queue',
                    _n(b.queue.length, 'episode'),
                    _queue,
                    (v) => _queue = v,
                    enabled: _podcasts,
                    indent: true,
                  ),
                if (b.downloaded.isNotEmpty)
                  tile(
                    'Download episodes again',
                    '${_n(b.downloaded.length, 'episode')} '
                        '${b.downloaded.length == 1 ? 'was' : 'were'} '
                        'downloaded',
                    _downloads,
                    (v) => _downloads = v,
                    enabled: _podcasts,
                    indent: true,
                  ),
              ],
              if (b.marks.isNotEmpty)
                tile(
                  'Ad marks',
                  _n(b.marks.length, 'mark'),
                  _marks,
                  (v) => _marks = v,
                ),
              if (b.settings.isNotEmpty)
                tile(
                  'App settings',
                  'Replaces the current ones',
                  _settings,
                  (v) => _settings = v,
                ),
              if (b.account case final a?)
                tile(
                  'Sync account',
                  '${a.username} on ${a.server}'
                      '${widget.signedIn ? ', instead of the current one' : ''}',
                  _account,
                  (v) => _account = v,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _podcasts || _marks || _settings || _account
              ? () => Navigator.of(context).pop(
                  RestoreChoice(
                    podcasts: _podcasts,
                    progress: _podcasts && _progress,
                    queue: _podcasts && _queue,
                    marks: _marks,
                    settings: _settings,
                    account: _account,
                    downloads: _podcasts && _downloads,
                  ),
                )
              : null,
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
