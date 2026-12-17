import 'package:xml/xml.dart';

import '../domain/models.dart';

/// A parsed podcast feed.
class ParsedFeed {
  const ParsedFeed(this.podcast, this.episodes);
  final Podcast podcast;
  final List<Episode> episodes;
}

/// Parses an RSS 2.0 podcast feed (with the iTunes namespace extensions).
///
/// Items without an audio enclosure are skipped. Throws [FormatException] if
/// the document isn't an RSS feed.
ParsedFeed parseFeed(String xml, {required String feedUrl}) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } on XmlException catch (e) {
    throw FormatException('Not a valid feed: ${e.message}');
  }
  final channel = doc.findAllElements('channel').firstOrNull;
  if (channel == null) {
    throw const FormatException('Not an RSS feed (no <channel>)');
  }

  final channelArt =
      _itunes(channel, 'image')?.getAttribute('href') ??
      channel.getElement('image')?.getElement('url')?.innerText.trim();
  final podcast = Podcast(
    feedUrl: feedUrl,
    title: _text(channel, 'title') ?? 'Untitled podcast',
    author: _itunes(channel, 'author')?.innerText.trim() ?? '',
    description:
        _text(channel, 'description') ??
        _itunes(channel, 'summary')?.innerText.trim() ??
        '',
    artworkUrl: channelArt,
  );

  final episodes = <Episode>[];
  for (final item in channel.findElements('item')) {
    final enclosure = item.getElement('enclosure');
    final url = enclosure?.getAttribute('url');
    if (url == null || url.isEmpty) continue;
    final type = enclosure?.getAttribute('type') ?? '';
    if (type.isNotEmpty &&
        !type.startsWith('audio') &&
        !type.contains('mpeg')) {
      continue;
    }
    episodes.add(
      Episode(
        guid: _text(item, 'guid') ?? url,
        feedUrl: feedUrl,
        title: _text(item, 'title') ?? 'Untitled episode',
        audioUrl: url,
        published: parseRfc822(_text(item, 'pubDate')),
        duration: parseItunesDuration(_itunes(item, 'duration')?.innerText),
        description: _longest([_content(item), _text(item, 'description')]),
        artworkUrl: _itunes(item, 'image')?.getAttribute('href') ?? channelArt,
        chaptersUrl: _chaptersUrl(item),
      ),
    );
  }
  return ParsedFeed(podcast, episodes);
}

/// `<podcast:chapters url="…" type="application/json+chapters"/>`
/// (Podcasting 2.0). Other chapter formats are ignored.
String? _chaptersUrl(XmlElement item) {
  for (final e in item.childElements) {
    if (e.name.local != 'chapters') continue;
    final type = e.getAttribute('type') ?? '';
    final url = e.getAttribute('url');
    if (url != null &&
        url.isNotEmpty &&
        (type.isEmpty || type.contains('json'))) {
      return url;
    }
  }
  return null;
}

/// `content:encoded`: usually the full show notes.
String? _content(XmlElement item) {
  for (final e in item.childElements) {
    if (e.name.local == 'encoded' &&
        (e.name.prefix == 'content' ||
            e.name.namespaceUri?.contains('rss/1.0/modules/content') == true)) {
      final t = e.innerText.trim();
      return t.isEmpty ? null : t;
    }
  }
  return null;
}

String _longest(List<String?> texts) =>
    texts.fold('', (best, t) => t != null && t.length > best.length ? t : best);

String? _text(XmlElement parent, String name) {
  final t = parent.getElement(name)?.innerText.trim();
  return (t == null || t.isEmpty) ? null : t;
}

XmlElement? _itunes(XmlElement parent, String localName) {
  for (final e in parent.childElements) {
    if (e.name.local == localName &&
        (e.name.prefix == 'itunes' ||
            e.name.namespaceUri?.contains('itunes') == true)) {
      return e;
    }
  }
  return null;
}

/// `itunes:duration` is plain seconds or `[[h:]m:]s`.
Duration? parseItunesDuration(String? raw) {
  final s = raw?.trim();
  if (s == null || s.isEmpty) return null;
  final parts = s.split(':');
  var seconds = 0.0;
  for (final p in parts) {
    final v = double.tryParse(p);
    if (v == null) return null;
    seconds = seconds * 60 + v;
  }
  return Duration(milliseconds: (seconds * 1000).round());
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

final _rfc822 = RegExp(
  r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?',
);

/// Parses RFC 822 dates as used in RSS (`Mon, 05 Jun 2023 07:00:00 GMT`).
/// Returns `null` for anything unparseable rather than guessing.
DateTime? parseRfc822(String? raw) {
  if (raw == null) return null;
  final m = _rfc822.firstMatch(raw);
  if (m == null) return DateTime.tryParse(raw)?.toUtc();
  final month = _months[m.group(2)!.toLowerCase()];
  if (month == null) return null;
  var year = int.parse(m.group(3)!);
  if (year < 100) year += 2000;
  var t = DateTime.utc(
    year,
    month,
    int.parse(m.group(1)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6) ?? '0'),
  );
  final zone = m.group(7);
  if (zone != null && (zone.startsWith('+') || zone.startsWith('-'))) {
    final sign = zone.startsWith('-') ? -1 : 1;
    final offset = Duration(
      hours: int.parse(zone.substring(1, 3)),
      minutes: int.parse(zone.substring(3, 5)),
    );
    t = t.subtract(offset * sign);
  } else if (zone != null) {
    const zones = {
      'EST': -5,
      'EDT': -4,
      'CST': -6,
      'CDT': -5,
      'MST': -7,
      'MDT': -6,
      'PST': -8,
      'PDT': -7,
    };
    final h = zones[zone];
    if (h != null) t = t.subtract(Duration(hours: h));
  }
  return t;
}
