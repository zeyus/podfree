import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Podcast and episode artwork on disk: fetched once, then read from the file
/// (lists, player, and offline). One file per URL; the oldest files go when
/// the cache passes [maxBytes].
class ArtworkCache {
  ArtworkCache(this.dir, {http.Client? client, this.maxBytes = 150 << 20})
    : _client = client ?? http.Client();

  /// Set at startup; null in tests (artwork then loads from the network).
  static ArtworkCache? instance;

  final Directory dir;
  final int maxBytes;
  final http.Client _client;
  final _inFlight = <String, Future<Uint8List>>{};

  static const _timeout = Duration(seconds: 20);

  File fileFor(String url) =>
      File('${dir.path}/${sha1.convert(utf8.encode(url))}');

  /// The image's bytes, from disk if there, else fetched (and kept).
  Future<Uint8List> get(String url) => _inFlight[url] ??= _get(url)
      // A block body: returning the removed future would make whenComplete
      // wait for itself.
      .whenComplete(() {
        _inFlight.remove(url);
      });

  Future<Uint8List> _get(String url) async {
    final f = fileFor(url);
    try {
      return await f.readAsBytes();
    } on FileSystemException {
      // Not cached yet.
    }
    final res = await _client.get(Uri.parse(url)).timeout(_timeout);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    }
    final bytes = res.bodyBytes;
    // Write to a temporary name first, so a crash never leaves half a file.
    final tmp = File('${f.path}.part');
    await dir.create(recursive: true);
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
    return bytes;
  }

  /// A cached file that didn't decode: drop it, so the next try refetches.
  Future<void> evict(String url) async {
    try {
      await fileFor(url).delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  /// Bytes on disk.
  Future<int> sizeBytes() async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final e in dir.list()) {
      if (e is File) total += (await e.stat()).size;
    }
    return total;
  }

  /// Empties the cache (images are fetched again when shown).
  Future<void> clear() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// Deletes the oldest files until the cache fits in [maxBytes].
  Future<void> trim() async {
    if (!await dir.exists()) return;
    final files = <(File, FileStat)>[];
    await for (final e in dir.list()) {
      if (e is File) files.add((e, await e.stat()));
    }
    var total = files.fold<int>(0, (s, f) => s + f.$2.size);
    if (total <= maxBytes) return;
    files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (f, st) in files) {
      if (total <= maxBytes) break;
      try {
        await f.delete();
        total -= st.size;
      } on FileSystemException {
        // In use or gone.
      }
    }
  }
}
