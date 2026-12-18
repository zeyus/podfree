import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../domain/models.dart';
import '../platform/background.dart';
import '../platform/browser.dart';
import 'database.dart';
import 'podcast_search.dart';
import 'rss_parser.dart';

/// What a feed fetch changed.
class FeedUpdate {
  const FeedUpdate(
    this.podcast,
    this.newGuids, {
    required this.firstTime,
    this.restored = false,
  });
  final Podcast podcast;

  /// Episodes not seen before (on a first subscription: just the latest).
  final List<String> newGuids;
  final bool firstTime;

  /// The first fetch since the podcast was restored from a backup.
  final bool restored;
}

/// Subscriptions and feed refreshes.
class PodcastRepository {
  PodcastRepository({
    required this.db,
    required http.Client client,
    PodcastSearch? search,
  }) : _client = client,
       search = search ?? PodcastSearch(client);

  final AppDatabase db;
  final http.Client _client;
  final PodcastSearch search;

  /// Follows a podcast (fetches and stores its feed).
  Future<Podcast> subscribe(String feedUrl, {String? artworkFallback}) async =>
      (await update(feedUrl, artworkFallback: artworkFallback)).podcast;

  /// Fetches and stores a feed; says which episodes are new. Used for
  /// subscribing and refreshing alike.
  Future<FeedUpdate> update(String feedUrl, {String? artworkFallback}) async {
    final uri = Uri.parse(feedUrl);
    final http.Response res;
    try {
      res = await _client.get(loadable(uri));
    } on http.ClientException {
      if (kIsWeb) throw const BlockedByBrowserException();
      rethrow;
    }
    if (res.statusCode != 200) {
      throw http.ClientException(
        'Feed unavailable (HTTP ${res.statusCode})',
        uri,
      );
    }
    // Big feeds (thousands of items) take a noticeable time to parse: keep it
    // off the UI isolate. Decoding the body happens there too.
    final bytes = res.bodyBytes;
    final charset = res.headers['content-type'];
    final parsed = await _parseInBackground(bytes, charset, feedUrl);
    final row = await db.podcastRow(feedUrl);
    final known = row != null;
    // Restored from a backup: what the feed has beyond that isn't news.
    final restored = known && row.refreshedAt == null;
    final before = known ? await db.guidsOf(feedUrl) : const <String>{};
    final podcast = parsed.podcast.copyWith(
      artworkUrl: parsed.podcast.artworkUrl ?? artworkFallback,
    );
    await db.upsertPodcast(podcast);
    await db.upsertEpisodes(parsed.episodes, markNew: !restored);
    if (restored) {
      return FeedUpdate(podcast, const [], firstTime: false, restored: true);
    }
    // A new subscription shouldn't flood "New" with the back catalogue: only
    // its latest episode counts as new.
    final List<String> fresh;
    if (known) {
      fresh = [
        for (final e in parsed.episodes)
          if (!before.contains(e.guid)) e.guid,
      ];
    } else {
      await db.keepLatestNew(feedUrl);
      fresh = [for (final r in await db.newestUnplayed(feedUrl, 1)) r.guid];
    }
    return FeedUpdate(podcast, fresh, firstTime: !known);
  }

  Future<FeedUpdate> refresh(String feedUrl) => update(feedUrl);

  Future<void> unsubscribe(String feedUrl) => db.deletePodcast(feedUrl);
}

/// Decodes a feed body: the charset from the `Content-Type` header, else UTF-8
/// (what nearly every feed is, and the XML default).
String _decode(List<int> bytes, String? contentType) {
  final cs = contentType == null
      ? null
      : RegExp(
          r'charset=([\w-]+)',
          caseSensitive: false,
        ).firstMatch(contentType)?.group(1)?.toLowerCase();
  if (cs == 'iso-8859-1' || cs == 'latin1') return latin1.decode(bytes);
  return utf8.decode(bytes, allowMalformed: true);
}

/// Top-level, so the isolate closure captures only its arguments.
Future<ParsedFeed> _parseInBackground(
  List<int> bytes,
  String? contentType,
  String feedUrl,
) => runInBackground(
  () => parseFeed(_decode(bytes, contentType), feedUrl: feedUrl),
);
