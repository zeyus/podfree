import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/opml.dart';

void main() {
  test('reads feeds from folders, any attribute case, without duplicates', () {
    const opml = '''<?xml version="1.0" encoding="utf-8"?>
<opml version="1.0">
  <head><title>Exported</title></head>
  <body>
    <outline text="News">
      <outline type="rss" text="Daily" title="The Daily" xmlUrl="https://a.example/feed"/>
      <outline type="rss" text="Again" xmlUrl="https://a.example/feed"/>
    </outline>
    <outline text="Science Pod" xmlurl="https://b.example/rss.xml"/>
    <outline type="rss" text="Url attr" url="http://c.example/feed"/>
    <outline type="link" text="A web page" url="https://d.example"/>
    <outline text="No scheme" xmlUrl="feeds.example/x"/>
  </body>
</opml>''';
    expect(parseOpml(opml), const [
      OpmlFeed('https://a.example/feed', title: 'The Daily'),
      OpmlFeed('https://b.example/rss.xml', title: 'Science Pod'),
      OpmlFeed('http://c.example/feed', title: 'Url attr'),
    ]);
  });

  test('export then import round-trips', () {
    const feeds = [
      OpmlFeed('https://a.example/feed', title: 'Tom & Jerry "Live"'),
      OpmlFeed('https://b.example/rss'),
    ];
    final xml = buildOpml(feeds, created: DateTime.utc(2026, 12, 15, 9));
    expect(xml, contains('Tue, 15 Dec 2026 09:00:00 GMT'));
    expect(parseOpml(xml), [
      feeds.first,
      // Untitled feeds are exported with the URL as text, which reads back.
      const OpmlFeed('https://b.example/rss', title: 'https://b.example/rss'),
    ]);
  });

  test('rejects what is not OPML', () {
    expect(() => parseOpml('<rss><channel/></rss>'), throwsFormatException);
    expect(() => parseOpml('not xml <'), throwsFormatException);
  });
}
