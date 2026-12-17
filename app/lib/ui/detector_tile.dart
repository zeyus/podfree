import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../analysis/detector_download.dart';
import '../state/providers.dart';
import 'widgets.dart';

/// Where the ad detector is a separate download (the web): offers it, then
/// shows its progress. Nothing elsewhere, and (with [untilReady]) nothing once
/// it runs.
class DetectorTile extends ConsumerWidget {
  const DetectorTile({this.untilReady = false, super.key});

  final bool untilReady;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final download = ref.watch(detectorDownloadProvider);
    if (download == null) return const SizedBox.shrink();
    final s = ref.watch(detectorStatusProvider).value ?? download.status;
    if (s.phase == DetectorPhase.absent ||
        untilReady &&
            (s.phase == DetectorPhase.ready ||
                s.phase == DetectorPhase.checking)) {
      return const SizedBox.shrink();
    }
    final busy = switch (s.phase) {
      DetectorPhase.fetching || DetectorPhase.starting => true,
      _ => false,
    };
    return ListTile(
      leading: const Icon(Icons.shield_outlined),
      title: const Text('Ad detection'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (s.phase) {
            DetectorPhase.checking => 'Checking…',
            DetectorPhase.missing =>
              'Finds the ads in downloaded episodes, in this browser. '
                  'A one-time download of ${formatBytes(s.total)}',
            DetectorPhase.fetching =>
              'Downloading: ${formatBytes(s.done)} of ${formatBytes(s.total)}',
            DetectorPhase.starting => 'Starting…',
            DetectorPhase.ready => 'Ready. Runs in this browser',
            DetectorPhase.failed => 'Could not start: ${s.error}',
            DetectorPhase.absent => '',
          }),
          if (busy) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: s.progress),
          ],
        ],
      ),
      trailing: switch (s.phase) {
        DetectorPhase.missing => FilledButton(
          onPressed: download.fetch,
          child: const Text('Get it'),
        ),
        DetectorPhase.failed => TextButton(
          onPressed: download.fetch,
          child: const Text('Try again'),
        ),
        DetectorPhase.ready => const Icon(Icons.check_circle_outline),
        _ => null,
      },
    );
  }
}
