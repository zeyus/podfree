import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/domain/chapters.dart';

/// An ID3v2 tag ([major] 3 or 4) holding CHAP frames.
Uint8List id3(List<(int, String, String?)> chapters, {int major = 4}) {
  List<int> size4(int n, {required bool synchsafe}) => synchsafe
      ? [(n >> 21) & 0x7f, (n >> 14) & 0x7f, (n >> 7) & 0x7f, n & 0x7f]
      : [(n >> 24) & 0xff, (n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff];
  List<int> frame(String id, List<int> body) => [
    ...ascii.encode(id),
    ...size4(body.length, synchsafe: major == 4),
    0,
    0,
    ...body,
  ];
  List<int> u32(int n) => size4(n, synchsafe: false);
  final frames = <int>[
    for (final (i, (ms, title, url)) in chapters.indexed)
      ...frame('CHAP', [
        ...ascii.encode('ch$i'),
        0,
        ...u32(ms),
        ...u32(ms + 1000),
        ...u32(0xffffffff),
        ...u32(0xffffffff),
        // UTF-16 with BOM, to exercise the decoder.
        ...frame('TIT2', [
          1,
          0xff,
          0xfe,
          for (final u in title.codeUnits) ...[u & 0xff, u >> 8],
        ]),
        if (url != null) ...frame('WXXX', [0, 0, ...latin1.encode(url)]),
      ]),
    ...frame('TIT2', [3, ...utf8.encode('Episode title')]),
  ];
  final body = [...frames, ...List.filled(64, 0)]; // padding
  return Uint8List.fromList([
    ...ascii.encode('ID3'),
    major,
    0,
    0,
    ...size4(body.length, synchsafe: true),
    ...body,
  ]);
}

void main() {
  test('JSON chapters: sorted, hidden ones dropped', () {
    final c = parseJsonChapters(
      jsonEncode({
        'version': '1.2.0',
        'chapters': [
          {'startTime': 95.5, 'title': 'Interview'},
          {'startTime': 0, 'title': 'Intro', 'url': 'https://x.example'},
          {'startTime': 50, 'title': 'Artwork only', 'toc': false},
          {'title': 'no start'},
        ],
      }),
    );
    expect(c, [
      const Chapter(
        start: Duration.zero,
        title: 'Intro',
        url: 'https://x.example',
      ),
      const Chapter(start: Duration(milliseconds: 95500), title: 'Interview'),
    ]);
    expect(() => parseJsonChapters('{"x": 1}'), throwsFormatException);
  });

  for (final major in [3, 4]) {
    test('ID3v2.$major CHAP frames', () {
      final tag = id3([
        (60000, 'Ünïcode news', null),
        (0, 'Cold open', 'https://show.example/ep'),
      ], major: major);
      expect(id3TagLength(tag.sublist(0, 10)), tag.length);
      expect(id3Chapters(tag), [
        const Chapter(
          start: Duration.zero,
          title: 'Cold open',
          url: 'https://show.example/ep',
        ),
        const Chapter(start: Duration(minutes: 1), title: 'Ünïcode news'),
      ]);
    });
  }

  test('no tag, no chapters', () {
    expect(id3TagLength(Uint8List(10)), 0);
    expect(id3Chapters(Uint8List.fromList([0xff, 0xfb, 0, 0])), isEmpty);
    expect(id3Chapters(id3(const [])), isEmpty);
  });

  test('chapterAt', () {
    const c = [
      Chapter(start: Duration(seconds: 10), title: 'a'),
      Chapter(start: Duration(seconds: 20), title: 'b'),
      Chapter(start: Duration(seconds: 30), title: 'c'),
    ];
    expect(chapterAt(c, const Duration(seconds: 5)), -1);
    expect(chapterAt(c, const Duration(seconds: 10)), 0);
    expect(chapterAt(c, const Duration(seconds: 29)), 1);
    expect(chapterAt(c, const Duration(hours: 1)), 2);
    expect(chapterAt(const [], Duration.zero), -1);
  });
}
