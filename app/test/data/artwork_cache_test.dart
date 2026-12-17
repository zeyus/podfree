import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:podfree/data/artwork_cache.dart';

void main() {
  late Directory dir;
  late int fetches;
  late ArtworkCache cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('podfree_art');
    fetches = 0;
    cache = ArtworkCache(
      Directory('${dir.path}/artwork'),
      maxBytes: 250,
      client: MockClient((r) async {
        fetches++;
        if (r.url.path == '/missing.jpg') return http.Response('', 404);
        return http.Response.bytes(List.filled(100, fetches), 200);
      }),
    );
  });
  tearDown(() => dir.delete(recursive: true));

  test('fetched once, then from disk; concurrent requests share it', () async {
    final both = await Future.wait([
      cache.get('https://x/a.jpg'),
      cache.get('https://x/a.jpg'),
    ]);
    expect(fetches, 1);
    expect(both[1], both[0]);
    expect(await cache.get('https://x/a.jpg'), both[0]);
    expect(fetches, 1);
    expect(cache.fileFor('https://x/a.jpg').existsSync(), isTrue);
  });

  test('failures are not cached', () async {
    await expectLater(cache.get('https://x/missing.jpg'), throwsException);
    expect(cache.fileFor('https://x/missing.jpg').existsSync(), isFalse);
  });

  test('evict refetches; trim keeps the newest within the limit', () async {
    await cache.get('https://x/a.jpg');
    await cache.evict('https://x/a.jpg');
    await cache.get('https://x/a.jpg');
    expect(fetches, 2);
    for (final n in ['b', 'c']) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await cache.get('https://x/$n.jpg');
    }
    await cache.trim(); // 300 bytes > 250: the oldest goes
    expect(cache.fileFor('https://x/a.jpg').existsSync(), isFalse);
    expect(cache.fileFor('https://x/c.jpg').existsSync(), isTrue);
  });
}
