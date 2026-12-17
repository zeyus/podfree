import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/providers.dart';

/// Order the navigation bar's tabs, choose which it shows (the rest go under
/// "More"), and whether New and Queue show counts.
class TabsScreen extends ConsumerWidget {
  const TabsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const TabsScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tabs')),
      body: ValueListenableBuilder(
        valueListenable: settings.tabs,
        builder: (context, layout, _) {
          final onlyOne = layout.bar.length <= 1;
          return ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  'Drag to reorder. Tabs that are switched off are under '
                  '"More".',
                ),
              ),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) =>
                    settings.setTabs(layout.moved(from, to)),
                children: [
                  for (final (i, t) in layout.order.indexed)
                    ListTile(
                      key: ValueKey(t),
                      leading: ReorderableDragStartListener(
                        index: i,
                        child: const Icon(Icons.drag_handle),
                      ),
                      title: Row(
                        children: [
                          Icon(t.icon),
                          const SizedBox(width: 16),
                          Text(t.label),
                        ],
                      ),
                      trailing: Switch(
                        value: !layout.hidden.contains(t),
                        // The last tab in the bar stays.
                        onChanged: onlyOne && !layout.hidden.contains(t)
                            ? null
                            : (_) => settings.setTabs(layout.toggled(t)),
                      ),
                    ),
                ],
              ),
              const Divider(height: 32),
              SwitchListTile(
                secondary: const Icon(Icons.looks_one_outlined),
                title: const Text('Show counts'),
                subtitle: const Text('How many episodes are in New and Queue'),
                value: layout.counts,
                onChanged: (v) => settings.setTabs(layout.copyWith(counts: v)),
              ),
            ],
          );
        },
      ),
    );
  }
}
