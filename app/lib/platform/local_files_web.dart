import 'dart:io' show FileSystemException;
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Episodes live in the browser's Cache storage: every browser has it, it holds
/// large files, and it can be written as the download arrives.
Future<web.Cache> openEpisodeCache() =>
    web.window.caches.open('podfree-episodes').toDart;

/// The episode at [path], or null if it's gone (browsers may clear storage).
/// A blob refers to the stored data; it isn't read until it's used.
Future<web.Blob?> localBlob(String path) async {
  final cache = await openEpisodeCache();
  final res = await cache.match(path.toJS).toDart;
  return res == null ? null : await res.blob().toDart;
}

Future<web.Blob> _blob(String path) async =>
    await localBlob(path) ??
    (throw FileSystemException('No longer in browser storage', path));

Future<bool> localFileExists(String path) async {
  final cache = await openEpisodeCache();
  return await cache.match(path.toJS).toDart != null;
}

Future<int> localFileSize(String path) async => (await _blob(path)).size;

Future<Uint8List> readLocalFile(String path, int start, int length) async {
  final part = (await _blob(path)).slice(start, start + length);
  return (await part.arrayBuffer().toDart).toDart.asUint8List();
}

String? _playing;

/// An address for the audio element. Only the last one stays valid: each keeps
/// its episode's data alive.
Future<Uri> localFileUri(String path) async {
  final url = web.URL.createObjectURL(await _blob(path));
  if (_playing case final old?) web.URL.revokeObjectURL(old);
  _playing = url;
  return Uri.parse(url);
}
