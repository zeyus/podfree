/// In a browser only: `flutter test --platform chrome` with this file.
@TestOn('browser')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:podfree/playback/web_player.dart';

/// [seconds] of silence, as a WAV in a data address.
Uri _wav(int seconds) {
  const rate = 8000;
  final n = rate * seconds;
  final b = ByteData(44 + n);
  void tag(int at, String s) {
    for (final (i, c) in s.codeUnits.indexed) {
      b.setUint8(at + i, c);
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + n, Endian.little);
  tag(8, 'WAVEfmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate, Endian.little);
  b.setUint16(32, 1, Endian.little);
  b.setUint16(34, 8, Endian.little);
  tag(36, 'data');
  b.setUint32(40, n, Endian.little);
  final bytes = b.buffer.asUint8List()..fillRange(44, 44 + n, 128);
  return Uri.parse('data:audio/wav;base64,${base64Encode(bytes)}');
}

void main() {
  test('each episode plays its own audio', () async {
    useWebPlayer();
    final player = AudioPlayer(handleInterruptions: false);
    for (final seconds in [3, 7, 5]) {
      final d = await player.setAudioSource(
        AudioSource.uri(_wav(seconds)),
        initialPosition: const Duration(seconds: 1),
      );
      expect(d, Duration(seconds: seconds));
      expect(player.position, const Duration(seconds: 1));
    }
    await player.dispose();
  });
}
