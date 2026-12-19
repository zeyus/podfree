import 'dart:convert';

/// A newer version of the app, with the file for this device.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.url,
    required this.size,
    required this.sha256,
    this.notes = '',
  });

  /// "1.2.3"
  final String version;
  final String url;

  /// Of the file, in bytes.
  final int size;

  /// Of the file, as lowercase hex.
  final String sha256;

  /// What's new, as in the changelog.
  final String notes;

  /// The release in an answer of GitHub's `releases/latest`, with its APK for
  /// [abi] ("arm64-v8a"). Null if it has none: perhaps it's still being made.
  static AppUpdate? fromRelease(Map<String, Object?> release, String abi) {
    final version = _parse(release['tag_name']);
    final assets = release['assets'];
    if (version == null || assets is! List) return null;
    for (final a in assets) {
      if (a
          case {
            'name': final String name,
            'browser_download_url': final String url,
            'size': final int size,
            'digest': final String digest,
          }
          when name.endsWith('-android-$abi.apk') &&
              digest.startsWith('sha256:')) {
        return AppUpdate(
          version: version.join('.'),
          url: url,
          size: size,
          sha256: digest.substring('sha256:'.length).toLowerCase(),
          notes: _notes(release['body']),
        );
      }
    }
    return null;
  }

  /// The changelog's section, without the line about how to install each file
  /// (added by release.yml).
  static String _notes(Object? body) => body is! String
      ? ''
      : body
            .split('\n')
            .map((l) => l.trimRight())
            .where((l) => !l.startsWith('How to install each file:'))
            .map((l) => l.startsWith('- ') ? '• ${l.substring(2)}' : l)
            .join('\n')
            .trim();

  /// Whether this is a later version than [installed].
  bool isNewerThan(String installed) {
    final a = _parse(version), b = _parse(installed);
    if (a == null || b == null) return false;
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }

  static final _version = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$');

  static List<int>? _parse(Object? v) {
    final m = v is String ? _version.firstMatch(v) : null;
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
  }

  String encode() => jsonEncode({
    'version': version,
    'url': url,
    'size': size,
    'sha256': sha256,
    'notes': notes,
  });

  static AppUpdate? decode(String s) {
    if (s.isEmpty) return null;
    try {
      if (jsonDecode(s) case {
        'version': final String version,
        'url': final String url,
        'size': final int size,
        'sha256': final String sha256,
        'notes': final String notes,
      }) {
        return AppUpdate(
          version: version,
          url: url,
          size: size,
          sha256: sha256,
          notes: notes,
        );
      }
    } on FormatException {
      // Not ours; the next check finds it again.
    }
    return null;
  }
}
