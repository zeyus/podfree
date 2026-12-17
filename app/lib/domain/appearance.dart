import 'package:material_ui/material_ui.dart';

/// The app's look: light/dark and the highlight colour everything is tinted
/// from.
@immutable
class Appearance {
  const Appearance({this.mode = ThemeMode.system, this.accent = defaultAccent});

  /// The magenta of the app icon.
  static const defaultAccent = Color(0xFFFF007C);

  /// Ready-made highlight colours (the first is the default).
  static const accents = <(String, Color)>[
    ('Podfree magenta', defaultAccent),
    ('Plum', Color(0xFF8E24AA)),
    ('Indigo', Color(0xFF3F51B5)),
    ('Blue', Color(0xFF1E88E5)),
    ('Teal', Color(0xFF1F7A6D)),
    ('Green', Color(0xFF43A047)),
    ('Amber', Color(0xFFFFB300)),
    ('Orange', Color(0xFFF4511E)),
  ];

  final ThemeMode mode;
  final Color accent;

  Appearance copyWith({ThemeMode? mode, Color? accent}) =>
      Appearance(mode: mode ?? this.mode, accent: accent ?? this.accent);

  /// The theme for [brightness]. "Fidelity" keeps the highlight close to the
  /// chosen colour, and where the colour itself reads well on the background
  /// (the magenta on dark) it is used as is, rather than the paler tone
  /// Material would pick.
  ThemeData theme(Brightness brightness) {
    var scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    if (contrast(accent, scheme.surface) >= 4.5) {
      scheme = scheme.copyWith(
        primary: accent,
        onPrimary: contrast(accent, Colors.white) >= 4.5
            ? Colors.white
            : Colors.black,
      );
    }
    return ThemeData(colorScheme: scheme);
  }

  @override
  bool operator ==(Object other) =>
      other is Appearance && other.mode == mode && other.accent == accent;

  @override
  int get hashCode => Object.hash(mode, accent);
}

/// WCAG contrast ratio of two colours (1 to 21).
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

String themeModeLabel(ThemeMode m) => switch (m) {
  ThemeMode.system => 'Follow the system',
  ThemeMode.light => 'Light',
  ThemeMode.dark => 'Dark',
};
