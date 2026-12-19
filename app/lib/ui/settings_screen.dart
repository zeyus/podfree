import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../background/background_refresh.dart';
import '../data/artwork_cache.dart';
import '../data/podcast_search.dart' show PodcastIndexKey;
import '../domain/appearance.dart';
import '../domain/duck_behavior.dart';
import '../domain/models.dart';
import '../domain/podcast_prefs.dart';
import '../domain/search_directory.dart';
import '../domain/tracker_links.dart';
import '../settings/app_settings.dart';
import '../state/providers.dart';
import 'about_screen.dart';
import 'activity_sheet.dart';
import 'backup_flows.dart';
import 'controls_screen.dart';
import 'detector_tile.dart';
import 'opml_flows.dart';
import 'sync_screen.dart';
import 'tabs_screen.dart';
import 'update_ui.dart';
import 'widgets.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final service = ref.read(playerServiceProvider);
    final settings = ref.read(settingsProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: const [ActivityButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          const UpdateTile(),
          const _Section('Appearance'),
          _ChoiceTile<ThemeMode>(
            icon: Icons.brightness_6_outlined,
            title: 'Theme',
            value: settings.appearance.value.mode,
            options: ThemeMode.values,
            label: themeModeLabel,
            onChanged: settings.setThemeMode,
          ),
          _AccentPicker(settings: settings),
          ListTile(
            leading: const Icon(Icons.tab_outlined),
            title: const Text('Tabs'),
            subtitle: const Text('Show/hide or reorder tabs'),
            onTap: () => Navigator.of(context).push(TabsScreen.route()),
          ),
          const Divider(height: 32),
          const _Section('Skipping ads'),
          const DetectorTile(),
          for (final c in SegmentCategory.values)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: segmentColor(scheme, c),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        c.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<SkipMode>(
                    segments: const [
                      ButtonSegment(
                        value: SkipMode.auto,
                        label: Text('Skip'),
                        icon: Icon(Icons.fast_forward),
                      ),
                      ButtonSegment(
                        value: SkipMode.manual,
                        label: Text('Ask'),
                        icon: Icon(Icons.touch_app_outlined),
                      ),
                      ButtonSegment(
                        value: SkipMode.off,
                        label: Text('Play'),
                        icon: Icon(Icons.play_arrow_outlined),
                      ),
                    ],
                    selected: {settings.skipMode(c)},
                    onSelectionChanged: (s) async {
                      await service.setSkipMode(c, s.single);
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          const _MarksTile(),
          const Divider(height: 32),
          const _Section('Playback'),
          SwitchListTile(
            title: const Text('Play the next queued episode'),
            subtitle: const Text('When an episode ends'),
            value: settings.autoPlayNext,
            onChanged: (v) async {
              await settings.setAutoPlayNext(v);
              setState(() {});
            },
          ),
          _StepTile(
            title: 'Skip back',
            icon: Icons.replay,
            value: settings.skipBack,
            options: const [5, 10, 15, 20, 30, 45, 60],
            onChanged: (d) => service.setSkipIntervals(back: d),
          ),
          _StepTile(
            title: 'Skip forward',
            icon: Icons.forward_30,
            value: settings.skipForward,
            options: const [10, 15, 20, 30, 45, 60, 90, 120],
            onChanged: (d) => service.setSkipIntervals(forward: d),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.graphic_eq),
            title: const Text('Even out volume'),
            subtitle: const Text(
              'Attempt to make different podcasts play at a similar level. '
              'Can be overridden per podcast',
            ),
            value: settings.normalizeVolume,
            onChanged: (v) async {
              await settings.setNormalizeVolume(v);
              await service.reloadPrefs();
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.directions_outlined),
            title: const Text('During notifications or directions'),
            subtitle: const Text(
              'Calls and alarms always pause playback and continue afterwards',
            ),
            trailing: DropdownButton<DuckBehavior>(
              value: settings.duckBehavior,
              underline: const SizedBox.shrink(),
              items: [
                for (final b in DuckBehavior.values)
                  DropdownMenuItem(value: b, child: Text(b.label)),
              ],
              onChanged: (b) async {
                if (b == null) return;
                await settings.setDuckBehavior(b);
                setState(() {});
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Media controls'),
            subtitle: const Text('Buttons on the media controls'),
            onTap: () async {
              await Navigator.of(context).push(ControlsScreen.route());
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.done_all),
            title: const Text('Count as played when skipping with'),
            subtitle: const Text('Skipping to the next episode near its end'),
            trailing: DropdownButton<int>(
              value: (settings.almostDone * 100).round(),
              underline: const SizedBox.shrink(),
              items: [
                for (final p in const [0, 5, 10, 15, 20, 25])
                  DropdownMenuItem(
                    value: p,
                    child: Text(p == 0 ? 'Off' : '≤ $p% left'),
                  ),
              ],
              onChanged: (p) async {
                if (p == null) return;
                await settings.setAlmostDone(p / 100);
                setState(() {});
              },
            ),
          ),
          const Divider(height: 32),
          const _Section('Your podcasts'),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Import podcasts'),
            subtitle: const Text('From another app (OPML file)'),
            onTap: () => importOpmlFlow(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: const Text('Export podcasts'),
            subtitle: const Text('For another app (OPML file)'),
            onTap: () => exportOpmlFlow(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('Sync'),
            subtitle: Text(
              settings.syncAccount == null
                  ? 'With a gpodder.net-compatible server'
                  : 'On · ${settings.syncAccount!.username}',
            ),
            onTap: () async {
              await Navigator.of(context).push(SyncScreen.route());
              setState(() {});
            },
          ),
          _ChoiceTile<SearchDirectory>(
            icon: Icons.travel_explore,
            title: 'Podcast search',
            subtitle: 'Choose your preferred podcast directory',
            value: settings.searchDirectory,
            // Podcast Index too once chosen here, so its key can be added.
            options: SearchDirectory.usable(web: kIsWeb, hasIndexKey: true),
            label: (d) => '${d.label} · ${d.about}',
            onChanged: (d) async {
              await settings.setSearchDirectory(d);
              setState(() {});
              if (d == SearchDirectory.podcastIndex &&
                  settings.podcastIndexKey == null &&
                  context.mounted) {
                await _editIndexKey(context, settings);
                setState(() {});
              }
            },
          ),
          if (settings.searchDirectory == SearchDirectory.podcastIndex &&
              !kIsWeb)
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('Your Podcast Index key'),
              subtitle: Text(
                settings.podcastIndexKey == null
                    ? 'Needed to search with Podcast Index'
                    : 'Added · not in backups',
              ),
              onTap: () async {
                await _editIndexKey(context, settings);
                setState(() {});
              },
            ),
          const Divider(height: 32),
          const _Section('Backup'),
          ListTile(
            leading: const Icon(Icons.save_alt),
            title: const Text('Back up'),
            subtitle: const Text('Podcasts, queue, progress and settings.'),
            onTap: () => exportBackupFlow(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore),
            title: const Text('Restore a backup'),
            subtitle: const Text('From this or another device'),
            onTap: () async {
              await importBackupFlow(context, ref);
              if (mounted) setState(() {});
            },
          ),
          const Divider(height: 32),
          const _Section('Storage'),
          const _Storage(),
          const Divider(height: 32),
          const _Section('Lists'),
          _SwipeTile(
            title: 'Swipe right',
            icon: Icons.swipe_right_outlined,
            value: settings.swipeRight,
            onChanged: settings.setSwipeRight,
          ),
          _SwipeTile(
            title: 'Swipe left',
            icon: Icons.swipe_left_outlined,
            value: settings.swipeLeft,
            onChanged: settings.setSwipeLeft,
          ),
          ValueListenableBuilder(
            valueListenable: settings.queueArtwork,
            builder: (_, on, _) => SwitchListTile(
              secondary: const Icon(Icons.image_outlined),
              title: const Text('Artwork in the queue'),
              value: on,
              onChanged: settings.setQueueArtwork,
            ),
          ),
          const ListTile(
            leading: Icon(Icons.checklist),
            title: Text('Select several episodes'),
            subtitle: Text('Long-press an episode in any list'),
          ),
          const Divider(height: 32),
          const _Section('New episodes and downloads'),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Defaults for every podcast. Can be overridden per podcast.',
            ),
          ),
          _ChoiceTile<NewEpisodeAction>(
            icon: Icons.inbox_outlined,
            title: 'New episodes',
            value: settings.newEpisodes,
            options: NewEpisodeAction.values,
            label: (a) => a.label,
            onChanged: settings.setNewEpisodes,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.download_for_offline_outlined),
            title: const Text('Download new episodes automatically'),
            value: settings.autoDownload,
            onChanged: (v) async {
              await settings.setAutoDownload(v);
              setState(() {});
            },
          ),
          _ChoiceTile<int>(
            icon: Icons.filter_3_outlined,
            title: 'Keep downloaded',
            subtitle: 'Unplayed episodes per podcast are kept',
            value: settings.keepDownloads,
            options: const [1, 2, 3, 5, 10, 20],
            label: (n) => n == 1 ? '1 episode' : '$n episodes',
            onChanged: settings.setKeepDownloads,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.playlist_add),
            title: const Text('Add downloads to the queue'),
            subtitle: const Text(
              'Downloaded episodes are added at the end of the queue',
            ),
            value: settings.queueDownloads,
            onChanged: (v) async {
              await settings.setQueueDownloads(v);
              setState(() {});
            },
          ),
          _ChoiceTile<int>(
            icon: Icons.dns_outlined,
            title: 'Simultaneous downloads per server',
            subtitle: 'Reducing this might help if downloads seem to get stuck',
            value: settings.downloadsPerServer,
            options: const [1, 2, 3, 4],
            label: (n) => '$n',
            onChanged: settings.setDownloadsPerServer,
          ),
          _ChoiceTile<TrackerLinks>(
            icon: Icons.alt_route,
            title: 'Tracking links',
            subtitle:
                'Many episode links go through services that count '
                "listeners before reaching the podcast's host. Going "
                'straight to the host helps if an ad-blocker prevents access '
                'to those services. The host still counts your download, '
                "but those services don't, and shows use their numbers for "
                'rankings and advertising.',
            value: settings.trackerLinks,
            options: TrackerLinks.values,
            label: (t) => t.label,
            onChanged: settings.setTrackerLinks,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.wifi),
            title: const Text('Automatic downloads on Wi-Fi only'),
            value: settings.wifiOnly,
            onChanged: (v) async {
              await settings.setWifiOnly(v);
              setState(() {});
            },
          ),
          _ChoiceTile<int>(
            icon: Icons.refresh,
            title: 'Check for new episodes',
            subtitle: 'On startup and in the background, if enabled.',
            value: settings.refreshInterval.inMinutes,
            options: const [0, 15, 30, 60, 180, 360, 720],
            label: (m) => switch (m) {
              0 => 'Only when I pull to refresh',
              < 60 => 'Every $m minutes',
              60 => 'Every hour',
              _ => 'Every ${m ~/ 60} hours',
            },
            onChanged: (m) async {
              await settings.setRefreshInterval(Duration(minutes: m));
              ref.read(subscriptionsProvider).start();
              ref.read(syncServiceProvider).start();
              await BackgroundRefresh.schedule(settings);
              setState(() {});
            },
          ),
          if (BackgroundRefresh.supported)
            SwitchListTile(
              secondary: const Icon(Icons.nights_stay_outlined),
              title: const Text('Download in the background'),
              subtitle: const Text(
                'Checks and auto-downloads in the background',
              ),
              value: settings.refreshInBackground,
              onChanged: settings.refreshInterval == Duration.zero
                  ? null
                  : (v) async {
                      await settings.setRefreshInBackground(v);
                      await BackgroundRefresh.schedule(settings);
                      setState(() {});
                    },
            ),
          SwitchListTile(
            secondary: const Icon(Icons.delete_sweep_outlined),
            title: const Text('Delete played episodes'),
            subtitle: const Text(
              'Frees up space when episodes are finished or marked as played',
            ),
            value: settings.deletePlayed,
            onChanged: (v) async {
              await settings.setDeletePlayed(v);
              setState(() {});
            },
          ),
          const Divider(height: 32),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Ad detection'),
            subtitle: Text(
              'Ads are detected on-device using a trained model. '
              'It does not require any network connection',
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.developer_mode_outlined),
            title: const Text('Show advanced options'),
            subtitle: const Text(
              'Extra episode and podcast information. Feed and '
              'file addresses, ids, ad detection details',
            ),
            value: settings.showAdvanced,
            onChanged: (v) async {
              await settings.setShowAdvanced(v);
              setState(() {});
            },
          ),
          const UpdateSettings(),
          ListTile(
            leading: const AppIcon(size: 24),
            title: const Text('About podfree'),
            subtitle: Text(
              [
                ?ref.watch(appVersionProvider).value,
                'license, open-source licenses',
              ].join(' · '),
            ),
            onTap: () => Navigator.of(context).push(AboutScreen.route()),
          ),
        ],
      ),
    );
  }
}

/// The listener's ad marks: how many, and export for training.
class _MarksTile extends ConsumerStatefulWidget {
  const _MarksTile();

  @override
  ConsumerState<_MarksTile> createState() => _MarksTileState();
}

class _MarksTileState extends ConsumerState<_MarksTile> {
  late final Stream<(int, int)> _count = ref
      .read(databaseProvider)
      .watchMarkCount();

  @override
  Widget build(BuildContext context) => StreamBuilder<(int, int)>(
    stream: _count,
    builder: (context, snap) {
      final (marks, episodes) = snap.data ?? (0, 0);
      return ListTile(
        leading: const Icon(Icons.flag_outlined),
        title: const Text('Your ad marks'),
        subtitle: Text(
          marks == 0
              ? 'None yet. In the player, tap the line about ads to mark one '
                    'as not an ad, adjust the ad times, or mark a missed ad.'
              : '$marks mark${marks == 1 ? '' : 's'} in $episodes '
                    'episode${episodes == 1 ? '' : 's'}. Export them to help '
                    'train ad detection.',
        ),
        trailing: marks == 0 ? null : const Icon(Icons.file_upload_outlined),
        onTap: marks == 0 ? null : () => exportMarksFlow(context, ref),
      );
    },
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

/// A row with a choice of whole-second steps.
class _StepTile extends StatefulWidget {
  const _StepTile({
    required this.title,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String title;
  final IconData icon;
  final Duration value;
  final List<int> options;
  final Future<void> Function(Duration) onChanged;

  @override
  State<_StepTile> createState() => _StepTileState();
}

class _StepTileState extends State<_StepTile> {
  late var _value = widget.value.inSeconds;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(widget.icon),
    title: Text(widget.title),
    trailing: DropdownButton<int>(
      value: widget.options.contains(_value) ? _value : null,
      underline: const SizedBox.shrink(),
      items: [
        for (final s in widget.options)
          DropdownMenuItem(value: s, child: Text('$s s')),
      ],
      onChanged: (s) {
        if (s == null) return;
        setState(() => _value = s);
        widget.onChanged(Duration(seconds: s));
      },
    ),
  );
}

class _SwipeTile extends StatefulWidget {
  const _SwipeTile({
    required this.title,
    required this.icon,
    required this.value,
    required this.onChanged,
  });
  final String title;
  final IconData icon;
  final SwipeAction value;
  final Future<void> Function(SwipeAction) onChanged;

  @override
  State<_SwipeTile> createState() => _SwipeTileState();
}

class _SwipeTileState extends State<_SwipeTile> {
  late var _value = widget.value;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(widget.icon),
    title: Text(widget.title),
    subtitle: Text(_value.label),
    onTap: () async {
      final picked = await showDialog<SwipeAction>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(widget.title),
          children: [
            RadioGroup<SwipeAction>(
              groupValue: _value,
              onChanged: (v) => Navigator.of(context).pop(v),
              child: Column(
                children: [
                  for (final a in SwipeAction.values)
                    RadioListTile<SwipeAction>(value: a, title: Text(a.label)),
                ],
              ),
            ),
          ],
        ),
      );
      if (picked == null) return;
      setState(() => _value = picked);
      await widget.onChanged(picked);
    },
  );
}

/// A setting with a few choices, picked in a dialog.
/// The highlight colour: ready-made swatches, or any hue.
class _AccentPicker extends StatelessWidget {
  const _AccentPicker({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Appearance>(
    valueListenable: settings.appearance,
    builder: (context, look, _) {
      final current = look.accent.toARGB32();
      final named = Appearance.accents
          .where((a) => a.$2.toARGB32() == current)
          .firstOrNull;
      return ListTile(
        leading: const Icon(Icons.palette_outlined),
        title: const Text('Highlight colour'),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (name, color) in Appearance.accents)
                _Swatch(
                  color: color,
                  name: name,
                  selected: color.toARGB32() == current,
                  onTap: () => settings.setAccent(color),
                ),
              _Swatch(
                color: named == null ? look.accent : null,
                name: 'Custom colour',
                selected: named == null,
                onTap: () async {
                  final c = await showDialog<Color>(
                    context: context,
                    builder: (_) => _HueDialog(initial: look.accent),
                  );
                  if (c != null) await settings.setAccent(c);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  /// `null`: the rainbow "custom" swatch.
  final Color? color;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  static const _rainbow = SweepGradient(
    colors: [
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
      Color(0xFFFF0000),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: name,
      child: Tooltip(
        message: name,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              gradient: color == null ? _rainbow : null,
              border: Border.all(
                color: selected ? scheme.onSurface : scheme.outlineVariant,
                width: selected ? 3 : 1,
              ),
            ),
            child: selected
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: color == null
                        ? Colors.white
                        : ThemeData.estimateBrightnessForColor(color!) ==
                              Brightness.dark
                        ? Colors.white
                        : Colors.black,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Any colour, by hue (kept vivid: the theme derives the rest from it).
class _HueDialog extends StatefulWidget {
  const _HueDialog({required this.initial});
  final Color initial;

  @override
  State<_HueDialog> createState() => _HueDialogState();
}

class _HueDialogState extends State<_HueDialog> {
  late double _hue = HSVColor.fromColor(widget.initial).hue;

  Color get _color => HSVColor.fromAHSV(1, _hue, 1, 0.95).toColor();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Custom colour'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 56,
          decoration: BoxDecoration(
            color: _color,
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        const SizedBox(height: 16),
        Slider(
          value: _hue,
          max: 359,
          activeColor: _color,
          label: 'Hue',
          onChanged: (v) => setState(() => _hue = v),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_color),
        child: const Text('Use'),
      ),
    ],
  );
}

/// Asks for a Podcast Index key and secret; empty fields remove them.
Future<void> _editIndexKey(BuildContext context, AppSettings settings) async {
  final k = await showDialog<PodcastIndexKey>(
    context: context,
    builder: (_) => _IndexKeyDialog(settings.podcastIndexKey),
  );
  if (k == null) return; // cancelled
  await settings.setPodcastIndexKey(
    k.key.trim().isEmpty || k.secret.trim().isEmpty ? null : k,
  );
}

class _IndexKeyDialog extends StatefulWidget {
  const _IndexKeyDialog(this.old);
  final PodcastIndexKey? old;

  @override
  State<_IndexKeyDialog> createState() => _IndexKeyDialogState();
}

class _IndexKeyDialogState extends State<_IndexKeyDialog> {
  late final _key = TextEditingController(text: widget.old?.key);
  late final _secret = TextEditingController(text: widget.old?.secret);

  @override
  void dispose() {
    _key.dispose();
    _secret.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Podcast Index key'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Get a free key and secret at api.podcastindex.org. They stay on '
          'this device, and are not put in backups.',
        ),
        TextField(
          controller: _key,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'API key'),
        ),
        TextField(
          controller: _secret,
          autocorrect: false,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'API secret'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.of(context).pop((key: _key.text, secret: _secret.text)),
        child: const Text('Save'),
      ),
    ],
  );
}

class _ChoiceTile<T extends Object> extends StatefulWidget {
  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
    this.subtitle,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final T value;
  final List<T> options;
  final String Function(T) label;
  final Future<void> Function(T) onChanged;

  @override
  State<_ChoiceTile<T>> createState() => _ChoiceTileState<T>();
}

class _ChoiceTileState<T extends Object> extends State<_ChoiceTile<T>> {
  late T _value = widget.value;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(widget.icon),
    title: Text(widget.title),
    subtitle: Text(widget.label(_value)),
    onTap: () async {
      final picked = await showDialog<T>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(widget.title),
          children: [
            if (widget.subtitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(widget.subtitle!),
              ),
            RadioGroup<T>(
              groupValue: _value,
              onChanged: (v) => Navigator.of(context).pop(v),
              child: Column(
                children: [
                  for (final o in widget.options)
                    RadioListTile<T>(value: o, title: Text(widget.label(o))),
                ],
              ),
            ),
          ],
        ),
      );
      if (picked == null) return;
      setState(() => _value = picked);
      await widget.onChanged(picked);
    },
  );
}

/// What the app keeps on the device: downloads and cached artwork.
class _Storage extends ConsumerStatefulWidget {
  const _Storage();

  @override
  ConsumerState<_Storage> createState() => _StorageState();
}

class _StorageState extends ConsumerState<_Storage> {
  late Future<(int, int)> _downloads = _measureDownloads();
  late Future<int> _artwork = _measureArtwork();

  Future<(int, int)> _measureDownloads() async {
    final items = await ref.read(databaseProvider).downloaded();
    final bytes = await fileBytes([for (final i in items) ?i.row.localPath]);
    return (items.length, bytes);
  }

  Future<int> _measureArtwork() async =>
      await ArtworkCache.instance?.sizeBytes() ?? 0;

  @override
  Widget build(BuildContext context) {
    final cache = ArtworkCache.instance;
    return Column(
      children: [
        FutureBuilder(
          future: _downloads,
          builder: (context, s) => ListTile(
            leading: const Icon(Icons.download_done_outlined),
            title: const Text('Downloads'),
            subtitle: Text(switch (s.data) {
              null => 'Measuring…',
              (final n, final b) =>
                '${n == 1 ? '1 episode' : '$n episodes'} · ${formatBytes(b)}'
                    ' · manage in the Downloads tab',
            }),
          ),
        ),
        if (cache != null)
          FutureBuilder(
            future: _artwork,
            builder: (context, s) => ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('Artwork cache'),
              subtitle: Text(
                s.data == null
                    ? 'Measuring…'
                    : '${formatBytes(s.data!)} · allows artwork '
                          'to be displayed offline and faster · max '
                          '${formatBytes(cache.maxBytes)}',
              ),
              trailing: TextButton(
                onPressed: () async {
                  await cache.clear();
                  PaintingBinding.instance.imageCache.clear();
                  setState(() => _artwork = _measureArtwork());
                },
                child: const Text('Clear'),
              ),
            ),
          ),
      ],
    );
  }

  @override
  void didUpdateWidget(_Storage old) {
    super.didUpdateWidget(old);
    _downloads = _measureDownloads();
  }
}
