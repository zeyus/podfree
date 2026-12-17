import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../platform/local_files.dart';
import '../state/providers.dart';
import 'widgets.dart';

/// Whether menus offer the information sheets (Settings → Show advanced options).
bool showAdvanced(WidgetRef ref) => ref.read(settingsProvider).showAdvanced;

/// One copyable fact.
typedef InfoItem = (String label, String value);

/// Technical details of an episode: addresses, ids, the file, ad detection.
Future<void> showEpisodeInfo(
  BuildContext context,
  WidgetRef ref,
  EpisodeRow e,
) {
  final db = ref.read(databaseProvider);
  final analysis = ref.read(analysisServiceProvider);
  Future<List<(String, List<InfoItem>)>> load() async {
    final row = await db.episode(e.feedUrl, e.guid) ?? e;
    final podcast = await db.podcast(row.feedUrl);
    final segments = await db.segmentsFor(row.feedUrl, row.guid);
    final path = row.localPath;
    final file = path == null ? null : await describeFile(path);
    return [
      (
        'Episode',
        [
          ('Title', row.title),
          ('Podcast', podcast?.title ?? ''),
          ('Feed URL', row.feedUrl),
          ('GUID', row.guid),
          ('Audio URL', row.audioUrl),
          if (row.published case final p?)
            ('Published', p.toLocal().toIso8601String()),
          if (row.durationMs case final d?)
            ('Duration (feed)', formatDuration(Duration(milliseconds: d))),
          if (row.artworkUrl case final a?) ('Artwork URL', a),
          if (row.chaptersUrl case final c?) ('Chapters URL', c),
          (
            'Position',
            '${formatDuration(Duration(milliseconds: row.positionMs))}'
                '${row.played ? ' (played)' : ''}${row.isNew ? ' (new)' : ''}',
          ),
        ],
      ),
      ('Download', [('File', path ?? 'Not downloaded'), ...?file]),
      (
        'Ad detection',
        [
          ('Status', analysis.stateOf(row).name),
          if (row.analyzedModel case final m?) ('Model', m),
          if (row.analysisError case final err?) ('Error', err),
          if (row.loudness case final l?)
            ('Loudness', '${l.toStringAsFixed(1)} LUFS'),
          for (final s in segments)
            (
              '${s.source.name} · ${s.category.label}',
              '${formatDuration(s.start)}–${formatDuration(s.end)} '
                  '(${s.length.inSeconds} s)',
            ),
        ],
      ),
    ];
  }

  return _show(context, 'Episode information', load());
}

/// Technical details of a podcast: its feed, artwork, when it was refreshed.
Future<void> showPodcastInfo(
  BuildContext context,
  WidgetRef ref,
  String feedUrl,
) {
  final db = ref.read(databaseProvider);
  Future<List<(String, List<InfoItem>)>> load() async {
    final p = await db.podcastRow(feedUrl);
    final (episodes, downloaded) = await db.episodeCounts(feedUrl);
    return [
      (
        'Podcast',
        [
          ('Title', p?.title ?? ''),
          if (p != null && p.author.isNotEmpty) ('Author', p.author),
          ('Feed URL', feedUrl),
          if (p?.artworkUrl case final a?) ('Artwork URL', a),
          if (p != null)
            ('Followed since', p.subscribedAt.toLocal().toIso8601String()),
          if (p?.refreshedAt case final r?)
            ('Last refreshed', r.toLocal().toIso8601String()),
          ('Episodes', '$episodes ($downloaded downloaded)'),
        ],
      ),
    ];
  }

  return _show(context, 'Podcast information', load());
}

/// Size and container of a downloaded file, from its first bytes (what the
/// server sent, whatever the file name says).
Future<List<InfoItem>> describeFile(String path) async {
  try {
    final size = await localFileSize(path);
    final head = await readLocalFile(path, 0, 16);
    return [
      ('Size', '${formatBytes(size)} ($size bytes)'),
      ('Format', sniffFormat(head)),
    ];
  } on FileSystemException catch (e) {
    return [('File error', e.message)];
  }
}

/// The container a file starts with. For MP3, also the size of a leading ID3
/// tag (cover art lives there and can be megabytes).
String sniffFormat(List<int> h) {
  bool at(int i, String s) =>
      h.length >= i + s.length &&
      String.fromCharCodes(h.sublist(i, i + s.length)) == s;
  if (at(0, 'ID3') && h.length >= 10) {
    final size =
        (h[6] & 0x7f) << 21 |
        (h[7] & 0x7f) << 14 |
        (h[8] & 0x7f) << 7 |
        (h[9] & 0x7f);
    return 'ID3v2.${h[3]} tag (${formatBytes(size + 10)}), then audio '
        '(usually MP3)';
  }
  if (h.length >= 2 && h[0] == 0xff && h[1] & 0xe0 == 0xe0) {
    return (h[1] & 0x06) == 0 ? 'AAC (ADTS)' : 'MPEG audio (MP3)';
  }
  if (at(4, 'ftyp') && h.length >= 12) {
    return 'MP4/M4A (${String.fromCharCodes(h.sublist(8, 12))})';
  }
  if (at(0, 'OggS')) return 'Ogg (Opus or Vorbis)';
  if (at(0, 'fLaC')) return 'FLAC';
  if (at(0, 'RIFF')) return 'WAV';
  if (h.length >= 4 &&
      h[0] == 0x1a &&
      h[1] == 0x45 &&
      h[2] == 0xdf &&
      h[3] == 0xa3) {
    return 'Matroska/WebM';
  }
  if (at(0, '<')) return 'Text/HTML (not audio)';
  return 'Unknown (${h.take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')})';
}

Future<void> _show(
  BuildContext context,
  String title,
  Future<List<(String, List<InfoItem>)>> sections,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.7,
    maxChildSize: 0.95,
    builder: (context, scroll) => FutureBuilder(
      future: sections,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Could not load it: ${snap.error}'));
        }
        final data = snap.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = [
          for (final (heading, items) in data) ...[
            '# $heading',
            for (final (l, v) in items) '$l: $v',
          ],
        ].join('\n');
        return ListView(
          controller: scroll,
          children: [
            ListTile(
              title: Text(title, style: Theme.of(context).textTheme.titleLarge),
              trailing: _CopyButton(text: all, tooltip: 'Copy all'),
            ),
            for (final (heading, items) in data) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  heading,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: Theme.of(context).colorScheme.primary),
                ),
              ),
              for (final (label, value) in items)
                ListTile(
                  dense: true,
                  title: Text(label),
                  subtitle: SelectableText(value),
                  trailing: value.isEmpty
                      ? null
                      : _CopyButton(text: value, tooltip: 'Copy $label'),
                ),
            ],
            const SizedBox(height: 24),
          ],
        );
      },
    ),
  ),
);

/// Copies [text]; shows a tick for a moment (a snack bar would be hidden
/// behind the sheet).
class _CopyButton extends StatefulWidget {
  const _CopyButton({required this.text, required this.tooltip});
  final String text;
  final String tooltip;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: _copied ? 'Copied' : widget.tooltip,
    icon: Icon(_copied ? Icons.check : Icons.copy_outlined),
    onPressed: _copy,
  );
}
