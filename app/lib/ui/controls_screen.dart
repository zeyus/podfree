import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/control_buttons.dart';
import '../state/providers.dart';

/// Which buttons the notification, lock screen, car and watch show beside
/// play/pause, and where.
class ControlsScreen extends ConsumerStatefulWidget {
  const ControlsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ControlsScreen());

  @override
  ConsumerState<ControlsScreen> createState() => _ControlsScreenState();
}

class _ControlsScreenState extends ConsumerState<ControlsScreen> {
  late ControlLayout _layout = ref.read(settingsProvider).mediaButtons;

  Future<void> _save(ControlLayout l) async {
    setState(() => _layout = l);
    await ref.read(playerServiceProvider).setMediaButtons(l);
  }

  String _label(ControlButton b) {
    final s = ref.read(settingsProvider);
    return switch (b) {
      ControlButton.back => 'Back ${s.skipBack.inSeconds} s',
      ControlButton.forward => 'Forward ${s.skipForward.inSeconds} s',
      _ => b.label,
    };
  }

  IconData _icon(ControlButton b) => switch (b) {
    ControlButton.back => Icons.replay,
    ControlButton.forward => Icons.forward,
    ControlButton.previous => Icons.skip_previous,
    ControlButton.next => Icons.skip_next,
    ControlButton.nextChapter => Icons.playlist_play,
  };

  @override
  Widget build(BuildContext context) {
    final l = _layout;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Media controls')),
      body: ListView(
        children: [
          _Preview(
            left: _icon(l.left),
            right: _icon(l.right),
            extras: [for (final x in l.extras) _icon(x)],
          ),
          _Header('Left of play'),
          RadioGroup<ControlButton>(
            groupValue: l.left,
            onChanged: (b) => _save(l.copyWith(left: b)),
            child: Column(
              children: [
                for (final b in ControlLayout.leftOptions)
                  RadioListTile(
                    value: b,
                    secondary: Icon(_icon(b)),
                    title: Text(_label(b)),
                  ),
              ],
            ),
          ),
          _Header('Right of play'),
          RadioGroup<ControlButton>(
            groupValue: l.right,
            onChanged: (b) => _save(l.copyWith(right: b)),
            child: Column(
              children: [
                for (final b in ControlLayout.rightOptions)
                  RadioListTile(
                    value: b,
                    secondary: Icon(_icon(b)),
                    title: Text(_label(b)),
                  ),
              ],
            ),
          ),
          _Header('Extra buttons (up to ${ControlLayout.maxExtras})'),
          for (final b in l.extraOptions)
            CheckboxListTile(
              secondary: Icon(_icon(b)),
              title: Text(_label(b)),
              value: l.extras.contains(b),
              onChanged:
                  l.extras.contains(b) ||
                      l.extras.length < ControlLayout.maxExtras
                  ? (on) => _save(
                      l.copyWith(
                        extras: on!
                            ? [...l.extras, b]
                            : [...l.extras.where((x) => x != b)],
                      ),
                    )
                  : null,
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Next episode and next chapter only show when there is one. '
              'Android shows the extras after the right-hand button; iPhone, '
              'iPad and Mac show the left and right buttons only. Back and '
              'forward use the steps set under Playback.',
              style: t.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// A sketch of the button row.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.left,
    required this.right,
    required this.extras,
  });

  final IconData left;
  final IconData right;
  final List<IconData> extras;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Icon(left, size: 32),
            CircleAvatar(
              radius: 26,
              backgroundColor: scheme.primary,
              child: Icon(Icons.play_arrow, color: scheme.onPrimary, size: 32),
            ),
            Icon(right, size: 32),
            for (final x in extras) Icon(x, size: 28, color: scheme.outline),
          ],
        ),
      ),
    );
  }
}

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
