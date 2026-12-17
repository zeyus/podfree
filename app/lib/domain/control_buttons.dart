/// The buttons the system media controls show (notification, lock screen,
/// car, watch), beside play/pause.
enum ControlButton {
  back('Back'),
  forward('Forward'),
  previous('Previous chapter / restart'),
  next('Next episode'),
  nextChapter('Next chapter');

  const ControlButton(this.label);
  final String label;

  static ControlButton? parse(String? name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// Which button goes where. [left] and [right] take the slots beside play
/// (Android's "previous" and "next" slots); [extras] fill the slots after them.
/// A button that can't do anything right now (next episode with an empty queue,
/// chapters in an episode without any) is left out until it can.
class ControlLayout {
  const ControlLayout({
    this.left = ControlButton.back,
    this.right = ControlButton.forward,
    this.extras = const [ControlButton.next, ControlButton.nextChapter],
  });

  final ControlButton left;
  final ControlButton right;
  final List<ControlButton> extras;

  static const leftOptions = [ControlButton.back, ControlButton.previous];
  static const rightOptions = [
    ControlButton.forward,
    ControlButton.next,
    ControlButton.nextChapter,
  ];

  /// At most this many extras (Android shows two).
  static const maxExtras = 2;

  /// Buttons that may be extras with this [left] and [right].
  List<ControlButton> get extraOptions => [
    for (final b in ControlButton.values)
      if (b != left && b != right) b,
  ];

  ControlLayout copyWith({
    ControlButton? left,
    ControlButton? right,
    List<ControlButton>? extras,
  }) {
    final l = left ?? this.left, r = right ?? this.right;
    return ControlLayout(
      left: l,
      right: r,
      extras: [
        for (final b in extras ?? this.extras)
          if (b != l && b != r) b,
      ].take(maxExtras).toList(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ControlLayout &&
      other.left == left &&
      other.right == right &&
      other.extras.length == extras.length &&
      other.extras.indexed.every((e) => extras[e.$1] == e.$2);

  @override
  int get hashCode => Object.hash(left, right, Object.hashAll(extras));
}
