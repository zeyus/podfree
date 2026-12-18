import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:http/http.dart' as http;

import '../domain/search_directory.dart';

/// A podcast found through search.
class PodcastSearchResult {
  const PodcastSearchResult({
    required this.title,
    required this.author,
    required this.feedUrl,
    this.artworkUrl,
  });

  final String title;
  final String author;
  final String feedUrl;
  final String? artworkUrl;
}

/// A search that can't be made as things are set up: says what to change.
class SearchSetupException implements Exception {
  const SearchSetupException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A Podcast Index API key and its secret (free, per person).
typedef PodcastIndexKey = ({String key, String secret});

/// Podcast search in one of the [SearchDirectory]s. There's no common
/// standard: each has its own request and answer.
class PodcastSearch {
  PodcastSearch(this._client);
  final http.Client _client;

  Future<List<PodcastSearchResult>> search(
    String term, {
    SearchDirectory directory = SearchDirectory.itunes,
    PodcastIndexKey? podcastIndexKey,
    int limit = 25,
  }) async {
    final q = term.trim();
    if (q.isEmpty) return const [];
    return switch (directory) {
      SearchDirectory.itunes => _itunes(q, limit),
      SearchDirectory.fyyd => _fyyd(q, limit),
      SearchDirectory.gpodder => _gpodder(q, limit),
      SearchDirectory.podcastIndex => _podcastIndex(q, limit, podcastIndexKey),
    };
  }

  Future<Object?> _get(Uri uri, [Map<String, String>? headers]) async {
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw http.ClientException('The directory refused the search', uri);
    }
    if (res.statusCode != 200) {
      throw http.ClientException('Search failed (HTTP ${res.statusCode})', uri);
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  /// Every value as text or null: directories differ (fyyd sends numbers as
  /// strings, some send `null`).
  static String? _text(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;

  static List<Map<String, Object?>> _list(Object? v) => [
    if (v is List)
      for (final x in v)
        if (x is Map<String, Object?>) x,
  ];

  static List<PodcastSearchResult> _results(
    Iterable<Map<String, Object?>> items, {
    required String feed,
    required List<String> title,
    required String author,
    required List<String> artwork,
  }) => [
    for (final r in items)
      if (_text(r[feed]) case final url?)
        PodcastSearchResult(
          title: title.map((k) => _text(r[k])).nonNulls.firstOrNull ?? url,
          author: _text(r[author]) ?? '',
          feedUrl: url,
          artworkUrl: artwork.map((k) => _text(r[k])).nonNulls.firstOrNull,
        ),
  ];

  /// Free, no key, covers almost every public podcast.
  Future<List<PodcastSearchResult>> _itunes(String q, int limit) async {
    final body = await _get(
      Uri.https('itunes.apple.com', '/search', {
        'term': q,
        'media': 'podcast',
        'entity': 'podcast',
        'limit': '$limit',
      }),
    );
    return _results(
      _list(body is Map ? body['results'] : null),
      feed: 'feedUrl',
      title: ['collectionName', 'trackName'],
      author: 'artistName',
      artwork: ['artworkUrl600', 'artworkUrl100'],
    );
  }

  /// An open directory; searching needs no key. `term` also finds the shows
  /// that only mention it, after those named so.
  Future<List<PodcastSearchResult>> _fyyd(String q, int limit) async {
    final body = await _get(
      Uri.https('api.fyyd.de', '/0.2/search/podcast', {
        'term': q,
        'count': '$limit',
      }),
    );
    return _results(
      _list(body is Map ? body['data'] : null),
      feed: 'xmlURL',
      title: ['title'],
      author: 'author',
      artwork: ['imgURL', 'layoutImageURL', 'smallImageURL'],
    );
  }

  /// The directory behind gpodder.net's sync; no key. It always answers with
  /// its own number of results, most followed first, and keeps a show's old
  /// addresses as more shows: only the first of each is kept.
  Future<List<PodcastSearchResult>> _gpodder(String q, int limit) async {
    final body = await _get(Uri.https('gpodder.net', '/search.json', {'q': q}));
    final seen = <(String, String)>{};
    return _results(
          _list(body),
          feed: 'url',
          title: ['title'],
          author: 'author',
          artwork: ['logo_url', 'scaled_logo_url'],
        )
        .where((r) => seen.add((r.title.toLowerCase(), r.author.toLowerCase())))
        .take(limit)
        .toList();
  }

  /// The open podcast index. Each person gets a free key; requests are signed
  /// with its secret. Its server doesn't let web pages send that, so the web
  /// version can't use it.
  Future<List<PodcastSearchResult>> _podcastIndex(
    String q,
    int limit,
    PodcastIndexKey? key,
  ) async {
    if (kIsWeb) {
      throw const SearchSetupException(
        "Podcast Index can't be searched from a browser. Choose another "
        'directory in Settings → Podcast search.',
      );
    }
    if (key == null || key.key.isEmpty || key.secret.isEmpty) {
      throw const SearchSetupException(
        'Podcast Index needs your key: add it in Settings → Podcast search.',
      );
    }
    final body = await _get(
      Uri.https('api.podcastindex.org', '/api/1.0/search/byterm', {
        'q': q,
        'max': '$limit',
      }),
      podcastIndexHeaders(key, DateTime.now()),
    );
    return _results(
      _list(body is Map ? body['feeds'] : null),
      feed: 'url',
      title: ['title'],
      author: 'author',
      artwork: ['artwork', 'image'],
    );
  }

  /// The signed headers: a SHA-1 of key, secret and time, as lower-case hex.
  @visibleForTesting
  static Map<String, String> podcastIndexHeaders(
    PodcastIndexKey key,
    DateTime now,
  ) {
    final date = '${now.millisecondsSinceEpoch ~/ 1000}';
    return {
      'User-Agent': 'Podfree',
      'X-Auth-Key': key.key,
      'X-Auth-Date': date,
      'Authorization':
          '${sha1.convert(utf8.encode('${key.key}${key.secret}$date'))}',
    };
  }
}
