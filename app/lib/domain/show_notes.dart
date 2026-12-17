/// Show notes as plain text: feeds send HTML (often loose), and a full HTML
/// renderer would be the heaviest thing in the app for little gain.
library;

final _block = RegExp(
  r'<\s*(br|/p|/div|/ul|/ol|/h[1-6]|/tr|/blockquote)\b[^>]*>',
  caseSensitive: false,
);
final _item = RegExp(r'<\s*li\b[^>]*>', caseSensitive: false);
final _tag = RegExp(r'<[^>]*>');
final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);');
final _blankLines = RegExp(r'\n\s*\n(\s*\n)+');
final _spaces = RegExp(r'[ \t ]+');

const _named = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
};

/// [html] (or plain text) as readable text: paragraphs and list items on
/// their own lines, tags dropped, entities decoded.
String showNotesText(String html) {
  var s = html.replaceAll('\r', '');
  s = s.replaceAll(_block, '\n').replaceAll(_item, '\n• ');
  s = s.replaceAll(_tag, '');
  s = s.replaceAllMapped(_entity, (m) {
    final e = m[1]!;
    if (e.startsWith('#x') || e.startsWith('#X')) {
      return String.fromCharCode(int.parse(e.substring(2), radix: 16));
    }
    if (e.startsWith('#')) {
      return String.fromCharCode(int.parse(e.substring(1)));
    }
    return _named[e.toLowerCase()] ?? m[0]!;
  });
  s = s
      .split('\n')
      .map((l) => l.replaceAll(_spaces, ' ').trim())
      .join('\n')
      .replaceAll(_blankLines, '\n\n');
  return s.trim();
}

/// `(1:02:03)`, `12:34`, `[05:10]`: times in show notes.
final timestampPattern = RegExp(r'\b(?:(\d{1,2}):)?([0-5]?\d):([0-5]\d)\b');

/// The time [m] (a [timestampPattern] match) points at.
Duration timestampOf(Match m) => Duration(
  hours: int.parse(m[1] ?? '0'),
  minutes: int.parse(m[2]!),
  seconds: int.parse(m[3]!),
);
