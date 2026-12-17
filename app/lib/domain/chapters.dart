import 'dart:convert';
import 'dart:typed_data';

/// A chapter of an episode.
class Chapter {
  const Chapter({required this.start, required this.title, this.url});

  final Duration start;
  final String title;

  /// A link the chapter points to, if any.
  final String? url;

  @override
  bool operator ==(Object other) =>
      other is Chapter &&
      other.start == start &&
      other.title == title &&
      other.url == url;

  @override
  int get hashCode => Object.hash(start, title, url);

  @override
  String toString() => 'Chapter($start, $title)';
}

/// Index of the chapter playing at [position] (-1 before the first one).
/// [chapters] must be sorted by start.
int chapterAt(List<Chapter> chapters, Duration position) {
  var lo = 0, hi = chapters.length - 1, found = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (chapters[mid].start <= position) {
      found = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return found;
}

/// Sorted, without untitled duplicates at the same time; hidden chapters
/// (`toc: false`, used for artwork changes) are dropped.
List<Chapter> _tidy(Iterable<Chapter> raw) {
  final sorted = raw.toList()..sort((a, b) => a.start.compareTo(b.start));
  final out = <Chapter>[];
  for (final c in sorted) {
    if (out.isNotEmpty && out.last.start == c.start) continue;
    out.add(c);
  }
  return out;
}

/// Podcasting 2.0 JSON chapters (`application/json+chapters`).
/// Throws [FormatException] for anything else.
List<Chapter> parseJsonChapters(String body) {
  final Object? doc = jsonDecode(body);
  if (doc is! Map || doc['chapters'] is! List) {
    throw const FormatException('not a JSON chapters document');
  }
  return _tidy([
    for (final c in doc['chapters'] as List)
      if (c is Map && c['startTime'] is num && c['toc'] != false)
        Chapter(
          start: Duration(
            milliseconds: ((c['startTime'] as num) * 1000).round(),
          ),
          title: (c['title'] as String?)?.trim() ?? '',
          url: c['url'] as String?,
        ),
  ]);
}

/// Bytes worth reading from the start of a file for [id3Chapters]: the whole
/// ID3v2 tag, from its 10-byte header (0 when there's no tag).
int id3TagLength(Uint8List header) {
  if (header.length < 10 ||
      header[0] != 0x49 || // I
      header[1] != 0x44 || // D
      header[2] != 0x33) {
    return 0;
  }
  return 10 + _synchsafe(header, 6) + ((header[5] & 0x10) != 0 ? 10 : 0);
}

/// Chapters from an ID3v2.3/2.4 tag (`CHAP` frames with a `TIT2` title), as
/// written by most podcast tools into MP3s. [tag] starts at the file's first
/// byte. Returns an empty list when there are none.
List<Chapter> id3Chapters(Uint8List tag) {
  if (id3TagLength(tag) == 0) return const [];
  final major = tag[3];
  final flags = tag[5];
  // Tag-wide unsynchronisation (rare in podcasts) would need undoing first.
  if (major < 3 || major > 4 || (flags & 0x80) != 0) return const [];
  final end = (10 + _synchsafe(tag, 6)).clamp(0, tag.length);
  var p = 10;
  if ((flags & 0x40) != 0 && p + 4 <= end) {
    // Extended header: its size excludes itself in v2.3, includes it in v2.4.
    final size = major == 4 ? _synchsafe(tag, p) : _u32(tag, p) + 4;
    p += size;
  }
  final out = <Chapter>[];
  for (final (id, body) in _frames(tag, p, end, major)) {
    if (id == 'CHAP') {
      final c = _chap(tag, body.$1, body.$2, major);
      if (c != null) out.add(c);
    }
  }
  return _tidy(out);
}

Iterable<(String, (int, int))> _frames(
  Uint8List b,
  int p,
  int end,
  int major,
) sync* {
  while (p + 10 <= end) {
    if (b[p] == 0) return; // padding
    final id = String.fromCharCodes(b, p, p + 4);
    final size = major == 4 ? _synchsafe(b, p + 4) : _u32(b, p + 4);
    final start = p + 10;
    if (size <= 0 || start + size > end) return;
    yield (id, (start, start + size));
    p = start + size;
  }
}

Chapter? _chap(Uint8List b, int p, int end, int major) {
  // Element ID (null-terminated), start ms, end ms, start/end byte offsets.
  while (p < end && b[p] != 0) {
    p++;
  }
  p++;
  if (p + 16 > end) return null;
  final startMs = _u32(b, p);
  p += 16;
  String? title;
  String? url;
  for (final (id, (s, e)) in _frames(b, p, end, major)) {
    if (id == 'TIT2') title = _text(b, s, e);
    if (id == 'WXXX' && e > s) {
      // Encoding, description (in that encoding), then a Latin-1 URL.
      final enc = b[s];
      var q = s + 1;
      final wide = enc == 1 || enc == 2;
      while (q < e && !(b[q] == 0 && (!wide || (q + 1 < e && b[q + 1] == 0)))) {
        q += wide ? 2 : 1;
      }
      q += wide ? 2 : 1;
      if (q < e) url = latin1.decode(b.sublist(q, e)).replaceAll('\x00', '');
    }
  }
  return Chapter(
    start: Duration(milliseconds: startMs),
    title: title ?? '',
    url: (url == null || url.isEmpty) ? null : url,
  );
}

/// An ID3 text frame: an encoding byte, then the text.
String _text(Uint8List b, int s, int e) {
  if (e <= s) return '';
  final enc = b[s];
  final raw = b.sublist(s + 1, e);
  final text = switch (enc) {
    0 => latin1.decode(raw),
    3 => utf8.decode(raw, allowMalformed: true),
    _ => _utf16(raw, bigEndianDefault: enc == 2),
  };
  return text.replaceAll('\x00', '').trim();
}

String _utf16(Uint8List raw, {required bool bigEndianDefault}) {
  var big = bigEndianDefault;
  var i = 0;
  if (raw.length >= 2) {
    if (raw[0] == 0xFF && raw[1] == 0xFE) {
      big = false;
      i = 2;
    } else if (raw[0] == 0xFE && raw[1] == 0xFF) {
      big = true;
      i = 2;
    }
  }
  final units = <int>[];
  for (; i + 1 < raw.length; i += 2) {
    units.add(big ? (raw[i] << 8) | raw[i + 1] : raw[i] | (raw[i + 1] << 8));
  }
  return String.fromCharCodes(units);
}

int _u32(Uint8List b, int p) =>
    (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];

int _synchsafe(Uint8List b, int p) =>
    (b[p] << 21) | (b[p + 1] << 14) | (b[p + 2] << 7) | b[p + 3];
