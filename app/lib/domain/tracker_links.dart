/// Episode links often pass through listener-counting services first, each
/// with the next address written into its own:
/// `https://count.example/redirect.mp3/audio.example.org/show/ep.mp3`.
/// Blockers stop some of them, and most don't let web pages read the audio.
/// The address inside can be read without asking any of them.
library;

/// When to go straight to the podcast's host.
enum TrackerLinks {
  ifNeeded("Skip them if an episode won't load"),
  never('Never skip them'),
  always('Always skip them (not recommended)');

  const TrackerLinks(this.label);
  final String label;

  static TrackerLinks parse(String? name) =>
      values.where((v) => v.name == name).firstOrNull ?? ifNeeded;
}

/// The addresses to try for [url], in order: one, or two when it has a
/// tracking service in front. A guess can be wrong, so the other one is
/// always kept as the fallback.
List<String> linksToTry(String url, TrackerLinks mode) {
  if (mode == TrackerLinks.never) return [url];
  final direct = withoutTrackers(url);
  if (direct == null) return [url];
  return mode == TrackerLinks.always ? [direct, url] : [url, direct];
}

/// [url] with the services in front of the podcast's host removed, or null
/// if it doesn't carry another address (or hides it).
String? withoutTrackers(String url) {
  final start = Uri.tryParse(url);
  if (start == null || !start.hasAuthority) return null;
  var u = start;
  // Each step removes at least one host, so chains end quickly.
  for (var i = 0; i < 12; i++) {
    final next = _inner(u);
    if (next == null) break;
    u = next;
  }
  return identical(u, start) ? null : u.toString();
}

/// A host name: letters for its last part, so `redirect.mp3` isn't one.
final _host = RegExp(r'^[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}$');

/// Encoded, as `.../play/123/https%3A%2F%2Fhost%2Fpath`.
final _encoded = RegExp(r'/(https?)%3a%2f%2f', caseSensitive: false);

/// File types that look like the end of a host name.
const _files = {
  'aac', 'ogg', 'oga', 'opus', 'wav', 'flac', 'webm', 'mpeg', 'mpga', //
  'html', 'htm', 'php', 'asp', 'aspx', 'jsp', 'cgi', 'xml', 'rss', 'json',
  'js', 'txt',
};

Uri? _inner(Uri u) {
  final path = u.path; // still encoded
  final enc = _encoded.firstMatch(path);
  // Fail fast: another address needs a dot past the first character.
  if (enc == null && path.indexOf('.', 1) < 0) return null;
  final host = u.host.toLowerCase();
  // A host written plainly, with something after it to fetch.
  final limit = enc?.start ?? path.length;
  for (var at = 1; at < limit;) {
    var end = path.indexOf('/', at);
    if (end < 0) end = path.length;
    final s = path.substring(at, end).toLowerCase();
    if (end < path.length - 1 &&
        s.contains('.') &&
        s != host &&
        _host.hasMatch(s) &&
        !_files.contains(s.substring(s.lastIndexOf('.') + 1))) {
      final plain = path.substring(0, at).toLowerCase().endsWith('/http://');
      final query = u.hasQuery ? '?${u.query}' : '';
      return Uri.tryParse(
        '${plain ? 'http' : 'https'}://$s/${path.substring(end + 1)}$query',
      );
    }
    at = end + 1;
  }
  if (enc == null) return null;
  final inner = Uri.tryParse(
    Uri.decodeComponent(path.substring(enc.start + 1)),
  );
  return inner != null && inner.hasAuthority && inner.host != u.host
      ? inner
      : null;
}
