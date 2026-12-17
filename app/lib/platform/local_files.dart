/// Downloaded episodes by their stored path (`Episode.localPath`): files on
/// disk, or entries in browser storage on the web.
library;

export 'local_files_io.dart'
    if (dart.library.js_interop) 'local_files_web.dart';
