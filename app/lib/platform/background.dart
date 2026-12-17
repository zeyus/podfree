import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kIsWeb;

/// Runs [work] off the UI isolate. Browsers have no isolates: there it runs
/// right here.
Future<R> runInBackground<R>(FutureOr<R> Function() work) =>
    kIsWeb ? Future(work) : Isolate.run(work);
