import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:podfree/domain/appearance.dart';

void main() {
  test('dark: the icon magenta itself, with readable text on it', () {
    final s = const Appearance().theme(Brightness.dark).colorScheme;
    expect(s.primary, Appearance.defaultAccent);
    expect(contrast(s.primary, s.onPrimary), greaterThanOrEqualTo(4.5));
    expect(contrast(s.primary, s.surface), greaterThanOrEqualTo(4.5));
  });

  test('a colour too dark for the background gets a readable tone', () {
    for (final b in Brightness.values) {
      for (final (_, c) in Appearance.accents) {
        final s = Appearance(accent: c).theme(b).colorScheme;
        expect(
          contrast(s.primary, s.surface),
          greaterThanOrEqualTo(3),
          reason: '$c on $b',
        );
      }
    }
  });
}
