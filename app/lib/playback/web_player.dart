/// The audio player's web part, corrected ([useWebPlayer] does nothing
/// elsewhere).
library;

export 'web_player_stub.dart'
    if (dart.library.js_interop) 'web_player_web.dart';
