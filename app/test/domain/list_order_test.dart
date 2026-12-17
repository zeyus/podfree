import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/data/database.dart';
import 'package:podfree/domain/list_order.dart';

EpisodeRow _row(String guid, int? day, {bool played = false}) => EpisodeRow(
  feedUrl: 'f',
  guid: guid,
  title: guid,
  audioUrl: 'u',
  published: day == null ? null : DateTime(2026, 1, day),
  description: '',
  positionMs: 0,
  played: played,
  isNew: false,
);

void main() {
  final rows = [
    _row('b', 2),
    _row('x', null),
    _row('c', 3, played: true),
    _row('a', 1),
  ];
  List<String> order(EpisodeSort s, {bool hide = false}) => [
    for (final r in orderEpisodes(
      rows,
      row: (r) => r,
      sort: s,
      hidePlayed: hide,
    ))
      r.guid,
  ];

  test('newest, oldest, undated last; hide played', () {
    expect(order(EpisodeSort.newest), ['c', 'b', 'a', 'x']);
    expect(order(EpisodeSort.oldest), ['a', 'b', 'c', 'x']);
    expect(order(EpisodeSort.newest, hide: true), ['b', 'a', 'x']);
  });

  test('by podcast, newest first within one', () {
    final items = [('Zed', rows[0]), ('alpha', rows[2]), ('alpha', rows[3])];
    final sorted = orderEpisodes(
      items,
      row: (i) => i.$2,
      sort: EpisodeSort.podcast,
      podcastOf: (i) => i.$1,
    );
    expect([for (final i in sorted) i.$2.guid], ['c', 'a', 'b']);
  });
}
