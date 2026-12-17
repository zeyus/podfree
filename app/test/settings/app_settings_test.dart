import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color, ThemeMode;
import 'package:podfree/domain/appearance.dart';
import 'package:podfree/domain/models.dart';
import 'package:podfree/domain/tab_layout.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults', () async {
    final s = await AppSettings.load(testing: true);
    expect(s.skipBack, const Duration(seconds: 15));
    expect(s.skipForward, const Duration(seconds: 30));
    expect(s.autoPlayNext, isTrue);
    for (final c in SegmentCategory.values) {
      expect(s.skipMode(c), SkipMode.auto);
    }
    s.dispose();
  });

  test('appearance: icon magenta by default; changes persist', () async {
    final s = await AppSettings.load(testing: true);
    expect(s.appearance.value, const Appearance());
    expect(s.appearance.value.accent, const Color(0xFFFF007C));
    var told = 0;
    s.appearance.addListener(() => told++);
    await s.setAccent(const Color(0xFF1E88E5));
    await s.setThemeMode(ThemeMode.dark);
    expect(told, 2);
    s.dispose();
    final again = await AppSettings.load(testing: true);
    expect(
      again.appearance.value,
      const Appearance(mode: ThemeMode.dark, accent: Color(0xFF1E88E5)),
    );
    again.dispose();
  });

  test('values persist across loads', () async {
    final s = await AppSettings.load(testing: true);
    await s.setSkipMode(SegmentCategory.selfpromo, SkipMode.off);
    await s.setSkipBack(const Duration(seconds: 10));
    s.dispose();
    final again = await AppSettings.load(testing: true);
    expect(again.skipMode(SegmentCategory.selfpromo), SkipMode.off);
    expect(again.skipBack, const Duration(seconds: 10));
    again.dispose();
  });

  test('imports the old database skip modes once', () async {
    final legacy = {'skip.sponsor': 'manual', 'skip.selfpromo': 'bogus'};
    final s = await AppSettings.load(testing: true);
    await s.migrateFrom((k) async => legacy[k]);
    expect(s.skipMode(SegmentCategory.sponsor), SkipMode.manual);
    expect(s.skipMode(SegmentCategory.selfpromo), SkipMode.auto);
    // A later change isn't overwritten by a second run.
    await s.setSkipMode(SegmentCategory.sponsor, SkipMode.off);
    await s.migrateFrom((k) async => legacy[k]);
    expect(s.skipMode(SegmentCategory.sponsor), SkipMode.off);
    s.dispose();
  });

  test('tab layout: defaults, and changes persist and notify', () async {
    final s = await AppSettings.load(testing: true);
    expect(s.tabs.value, TabLayout());
    expect(s.tabs.value.bar, AppTab.values);
    expect(s.queueArtwork.value, isTrue);
    var told = 0;
    s.tabs.addListener(() => told++);
    final l = s.tabs.value
        .moved(4, 0)
        .toggled(AppTab.downloads)
        .copyWith(counts: false);
    await s.setTabs(l);
    await s.setQueueArtwork(false);
    expect(told, 1);
    s.dispose();

    final again = await AppSettings.load(testing: true);
    expect(again.tabs.value, l);
    expect(again.tabs.value.order.first, AppTab.settings);
    expect(again.tabs.value.more, [AppTab.downloads]);
    expect(again.tabs.value.counts, isFalse);
    expect(again.queueArtwork.value, isFalse);
    again.dispose();
  });
}
