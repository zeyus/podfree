import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import '../domain/podcast_prefs.dart';
import '../state/providers.dart';

/// Turns "Just follow" on or off for a podcast. Turning it on also clears the
/// podcast's episodes out of New.
Future<void> setJustFollow(WidgetRef ref, String feedUrl, bool on) async {
  final db = ref.read(databaseProvider);
  final prefs = await db.prefs(feedUrl);
  await db.setPrefs(
    feedUrl,
    prefs.withJustFollow(on, ref.read(settingsProvider)),
  );
  if (on) await db.clearNew(feedUrl);
}

/// One podcast's settings. Each starts as "Default", which follows the app-wide
/// setting (shown in brackets); picking a value overrides it for this podcast.
class PodcastSettingsScreen extends ConsumerWidget {
  const PodcastSettingsScreen({required this.feedUrl, super.key});

  final String feedUrl;

  static Route<void> route(String feedUrl) => MaterialPageRoute(
    builder: (_) => PodcastSettingsScreen(feedUrl: feedUrl),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final podcast = ref.watch(podcastProvider(feedUrl)).value;
    final prefs = ref.watch(podcastPrefsProvider(feedUrl)).value;
    final defaults = ref.read(settingsProvider);
    final t = Theme.of(context).textTheme;
    Future<void> save(PodcastPrefs p) async {
      await ref.read(databaseProvider).setPrefs(feedUrl, p);
      // The player follows at once if this podcast is playing.
      await ref.read(playerServiceProvider).reloadPrefs();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(podcast?.title ?? 'Podcast settings'),
        actions: [
          if (prefs != null && !prefs.isEmpty)
            TextButton(
              onPressed: () => save(PodcastPrefs.none),
              child: const Text('Reset all'),
            ),
        ],
      ),
      body: prefs == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_paused_outlined),
                  title: const Text('Just follow'),
                  subtitle: const Text(
                    'New episodes only show up here, not in New, the queue '
                    'or downloads',
                  ),
                  value: EffectivePrefs(defaults, prefs).justFollow,
                  onChanged: (v) => setJustFollow(ref, feedUrl, v),
                ),
                const _Header('New episodes'),
                OverrideTile<NewEpisodeAction>(
                  icon: Icons.inbox_outlined,
                  title: 'New episodes',
                  value: prefs.newEpisodes,
                  fallback: defaults.newEpisodes,
                  options: NewEpisodeAction.values,
                  label: (a) => a.label,
                  onChanged: (v) => save(prefs.copyWith(newEpisodes: () => v)),
                ),
                OverrideTile<bool>(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Download automatically',
                  value: prefs.autoDownload,
                  fallback: defaults.autoDownload,
                  options: const [true, false],
                  label: (v) => v ? 'On' : 'Off',
                  onChanged: (v) => save(prefs.copyWith(autoDownload: () => v)),
                ),
                OverrideTile<int>(
                  icon: Icons.filter_3_outlined,
                  title: 'Keep downloaded',
                  subtitle: 'Unplayed episodes auto-download keeps ready',
                  value: prefs.keepDownloads,
                  fallback: defaults.keepDownloads,
                  options: const [1, 2, 3, 5, 10, 20],
                  label: (n) => n == 1 ? '1 episode' : '$n episodes',
                  onChanged: (v) =>
                      save(prefs.copyWith(keepDownloads: () => v)),
                ),
                const _Header('Playback'),
                OverrideTile<double>(
                  icon: Icons.speed,
                  title: 'Speed',
                  value: prefs.speed,
                  fallback: defaults.speed,
                  options: const [0.8, 1.0, 1.1, 1.2, 1.3, 1.5, 1.8, 2.0],
                  label: formatSpeed,
                  onChanged: (v) => save(prefs.copyWith(speed: () => v)),
                ),
                OverrideTile<bool>(
                  icon: Icons.graphic_eq,
                  title: 'Even out volume',
                  value: prefs.normalizeVolume,
                  fallback: defaults.normalizeVolume,
                  options: const [true, false],
                  label: (v) => v ? 'On' : 'Off',
                  onChanged: (v) =>
                      save(prefs.copyWith(normalizeVolume: () => v)),
                ),
                const _Header('Skipping'),
                for (final c in SegmentCategory.values)
                  OverrideTile<SkipMode>(
                    icon: c == SegmentCategory.sponsor
                        ? Icons.campaign_outlined
                        : Icons.record_voice_over_outlined,
                    title: c.label,
                    value: prefs.skipModes[c],
                    fallback: defaults.skipMode(c),
                    options: SkipMode.values,
                    label: skipModeLabel,
                    onChanged: (v) => save(prefs.withSkipMode(c, v)),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Settings marked "Default" follow the app-wide settings, '
                    'so changing those changes this podcast too.',
                    style: t.bodySmall,
                  ),
                ),
              ],
            ),
    );
  }
}

String formatSpeed(double s) =>
    '${s.toStringAsFixed(s == s.roundToDouble() ? 0 : 1)}×';

String skipModeLabel(SkipMode m) => switch (m) {
  SkipMode.auto => 'Skip',
  SkipMode.manual => 'Ask',
  SkipMode.off => 'Play',
};

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

/// A setting that's either the default (`null`) or this podcast's own value.
class OverrideTile<T extends Object> extends StatelessWidget {
  const OverrideTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.fallback,
    required this.options,
    required this.label,
    required this.onChanged,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final T? value;
  final T fallback;
  final List<T> options;
  final String Function(T) label;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final overridden = value != null;
    return ListTile(
      leading: Icon(icon, color: overridden ? scheme.primary : null),
      title: Text(title),
      subtitle: Text(
        overridden
            ? '${label(value as T)} · this podcast'
            : 'Default (${label(fallback)})',
        style: overridden ? TextStyle(color: scheme.primary) : null,
      ),
      isThreeLine: false,
      onTap: () => _pick(context),
    );
  }

  Future<void> _pick(BuildContext context) async {
    // A sentinel stands for "Default": `null` from the dialog means dismissed.
    const def = _Default();
    final picked = await showDialog<Object>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(subtitle!),
            ),
          RadioGroup<Object>(
            groupValue: value ?? def,
            onChanged: (v) => Navigator.of(context).pop(v),
            child: Column(
              children: [
                RadioListTile<Object>(
                  value: def,
                  title: Text('Default (${label(fallback)})'),
                ),
                for (final o in options)
                  RadioListTile<Object>(value: o, title: Text(label(o))),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    onChanged(picked is _Default ? null : picked as T);
  }
}

class _Default {
  const _Default();
}
