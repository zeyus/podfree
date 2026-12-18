import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podfree/data/podcast_search.dart';
import 'package:podfree/domain/search_directory.dart';
import 'package:podfree/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Uri asked;
  late Map<String, String> headers;
  PodcastSearch answering(Object body, {int status = 200}) => PodcastSearch(
    MockClient((req) async {
      asked = req.url;
      headers = req.headers;
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    }),
  );
  List<(String, String, String, String?)> rows(List<PodcastSearchResult> r) => [
    for (final x in r) (x.title, x.author, x.feedUrl, x.artworkUrl),
  ];

  test('iTunes', () async {
    final s = answering({
      'results': [
        {
          'collectionName': 'Show',
          'artistName': 'Host',
          'feedUrl': 'https://a.example/rss',
          'artworkUrl600': 'https://a.example/600.jpg',
          'artworkUrl100': 'https://a.example/100.jpg',
        },
        {'collectionName': 'No feed'},
      ],
    });
    expect(rows(await s.search(' show ')), [
      ('Show', 'Host', 'https://a.example/rss', 'https://a.example/600.jpg'),
    ]);
    expect(asked.host, 'itunes.apple.com');
    expect(asked.queryParameters['term'], 'show');
  });

  test('fyyd: numbers as text, missing parts', () async {
    final s = answering({
      'status': 1,
      'data': [
        {
          'title': 'Söndag',
          'id': '91440',
          'xmlURL': 'https://b.example/feed',
          'imgURL': null,
          'layoutImageURL': 'https://img.example/l.png',
          'author': null,
        },
        {'title': 'Gone', 'xmlURL': ''},
      ],
    });
    expect(
      rows(await s.search('x', directory: SearchDirectory.fyyd, limit: 7)),
      [('Söndag', '', 'https://b.example/feed', 'https://img.example/l.png')],
    );
    expect(asked.host, 'api.fyyd.de');
    expect(asked.queryParameters, {'term': 'x', 'count': '7'});
  });

  test('gpodder.net: a bare list, once per show, cut to the limit', () async {
    final s = answering([
      for (final url in ['http://old.example/feed', 'https://new.example/feed'])
        {'url': url, 'title': 'Twice', 'author': 'A'},
      for (var i = 0; i < 30; i++)
        {
          'url': 'http://c.example/$i',
          'title': 'T$i',
          'author': 'A',
          'logo_url': 'http://c.example/$i.jpg',
        },
    ]);
    final r = await s.search('x', directory: SearchDirectory.gpodder, limit: 5);
    expect(r, hasLength(5));
    expect(rows(r).first, ('Twice', 'A', 'http://old.example/feed', null));
    expect(rows(r)[1], (
      'T0',
      'A',
      'http://c.example/0',
      'http://c.example/0.jpg',
    ));
    expect(asked.toString(), 'https://gpodder.net/search.json?q=x');
  });

  group('Podcast Index', () {
    test('needs a key, and says where to add it', () async {
      final s = answering({'feeds': <Object>[]});
      await expectLater(
        s.search('x', directory: SearchDirectory.podcastIndex),
        throwsA(isA<SearchSetupException>()),
      );
    });

    test('signed request', () async {
      final s = answering({
        'status': 'true',
        'feeds': [
          {
            'title': 'Show',
            'url': 'https://d.example/rss',
            'author': 'Host',
            'image': 'https://d.example/i.jpg',
            'artwork': '',
          },
        ],
      });
      expect(
        rows(
          await s.search(
            'x',
            directory: SearchDirectory.podcastIndex,
            podcastIndexKey: (key: 'K', secret: 'S'),
          ),
        ),
        [('Show', 'Host', 'https://d.example/rss', 'https://d.example/i.jpg')],
      );
      expect(asked.path, '/api/1.0/search/byterm');
      expect(headers['X-Auth-Key'], 'K');
      expect(headers['User-Agent'], 'Podfree');
    });

    test('the signature: SHA-1 of key, secret and time, in hex', () {
      final h = PodcastSearch.podcastIndexHeaders((
        key: 'ABC',
        secret: 'xyz',
      ), DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000 + 999));
      expect(h['X-Auth-Date'], '1700000000');
      expect(h['Authorization'], 'c75a644d8a27f76ef1d73829fc3a4e9a8c09eda3');
    });

    test('a refused key is an error', () async {
      final s = answering({'description': 'no'}, status: 401);
      await expectLater(
        s.search(
          'x',
          directory: SearchDirectory.podcastIndex,
          podcastIndexKey: (key: 'K', secret: 'S'),
        ),
        throwsA(isA<http.ClientException>()),
      );
    });
  });

  test('the directory is backed up, the key is not', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load(testing: true);
    addTearDown(settings.dispose);
    await settings.setSearchDirectory(SearchDirectory.podcastIndex);
    await settings.setPodcastIndexKey((key: ' K ', secret: 'S'));
    expect(settings.podcastIndexKey, (key: 'K', secret: 'S'));
    final b = settings.toBackup();
    expect(b['feeds.searchDirectory'], 'podcastIndex');
    expect(b.keys.where((k) => k.contains('podcastIndex')), isEmpty);
    expect(await settings.restoreBackup({'feeds.searchDirectory': 'nowhere'}), [
      'feeds.searchDirectory',
    ]);
    await settings.setPodcastIndexKey(null);
    expect(settings.podcastIndexKey, isNull);
  });
}
