import 'package:xml/xml.dart';

/// A podcast in an OPML file.
class OpmlFeed {
  const OpmlFeed(this.url, {this.title});
  final String url;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is OpmlFeed && other.url == url && other.title == title;

  @override
  int get hashCode => Object.hash(url, title);

  @override
  String toString() => 'OpmlFeed($url, $title)';
}

/// The feeds in an OPML subscription list, in order, without duplicates.
/// Folders (nested outlines) are flattened. Throws [FormatException] when it
/// isn't OPML.
List<OpmlFeed> parseOpml(String text) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } on XmlException catch (e) {
    throw FormatException('Not an OPML file: ${e.message}');
  }
  final root = doc.rootElement;
  if (root.name.local.toLowerCase() != 'opml') {
    throw const FormatException('Not an OPML file');
  }
  final seen = <String>{};
  final feeds = <OpmlFeed>[];
  for (final o in root.findAllElements('outline')) {
    // Apps differ in attribute case (xmlUrl, xmlurl, url).
    String? attr(String name) {
      for (final a in o.attributes) {
        if (a.name.local.toLowerCase() == name) return a.value.trim();
      }
      return null;
    }

    final url = attr('xmlurl') ?? (attr('type') == 'rss' ? attr('url') : null);
    if (url == null || url.isEmpty) continue;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.scheme.startsWith('http')) {
      continue;
    }
    if (!seen.add(url)) continue;
    final title = attr('title') ?? attr('text');
    feeds.add(OpmlFeed(url, title: (title?.isEmpty ?? true) ? null : title));
  }
  return feeds;
}

/// An OPML 2.0 subscription list.
String buildOpml(List<OpmlFeed> feeds, {DateTime? created}) {
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element(
    'opml',
    attributes: {'version': '2.0'},
    nest: () {
      b.element(
        'head',
        nest: () {
          b.element('title', nest: 'Podfree subscriptions');
          b.element(
            'dateCreated',
            nest: _rfc822((created ?? DateTime.now()).toUtc()),
          );
        },
      );
      b.element(
        'body',
        nest: () {
          for (final f in feeds) {
            b.element(
              'outline',
              attributes: {
                'type': 'rss',
                'text': f.title ?? f.url,
                if (f.title != null) 'title': f.title!,
                'xmlUrl': f.url,
              },
            );
          }
        },
      );
    },
  );
  return b.buildDocument().toXmlString(pretty: true, indent: '  ');
}

String _rfc822(DateTime t) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[t.weekday - 1]}, ${two(t.day)} ${months[t.month - 1]} '
      '${t.year} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} GMT';
}
