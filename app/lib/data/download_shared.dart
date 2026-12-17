import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../domain/models.dart';

/// Lets at most `max()` jobs per host run at once; the rest wait their turn.
class HostLimiter {
  HostLimiter(this.max);

  final int Function() max;
  final _running = <String, int>{};
  final _waiting = <String, List<Completer<void>>>{};

  int running(String host) => _running[host] ?? 0;

  Future<void> acquire(String host) async {
    while (running(host) >= max().clamp(1, 10)) {
      final c = Completer<void>();
      (_waiting[host] ??= []).add(c);
      await c.future;
    }
    _running[host] = running(host) + 1;
  }

  void release(String host) {
    _running[host] = running(host) - 1;
    final next = _waiting[host];
    if (next != null && next.isNotEmpty) next.removeAt(0).complete();
  }
}

/// Progress of one download, `0..1`, or `null` when none is running.
typedef DownloadProgress = Map<String, double>;

/// An episode's identity as one string, for progress maps and file names.
String downloadKey(Episode e) => '${e.feedUrl}\n${e.guid}';

/// What to say when a download failed. On the web it's usually for good.
const downloadFailed = kIsWeb
    ? 'Download failed. This podcast\'s host may not let browsers save '
          'episodes; you can still play it.'
    : 'Download failed';

/// The stored file's name: unique per episode, with the audio's extension.
String episodeFileName(Episode e) {
  final ext = _extension(e.audioUrl);
  return '${sha1.convert(utf8.encode(downloadKey(e)))}$ext';
}

String _extension(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final dot = path.lastIndexOf('.');
  final ext = dot >= 0 ? path.substring(dot).toLowerCase() : '';
  return const {'.mp3', '.m4a', '.aac', '.ogg', '.opus', '.wav'}.contains(ext)
      ? ext
      : '.mp3';
}
