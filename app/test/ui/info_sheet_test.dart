import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/ui/info_sheet.dart';

void main() {
  test('sniffs the container a download starts with', () {
    List<int> b(String s) => s.codeUnits;
    // ID3v2.4 with a 5.7 MB tag (cover art), as served by some hosts.
    expect(
      sniffFormat([0x49, 0x44, 0x33, 4, 0, 0, 0x02, 0x5e, 0x12, 0x37]),
      'ID3v2.4 tag (5 MB), then audio (usually MP3)',
    );
    expect(sniffFormat([0xff, 0xfb, 0x90, 0x64]), 'MPEG audio (MP3)');
    expect(sniffFormat([0xff, 0xf1, 0x50, 0x80]), 'AAC (ADTS)');
    expect(sniffFormat([0, 0, 0, 0x20, ...b('ftypM4A ')]), 'MP4/M4A (M4A )');
    expect(sniffFormat(b('OggS\x00\x02')), 'Ogg (Opus or Vorbis)');
    expect(sniffFormat([0x1a, 0x45, 0xdf, 0xa3]), 'Matroska/WebM');
    expect(sniffFormat(b('<!DOCTYPE html>')), 'Text/HTML (not audio)');
  });
}
