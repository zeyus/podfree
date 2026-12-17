/// What happens when another app speaks briefly (navigation, a spoken
/// notification): Android calls this "ducking".
enum DuckBehavior {
  pause('Pause, then carry on'),
  lower('Keep playing, quieter');

  const DuckBehavior(this.label);
  final String label;

  static DuckBehavior parse(String? name) =>
      values.where((v) => v.name == name).firstOrNull ?? pause;
}
