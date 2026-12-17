import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../domain/chapters.dart';
import '../domain/models.dart';
import '../platform/background.dart';
import '../platform/local_files.dart';

/// Finds an episode's chapters: the feed's JSON chapters first, else the ID3
/// chapters inside the downloaded file. Parsing runs off the UI isolate;
/// results are kept for the session.
class ChapterLoader {
  ChapterLoader({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final _cache = <String, List<Chapter>>{};

  /// The largest ID3 tag read (embedded artwork can make tags big).
  static const maxTagBytes = 16 << 20;

  Future<List<Chapter>> load(Episode e) async {
    final key = '${e.feedUrl}\n${e.guid}\n${e.localPath}';
    final hit = _cache[key];
    if (hit != null) return hit;
    var chapters = const <Chapter>[];
    final url = e.chaptersUrl;
    if (url != null) chapters = await _fromJson(url);
    final path = e.localPath;
    if (chapters.isEmpty && path != null) chapters = await fromFile(path);
    return _cache[key] = chapters;
  }

  Future<List<Chapter>> _fromJson(String url) async {
    try {
      final res = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return const [];
      final body = res.body;
      return await _parseJson(body);
    } on Object {
      return const []; // chapters are a nicety; never fail playback over them
    }
  }

  /// ID3 chapters of a local file (read and parsed on a background isolate).
  static Future<List<Chapter>> fromFile(String path) =>
      kIsWeb ? _fromStorage(path) : _fromDisk(path);

  static Future<List<Chapter>> _fromStorage(String path) async {
    try {
      final len = id3TagLength(await readLocalFile(path, 0, 10));
      if (len == 0 || len > maxTagBytes) return const [];
      return id3Chapters(await readLocalFile(path, 0, len));
    } on Object {
      return const [];
    }
  }

  static Future<List<Chapter>> _fromDisk(String path) => Isolate.run(() {
    try {
      final f = File(path).openSync();
      try {
        final header = f.readSync(10);
        final len = id3TagLength(header);
        if (len == 0 || len > maxTagBytes) return const <Chapter>[];
        f.setPositionSync(0);
        return id3Chapters(Uint8List.fromList(f.readSync(len)));
      } finally {
        f.closeSync();
      }
    } on Object {
      return const <Chapter>[];
    }
  });

  void dispose() => _client.close();
}

/// Top-level, so the isolate closure captures only the body.
Future<List<Chapter>> _parseJson(String body) =>
    runInBackground(() => parseJsonChapters(body));
