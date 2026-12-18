import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/tracker_links.dart';

// Made-up hosts, in the shapes real episode links have.
void main() {
  group('withoutTrackers', () {
    test('a chain of counting services', () {
      expect(
        withoutTrackers(
          'https://one.example/e/35/two.example/m/three.example/p/AB12C/'
          'audio.example.org/secure/show/Ep_5.mp3?dest-id=518557',
        ),
        'https://audio.example.org/secure/show/Ep_5.mp3?dest-id=518557',
      );
    });

    test('an id or file name that looks a bit like a host', () {
      expect(
        withoutTrackers(
          'https://www.count.example/pts/redirect.mp3/cdn.example.net/ep.mp3',
        ),
        'https://cdn.example.net/ep.mp3',
      );
      expect(
        withoutTrackers(
          'https://op.example/e/,pg=7d5a1b2c/media.example.com/a/b.m4a',
        ),
        'https://media.example.com/a/b.m4a',
      );
    });

    test('with a scheme written in', () {
      expect(
        withoutTrackers(
          'https://c.example/redirect.mp3/http://old.example/x.mp3',
        ),
        'http://old.example/x.mp3',
      );
      expect(
        withoutTrackers('https://c.example/r/https://new.example/x.mp3'),
        'https://new.example/x.mp3',
      );
    });

    test('an encoded address', () {
      expect(
        withoutTrackers(
          'https://host.example/s/1a2b/podcast/play/8920/'
          'https%3A%2F%2Fd1.cdn.example%2Fstaging%2F2026-11-3%2Fab.mp3',
        ),
        'https://d1.cdn.example/staging/2026-11-3/ab.mp3',
      );
      expect(
        withoutTrackers(
          'https://c.example/e/https%3A%2F%2Fd1.cdn.example%2Fab.mp3%3Fx%3D1',
        ),
        'https://d1.cdn.example/ab.mp3?x=1',
      );
    });

    test('links without another address are left alone', () {
      for (final url in [
        'https://audio.example.org/secure/show/Ep_5.mp3',
        'https://cdn.example.net/shows/89156/items/44116337/ep.mp3',
        'https://count.example/track/AB12C', // the address is hidden
        'https://cdn.example.net/index.php/feed/ep.mp3', // a page, not a host
        'https://cdn.example.net/file.ogg/ep.mp3',
        'https://cdn.example.net/files/cdn.example.net', // nothing after it
        'https://cdn.example.net/cdn.example.net/ep.mp3', // its own host
        'not a link',
        '',
      ]) {
        expect(withoutTrackers(url), isNull, reason: url);
      }
    });
  });

  test('linksToTry keeps the other address as a fallback', () {
    const url = 'https://count.example/e/cdn.example.net/ep.mp3';
    const direct = 'https://cdn.example.net/ep.mp3';
    expect(linksToTry(url, TrackerLinks.ifNeeded), [url, direct]);
    expect(linksToTry(url, TrackerLinks.always), [direct, url]);
    expect(linksToTry(url, TrackerLinks.never), [url]);
    expect(linksToTry(direct, TrackerLinks.always), [direct]);
    expect(TrackerLinks.parse(null), TrackerLinks.ifNeeded);
    expect(TrackerLinks.parse('always'), TrackerLinks.always);
  });
}
