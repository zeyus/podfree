import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/marks_export.dart';
import '../state/providers.dart';
import '../state/subscriptions.dart';

/// Picks an OPML file and follows its podcasts, with progress and a summary.
Future<void> importOpmlFlow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context, rootNavigator: true);
  // Mobile pickers don't know the .opml extension: let any file through there.
  final desktop =
      kIsWeb || Platform.isLinux || Platform.isWindows || Platform.isMacOS;
  final files = await FilePicker.pickFiles(
    dialogTitle: 'Import podcasts (OPML)',
    type: desktop ? FileType.custom : FileType.any,
    allowedExtensions: desktop ? const ['opml', 'xml', 'txt'] : null,
  );
  if (files.isEmpty) return;
  final String text;
  try {
    text = utf8.decode(await files.single.readAsBytes(), allowMalformed: true);
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not read it: $e')));
    return;
  }
  if (!context.mounted) return;

  final progress = ValueNotifier<(int, int)>((0, 0));
  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: const Text('Importing podcasts'),
      content: ValueListenableBuilder<(int, int)>(
        valueListenable: progress,
        builder: (_, p, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: p.$2 == 0 ? null : p.$1 / p.$2),
            const SizedBox(height: 12),
            Text(p.$2 == 0 ? 'Reading the file…' : '${p.$1} of ${p.$2}'),
          ],
        ),
      ),
    ),
  );
  ImportResult? result;
  Object? error;
  try {
    result = await ref
        .read(subscriptionsProvider)
        .importOpml(text, onProgress: (d, t) => progress.value = (d, t));
  } on FormatException catch (e) {
    error = e.message;
  } finally {
    nav.pop();
    await dialog;
    progress.dispose();
  }
  if (!context.mounted) return;
  if (error != null || result == null) {
    messenger.showSnackBar(SnackBar(content: Text('$error')));
    return;
  }
  final r = result;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Import done'),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              '${r.found} podcasts in the file: ${r.added} added, '
              '${r.found - r.added - r.failed.length} already followed'
              '${r.failed.isEmpty ? '' : ', ${r.failed.length} failed'}.',
            ),
            if (r.failed.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final (f, e) in r.failed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.error_outline),
                  title: Text(f.title ?? f.url),
                  subtitle: Text('$e', maxLines: 2),
                ),
            ],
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

/// Saves the followed podcasts as an OPML file.
Future<void> exportOpmlFlow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final opml = await ref.read(subscriptionsProvider).exportOpml();
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export podcasts (OPML)',
      fileName: 'podfree-subscriptions.opml',
      bytes: utf8.encode(opml),
      mimeType: 'text/x-opml',
    );
    if (saved != null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Podcasts exported')),
      );
    }
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
  }
}

/// Saves the listener's ad marks as a JSON file, for training.
Future<void> exportMarksFlow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final json = await exportMarksJson(
    ref.read(databaseProvider),
    appModel: ref.read(analysisServiceProvider).modelId,
  );
  final day = DateTime.now().toIso8601String().substring(0, 10);
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export ad marks',
      fileName: 'podfree-ad-marks-$day.json',
      bytes: utf8.encode(json),
      mimeType: 'application/json',
    );
    if (saved != null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Ad marks exported')),
      );
    }
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
  }
}
