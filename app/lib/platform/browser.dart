import 'package:flutter/foundation.dart' show kIsWeb;

/// [uri] as this platform can load it: secure pages can't load plain `http`,
/// and hosts that still publish such addresses nearly always have `https` too.
Uri loadable(Uri uri) =>
    kIsWeb && Uri.base.isScheme('https') && uri.isScheme('http') && !uri.hasPort
    ? uri.replace(scheme: 'https')
    : uri;

/// A request the browser refused to make or to share with the page. It doesn't
/// say why; nearly always the podcast's host doesn't allow web apps (CORS).
class BlockedByBrowserException implements Exception {
  const BlockedByBrowserException();

  @override
  String toString() =>
      'your browser couldn\'t load it. Some podcast hosts don\'t allow web '
      'players; those podcasts only work in the Podfree app.';
}
