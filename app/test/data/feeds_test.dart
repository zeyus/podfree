import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/data/rss_parser.dart';

const _feed = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"
  xmlns:podcast="https://podcastindex.org/namespace/1.0">
<channel>
  <title>Test Show</title>
  <itunes:author>Host Person</itunes:author>
  <description>About things.</description>
  <itunes:image href="https://img.example/show.jpg"/>
  <item>
    <title>Episode One</title>
    <guid isPermaLink="false">ep-1</guid>
    <pubDate>Mon, 05 Jun 2023 07:00:00 -0400</pubDate>
    <itunes:duration>01:02:03</itunes:duration>
    <enclosure url="https://cdn.example/1.mp3" type="audio/mpeg" length="123"/>
    <podcast:chapters url="https://cdn.example/1.json" type="application/json+chapters"/>
  </item>
  <item><title>Video only</title><enclosure url="https://cdn.example/v.mp4" type="video/mp4"/></item>
  <item><title>No enclosure</title></item>
  <item>
    <title>Episode Two</title>
    <itunes:duration>3600</itunes:duration>
    <itunes:image href="https://img.example/ep2.jpg"/>
    <enclosure url="https://cdn.example/2.mp3"/>
  </item>
</channel>
</rss>''';

void main() {
  group('parseFeed', () {
    final parsed = parseFeed(_feed, feedUrl: 'https://feed.example/rss');

    test('channel metadata', () {
      expect(parsed.podcast.title, 'Test Show');
      expect(parsed.podcast.author, 'Host Person');
      expect(parsed.podcast.artworkUrl, 'https://img.example/show.jpg');
    });

    test('audio items only, with durations, dates and artwork', () {
      expect(parsed.episodes.map((e) => e.title), [
        'Episode One',
        'Episode Two',
      ]);
      final one = parsed.episodes.first;
      expect(one.guid, 'ep-1');
      expect(one.duration, const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(one.published, DateTime.utc(2023, 6, 5, 11));
      expect(one.artworkUrl, 'https://img.example/show.jpg');
      final two = parsed.episodes.last;
      expect(two.guid, 'https://cdn.example/2.mp3'); // falls back to the URL
      expect(two.artworkUrl, 'https://img.example/ep2.jpg');
      expect(one.chaptersUrl, 'https://cdn.example/1.json');
      expect(two.chaptersUrl, isNull);
    });

    test('rejects non-feeds', () {
      expect(
        () => parseFeed('<html></html>', feedUrl: 'x'),
        throwsFormatException,
      );
      expect(() => parseFeed('not xml <', feedUrl: 'x'), throwsFormatException);
    });
  });
}
