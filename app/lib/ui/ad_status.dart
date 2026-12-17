import 'package:material_ui/material_ui.dart';

import '../analysis/analysis_service.dart';

/// The one-line explanation under the player title: what will be skipped, or why
/// nothing will be.
(IconData, String) adStatus({
  required int segments,
  required AnalysisState analysis,
  double? progress,
}) {
  final pct = progress == null ? '' : ' ${(progress * 100).round()}%';
  final skipped =
      '$segments ad segment${segments == 1 ? '' : 's'} will be skipped';
  return switch (analysis) {
    AnalysisState.running when segments > 0 => (
      Icons.shield_outlined,
      '$skipped · checking for more…$pct',
    ),
    AnalysisState.running => (
      Icons.graphic_eq,
      'Detecting ads on this device…$pct',
    ),
    _ when segments > 0 => (Icons.shield_outlined, skipped),
    AnalysisState.queued => (Icons.hourglass_empty, 'Waiting to detect ads…'),
    AnalysisState.failed => (
      Icons.error_outline,
      'Ad detection couldn\'t read this file',
    ),
    AnalysisState.done => (Icons.check_circle_outline, 'No ads detected'),
    AnalysisState.stopped => (Icons.block, 'Ad detection stopped'),
    AnalysisState.notFetched => (
      Icons.shield_outlined,
      'Get ad detection to find the ads',
    ),
    AnalysisState.notDownloaded => (
      Icons.download_outlined,
      'Download this episode to detect ads on this device',
    ),
    AnalysisState.unavailable => (
      Icons.info_outline,
      'No ad segments known for this episode',
    ),
  };
}
