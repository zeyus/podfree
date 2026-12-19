import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/tab_layout.dart';
import '../state/providers.dart';
import 'activity_sheet.dart';

import 'downloads_screen.dart';
import 'library_screen.dart';
import 'new_screen.dart';
import 'player_screen.dart';
import 'podcast_screen.dart';
import 'queue_screen.dart';
import 'settings_screen.dart';
import 'update_ui.dart';

extension on AppTab {
  Widget root() => switch (this) {
    AppTab.inbox => const NewScreen(),
    AppTab.queue => const QueueScreen(),
    AppTab.library => const LibraryScreen(),
    AppTab.downloads => const DownloadsScreen(),
    AppTab.settings => const SettingsScreen(),
  };
}

/// The app's frame: tabs (bottom bar on phones, rail on wide windows), each with
/// its own back stack, and the mini player docked under the content. With room
/// for it ([docksPlayer]), the full player stays open on the right instead.
///
/// A tab is built the first time it's opened and then kept, so switching back is
/// instant and keeps its scroll position. The bar follows the listener's
/// [TabLayout]; hidden tabs are under "More".
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  /// Windows at least this wide get a navigation rail.
  static const railBreakpoint = 640.0;

  /// From this width the rail shows its labels beside the icons.
  static const labelsBreakpoint = 1280.0;

  /// Whether the window has room for the full player beside the tabs. A phone
  /// on its side is wide enough, but too low for it.
  static bool docksPlayer(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 900 && size.height >= 600;
  }

  /// Opens a podcast's page in the open tab (from outside the tabs, e.g. the
  /// full player).
  static void showPodcast(String feedUrl) {
    final nav = _HomeShellState._current?._openNavigator;
    if (nav != null) PodcastScreen.push(nav, feedUrl);
  }

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  final _navigators = {
    for (final t in AppTab.values) t: GlobalKey<NavigatorState>(),
  };
  late final ValueNotifier<TabLayout> _layout = ref.read(settingsProvider).tabs;
  late var _tab = _layout.value.home;
  late final _opened = <AppTab>{_tab};

  static _HomeShellState? _current;
  NavigatorState? get _openNavigator => _navigators[_tab]!.currentState;

  @override
  void initState() {
    super.initState();
    _current = this;
  }

  @override
  void dispose() {
    if (_current == this) _current = null;
    super.dispose();
  }

  void _select(AppTab t) {
    if (t == _tab) {
      // Tapping the open tab goes back to its first page.
      _navigators[t]!.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      _tab = t;
      _opened.add(t);
    });
  }

  Future<void> _back() async {
    // maybePop lets the page veto (e.g. back cancels a selection first).
    final nav = _navigators[_tab]!.currentState;
    if (nav != null && await nav.maybePop()) return;
    if (!mounted) return;
    final home = _layout.value.home;
    if (_tab != home) {
      _select(home);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = IndexedStack(
      index: _tab.index,
      children: [
        for (final t in AppTab.values)
          _opened.contains(t)
              ? HeroControllerScope.none(
                  child: Navigator(
                    key: _navigators[t],
                    onGenerateRoute: (s) => MaterialPageRoute(
                      settings: s,
                      builder: (_) => t.root(),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
      ],
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ValueListenableBuilder(
        valueListenable: _layout,
        builder: (context, layout, _) => LayoutBuilder(
          builder: (context, box) => box.maxWidth >= HomeShell.railBreakpoint
              ? _wide(context, body, layout, box.maxWidth)
              : _compact(body, layout),
        ),
      ),
    );
  }

  /// The bar's destinations: the shown tabs, then "More" if any are hidden
  /// (showing the hidden tab that's open, if one is).
  List<_Dest> _dests(TabLayout layout) {
    final more = layout.more;
    return [
      for (final t in layout.bar)
        _Dest(t.label, _TabIcon(t), _TabIcon(t, selected: true)),
      if (more.isNotEmpty)
        more.contains(_tab)
            ? _Dest(_tab.label, _MoreIcon(more), _TabIcon(_tab, selected: true))
            : _Dest('More', _MoreIcon(more), _MoreIcon(more)),
    ];
  }

  int _index(TabLayout layout) {
    final i = layout.bar.indexOf(_tab);
    return i >= 0 ? i : layout.bar.length;
  }

  void _onDest(TabLayout layout, int i) {
    final bar = layout.bar;
    if (i < bar.length) {
      _select(bar[i]);
    } else {
      _showMore(layout.more);
    }
  }

  Future<void> _showMore(List<AppTab> more) async {
    final t = await showModalBottomSheet<AppTab>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final t in more)
              ListTile(
                leading: _TabIcon(t, selected: t == _tab),
                title: Text(t.label),
                selected: t == _tab,
                onTap: () => Navigator.pop(context, t),
              ),
          ],
        ),
      ),
    );
    if (t != null && mounted) _select(t);
  }

  Widget _compact(Widget body, TabLayout layout) => Scaffold(
    body: body,
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MiniPlayer(),
        NavigationBar(
          selectedIndex: _index(layout),
          onDestinationSelected: (i) => _onDest(layout, i),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final d in _dests(layout))
              NavigationDestination(
                icon: d.icon,
                selectedIcon: d.selectedIcon,
                label: d.label,
              ),
          ],
        ),
      ],
    ),
  );

  Widget _wide(
    BuildContext context,
    Widget body,
    TabLayout layout,
    double width,
  ) {
    // Nothing loaded: no player, and the tabs get the whole width.
    final docked =
        HomeShell.docksPlayer(context) &&
        ref.watch(nowPlayingProvider.select((n) => n.value != null));
    final tabs = _railAndTabs(
      body,
      layout,
      extended: width >= HomeShell.labelsBreakpoint,
      miniPlayer: !docked,
    );
    // The player is outside the scaffold, so snack bars don't cover its controls.
    return Row(
      children: [
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeRight: docked,
            child: tabs,
          ),
        ),
        if (docked) ...[
          const VerticalDivider(width: 1),
          SizedBox(
            width: (width * 0.3).clamp(360, 460),
            child: const PlayerScreen(docked: true),
          ),
        ],
      ],
    );
  }

  Widget _railAndTabs(
    Widget body,
    TabLayout layout, {
    required bool extended,
    required bool miniPlayer,
  }) => Scaffold(
    body: Row(
      children: [
        NavigationRail(
          extended: extended,
          selectedIndex: _index(layout),
          onDestinationSelected: (i) => _onDest(layout, i),
          labelType: extended
              ? NavigationRailLabelType.none
              : NavigationRailLabelType.all,
          destinations: [
            for (final d in _dests(layout))
              NavigationRailDestination(
                icon: d.icon,
                selectedIcon: d.selectedIcon,
                label: Text(d.label),
              ),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(
            children: [
              Expanded(child: body),
              if (miniPlayer) const MiniPlayer(bottomInset: true),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon);
  final String label;
  final Widget icon;
  final Widget selectedIcon;
}

/// How many episodes are in New / the queue, for the tab badges (0 for other
/// tabs). Rebuilds its watchers only when a count changes.
final tabCountProvider = Provider.family<int, AppTab>(
  (ref, t) => switch (t) {
    AppTab.inbox => ref.watch(
      newEpisodesProvider.select((v) => v.value?.length ?? 0),
    ),
    AppTab.queue => ref.watch(
      queueProvider.select((v) => v.value?.length ?? 0),
    ),
    _ => 0,
  },
);

/// A tab's icon, with its count when the layout shows counts.
class _TabIcon extends ConsumerWidget {
  const _TabIcon(this.tab, {this.selected = false});
  final AppTab tab;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final icon = Icon(selected ? tab.selectedIcon : tab.icon);
    if (tab == AppTab.settings) return UpdateDot(child: icon);
    if (tab != AppTab.inbox && tab != AppTab.queue) return icon;
    final counts = ref.watch(settingsProvider).tabs.value.counts;
    if (!counts) return icon;
    final n = ref.watch(tabCountProvider(tab));
    return Badge(
      isLabelVisible: n > 0,
      label: Text(countLabel(n)),
      child: icon,
    );
  }
}

/// "More", with a dot when a hidden tab has episodes waiting, or an update.
class _MoreIcon extends ConsumerWidget {
  const _MoreIcon(this.more);
  final List<AppTab> more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const dots = Icon(Icons.more_horiz);
    final icon = more.contains(AppTab.settings)
        ? const UpdateDot(child: dots)
        : dots;
    if (!ref.watch(settingsProvider).tabs.value.counts) return icon;
    final any = more.any((t) => ref.watch(tabCountProvider(t)) > 0);
    return Badge(isLabelVisible: any, child: icon);
  }
}
