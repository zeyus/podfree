import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/ui/add_feed_flow.dart';

void main() {
  test('feed addresses as typed or pasted', () {
    String? p(String s) => parseFeedUrl(s)?.toString();
    expect(
      p('https://feeds.example.com/AbCdEfGh'),
      'https://feeds.example.com/AbCdEfGh',
    );
    expect(p('  feeds.example.com/rss  '), 'https://feeds.example.com/rss');
    expect(p('feed://example.com/rss'), 'https://example.com/rss');
    expect(p('feed:https://example.com/rss'), 'https://example.com/rss');
    expect(p('podcast://example.com/rss'), 'https://example.com/rss');
    expect(p('itpc://example.com/rss'), 'http://example.com/rss');
    expect(p('http://example.com/rss'), 'http://example.com/rss');
    expect(p(''), isNull);
    expect(p('the daily'), isNull);
    expect(p('mailto:me@example.com'), isNull);
    expect(p('localhost'), isNull);
  });

  test('search text is a feed address only when it looks like one', () {
    expect(looksLikeFeedUrl('https://example.com/rss'), isTrue);
    expect(looksLikeFeedUrl('example.com/rss'), isTrue);
    expect(looksLikeFeedUrl('www.example.com'), isTrue);
    // A show name with a dot is a search.
    expect(looksLikeFeedUrl('Mr.Robot'), isFalse);
    expect(looksLikeFeedUrl('99% invisible'), isFalse);
  });
}
