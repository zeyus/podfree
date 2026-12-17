/// Loads the ad detector: built into the apps, a separate download on the web.
library;

export 'load_detector_io.dart'
    if (dart.library.js_interop) 'load_detector_web.dart';
