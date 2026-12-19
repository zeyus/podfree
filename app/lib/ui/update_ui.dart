import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/providers.dart';
import '../update/updater.dart';
import 'widgets.dart';

/// What's new in the update, with a button to get it.
Future<void> showUpdateSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (_) => const _UpdateSheet(),
    );

class _UpdateSheet extends ConsumerWidget {
  const _UpdateSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updater = ref.read(updaterProvider);
    if (updater == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: updater.status,
      builder: (context, s, _) {
        final u = s.update;
        if (u == null) {
          return const SafeArea(
            child: ListTile(title: Text('Podfree is up to date')),
          );
        }
        final loading = s.phase == UpdatePhase.downloading;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Podfree ${u.version}', style: t.titleLarge),
                Text(
                  'You have ${updater.installed}',
                  style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                if (u.notes.isNotEmpty) ...[
                  Flexible(child: SingleChildScrollView(child: Text(u.notes))),
                  const SizedBox(height: 16),
                ],
                Text(
                  'Android asks before it installs. The first time, you also '
                  'need to allow installs from Podfree. Playback stops while '
                  'it installs.',
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (s.error != null) ...[
                  const SizedBox(height: 8),
                  Text(s.error!, style: TextStyle(color: scheme.error)),
                ],
                const SizedBox(height: 16),
                if (loading) ...[
                  LinearProgressIndicator(
                    value: s.progress > 0 ? s.progress : null,
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: loading || s.phase == UpdatePhase.checking
                      ? null
                      : updater.getAndInstall,
                  child: Text(switch (s.phase) {
                    UpdatePhase.downloading => 'Downloading…',
                    UpdatePhase.ready => 'Install',
                    _ => 'Download and install (${formatBytes(u.size)})',
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Says that there's an update, and opens it. Nothing while there's none.
class UpdateTile extends ConsumerWidget {
  const UpdateTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updater = ref.watch(updaterProvider);
    if (updater == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: updater.status,
      builder: (context, s, _) => s.update == null
          ? const SizedBox.shrink()
          : Card(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.system_update),
                title: Text('Podfree ${s.update!.version} is available'),
                subtitle: const Text("See what's new and update"),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showUpdateSheet(context),
              ),
            ),
    );
  }
}

/// Whether to look for updates by itself, and looking now. Nothing where the
/// app doesn't update itself.
class UpdateSettings extends ConsumerStatefulWidget {
  const UpdateSettings({super.key});

  @override
  ConsumerState<UpdateSettings> createState() => _UpdateSettingsState();
}

class _UpdateSettingsState extends ConsumerState<UpdateSettings> {
  /// Looked since this was opened, so "up to date" is an answer.
  var _asked = false;

  @override
  Widget build(BuildContext context) {
    final updater = ref.watch(updaterProvider);
    if (updater == null) return const SizedBox.shrink();
    final settings = ref.read(settingsProvider);
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.update),
          title: const Text('Look for new versions of Podfree'),
          subtitle: const Text(
            'Asks GitHub once a day. Nothing is downloaded or installed '
            'unless you choose to',
          ),
          value: settings.checkUpdates,
          onChanged: (v) async {
            await settings.setCheckUpdates(v);
            if (mounted) setState(() {});
            await updater.checkIfDue();
          },
        ),
        ValueListenableBuilder(
          valueListenable: updater.status,
          builder: (context, s, _) => ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('Check for updates now'),
            subtitle: Text(switch (s) {
              UpdateStatus(phase: UpdatePhase.checking) => 'Checking…',
              UpdateStatus(:final error?, update: null) => error,
              UpdateStatus(:final update?) =>
                'Podfree ${update.version} is available',
              _ when _asked => 'You have the latest version',
              _ => 'You have ${updater.installed}',
            }),
            onTap: s.phase == UpdatePhase.checking
                ? null
                : () async {
                    if (s.update == null) {
                      await updater.check();
                      if (!context.mounted) return;
                      setState(() => _asked = true);
                      if (updater.status.value.update == null) return;
                    }
                    await showUpdateSheet(context);
                  },
          ),
        ),
      ],
    );
  }
}

/// A dot on [child] while there's an update.
class UpdateDot extends ConsumerWidget {
  const UpdateDot({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updater = ref.watch(updaterProvider);
    if (updater == null) return child;
    return ValueListenableBuilder(
      valueListenable: updater.status,
      builder: (_, s, child) =>
          Badge(isLabelVisible: s.update != null, child: child),
      child: child,
    );
  }
}
