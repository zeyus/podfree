import 'package:material_ui/material_ui.dart' show IconData, Icons;

/// The app's main sections.
enum AppTab {
  inbox('New', Icons.inbox_outlined, Icons.inbox),
  queue('Queue', Icons.queue_music_outlined, Icons.queue_music),
  library('Library', Icons.podcasts_outlined, Icons.podcasts),
  downloads('Downloads', Icons.download_outlined, Icons.download_done),
  settings('Settings', Icons.settings_outlined, Icons.settings);

  const AppTab(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  static AppTab? parse(String name) =>
      values.where((t) => t.name == name).firstOrNull;
}

/// Which tabs the navigation bar shows, in what order. Hidden tabs are listed
/// under "More"; at least one tab stays in the bar.
class TabLayout {
  TabLayout({
    List<AppTab> order = AppTab.values,
    Set<AppTab> hidden = const {},
    this.counts = true,
  }) : order = [
         ...order.toSet(),
         // Tabs the stored order doesn't know (added in a later version).
         for (final t in AppTab.values)
           if (!order.contains(t)) t,
       ],
       hidden = hidden.length >= AppTab.values.length
           ? (hidden.toSet()..remove(order.firstOrNull ?? AppTab.inbox))
           : hidden;

  /// Every tab, in the listener's order.
  final List<AppTab> order;
  final Set<AppTab> hidden;

  /// Show how many episodes are in New and the queue on their tabs.
  final bool counts;

  /// The tabs in the bar, in order (never empty).
  List<AppTab> get bar => [
    for (final t in order)
      if (!hidden.contains(t)) t,
  ];

  /// The tabs under "More", in order.
  List<AppTab> get more => [
    for (final t in order)
      if (hidden.contains(t)) t,
  ];

  /// Where back goes before leaving the app.
  AppTab get home => bar.first;

  factory TabLayout.parse(
    List<String> order,
    List<String> hidden, {
    bool counts = true,
  }) => TabLayout(
    order: [for (final n in order) ?AppTab.parse(n)],
    hidden: {for (final n in hidden) ?AppTab.parse(n)},
    counts: counts,
  );

  TabLayout copyWith({
    List<AppTab>? order,
    Set<AppTab>? hidden,
    bool? counts,
  }) => TabLayout(
    order: order ?? this.order,
    hidden: hidden ?? this.hidden,
    counts: counts ?? this.counts,
  );

  /// [t] shown in or hidden from the bar. The last tab in the bar can't be
  /// hidden.
  TabLayout toggled(AppTab t) {
    if (hidden.contains(t)) return copyWith(hidden: {...hidden}..remove(t));
    if (bar.length <= 1) return this;
    return copyWith(hidden: {...hidden, t});
  }

  /// [order] with the tab at [from] moved to [to] (an index in the list
  /// without it, as `ReorderableListView.onReorderItem` gives).
  TabLayout moved(int from, int to) {
    final o = [...order];
    o.insert(to, o.removeAt(from));
    return copyWith(order: o);
  }

  @override
  bool operator ==(Object other) =>
      other is TabLayout &&
      other.counts == counts &&
      _listEq(other.order, order) &&
      other.hidden.length == hidden.length &&
      other.hidden.containsAll(hidden);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(order),
    Object.hashAllUnordered(hidden),
    counts,
  );
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
