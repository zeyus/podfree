import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/tab_layout.dart';

void main() {
  test('hidden tabs go under More, in order; home is the first shown', () {
    final l = TabLayout(
      order: [AppTab.library, AppTab.queue, AppTab.inbox],
      hidden: {AppTab.library, AppTab.settings},
    );
    // Tabs missing from a stored order are appended.
    expect(l.order, [
      AppTab.library,
      AppTab.queue,
      AppTab.inbox,
      AppTab.downloads,
      AppTab.settings,
    ]);
    expect(l.bar, [AppTab.queue, AppTab.inbox, AppTab.downloads]);
    expect(l.more, [AppTab.library, AppTab.settings]);
    expect(l.home, AppTab.queue);
  });

  test('the last tab in the bar can not be hidden', () {
    var l = TabLayout(hidden: {...AppTab.values}..remove(AppTab.queue));
    expect(l.bar, [AppTab.queue]);
    expect(l.toggled(AppTab.queue), l);
    l = l.toggled(AppTab.inbox);
    expect(l.bar, [AppTab.inbox, AppTab.queue]);
    // Everything hidden (a broken stored value) keeps the first tab.
    expect(TabLayout(hidden: {...AppTab.values}).bar, [AppTab.inbox]);
  });

  test('moves as a reorderable list reports them; parse skips unknowns', () {
    final l = TabLayout().moved(0, 2);
    expect(l.order.take(3), [AppTab.queue, AppTab.library, AppTab.inbox]);
    final p = TabLayout.parse(
      ['settings', 'gone', 'inbox'],
      ['queue', 'nope'],
      counts: false,
    );
    expect(p.order.take(2), [AppTab.settings, AppTab.inbox]);
    expect(p.hidden, {AppTab.queue});
    expect(p.counts, isFalse);
  });
}
