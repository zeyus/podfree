import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:just_audio_web/just_audio_web.dart';

/// Call before the first player is made.
void useWebPlayer() => JustAudioPlatform.instance = _Plugin();

class _Plugin extends JustAudioPlugin {
  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async =>
      players[request.id] = _Player(id: request.id);
}

/// just_audio_web (0.4.16) keeps every source by its id, and just_audio loads
/// everything as one playlist with the same id: whatever was loaded second
/// played the first one's audio. Here a load always uses what it was given.
/// (Still one audio element, so browsers let the next episode start by itself.)
class _Player extends Html5AudioPlayer {
  _Player({required super.id});

  @override
  AudioSourcePlayer getAudioSource(AudioSourceMessage audioSourceMessage) =>
      decodeAudioSource(audioSourceMessage);
}
