/// The updater, where the app updates itself (Android).
library;

export 'load_updater_io.dart'
    if (dart.library.js_interop) 'load_updater_web.dart';
