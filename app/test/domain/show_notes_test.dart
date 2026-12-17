import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/show_notes.dart';

void main() {
  test('HTML becomes readable text', () {
    const html =
        '<p>Hello &amp; welcome!</p><p>Links:</p>'
        '<ul><li><a href="x">One</a></li><li>Two&nbsp;&#8211; three</li></ul>'
        '<br/><br/><br/>Bye&#x21;';
    expect(
      showNotesText(html),
      'Hello & welcome!\nLinks:\n\n• One\n• Two – three\n\nBye!',
    );
    expect(showNotesText('plain text'), 'plain text');
  });

  test('timestamps', () {
    final m = timestampPattern
        .allMatches('(00:00) Intro, 12:34 news, [1:02:03] end, 3:75 no')
        .toList();
    expect(m.map(timestampOf), [
      Duration.zero,
      const Duration(minutes: 12, seconds: 34),
      const Duration(hours: 1, minutes: 2, seconds: 3),
    ]);
  });
}
