import 'dart:convert';

import 'package:http/http.dart' as http;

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

/// Podcast search via the iTunes Search API (free, no key, covers almost every
/// public podcast).
class ItunesSearch {
  ItunesSearch(this._client);
  final http.Client _client;

  Future<List<PodcastSearchResult>> search(
    String term, {
    int limit = 25,
  }) async {
    final q = term.trim();
    if (q.isEmpty) return const [];
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': q,
      'media': 'podcast',
      'entity': 'podcast',
      'limit': '$limit',
    });
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw http.ClientException('Search failed (HTTP ${res.statusCode})', uri);
    }
    final results =
        (jsonDecode(res.body) as Map<String, dynamic>)['results']
            as List<dynamic>? ??
        const [];
    return [
      for (final r in results.cast<Map<String, dynamic>>())
        if (r['feedUrl'] is String)
          PodcastSearchResult(
            title: (r['collectionName'] ?? r['trackName'] ?? '') as String,
            author: (r['artistName'] ?? '') as String,
            feedUrl: r['feedUrl'] as String,
            artworkUrl: (r['artworkUrl600'] ?? r['artworkUrl100']) as String?,
          ),
    ];
  }
}
