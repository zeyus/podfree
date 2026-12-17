import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/providers.dart';
import 'podcast_screen.dart';

/// A podcast feed address as typed or pasted: `example.com/feed`,
/// `feed://…`, `itpc://…` and `podcast://…` become `https://` / `http://`
/// URLs. Null if it can't be a feed address.
Uri? parseFeedUrl(String input) {
  var s = input.trim();
  if (s.isEmpty || s.contains(RegExp(r'\s'))) return null;
  final scheme = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):(//)?').firstMatch(s);
  if (scheme == null) {
    s = 'https://$s';
  } else {
    final rest = s.substring(scheme.end);
    s = switch (scheme.group(1)!.toLowerCase()) {
      'http' || 'https' => s,
      // Old iTunes "subscribe" links; feeds served on plain http still exist.
      'itpc' || 'pcast' => 'http://$rest',
      'feed' || 'podcast' =>
        rest.startsWith(RegExp('https?:', caseSensitive: false))
            ? rest
            : 'https://$rest',
      _ => '',
    };
  }
  final uri = Uri.tryParse(s);
  if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) return null;
  return uri;
}

/// Whether search text is a feed address rather than a search.
bool looksLikeFeedUrl(String input) {
  final s = input.trim();
  return parseFeedUrl(s) != null &&
      (s.contains('://') || s.contains('/') || s.startsWith('www.'));
}

/// Follows the podcast at [url] and opens it ([replace]s the current screen
/// when asked). With [showProgress], says so while the feed is fetched.
/// Reports failure in a snack bar; returns whether it worked.
Future<bool> followFeedUrl(
  BuildContext context,
  WidgetRef ref,
  Uri url, {
  bool replace = false,
  bool showProgress = false,
}) async {
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final feed = url.toString();
  if (showProgress) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Fetching the feed…'),
        duration: Duration(minutes: 1),
      ),
    );
  }
  String? error;
  try {
    if (await ref.read(databaseProvider).podcast(feed) == null) {
      await ref.read(subscriptionsProvider).follow(feed);
    }
  } on FormatException {
    error = '$feed isn\'t a podcast feed';
  } on Exception catch (e) {
    error = 'Could not add it: $e';
  }
  if (showProgress) messenger.hideCurrentSnackBar();
  if (error != null) {
    messenger.showSnackBar(SnackBar(content: Text(error)));
    return false;
  }
  final route = PodcastScreen.route(feed);
  unawaited(replace ? nav.pushReplacement(route) : nav.push(route));
  return true;
}

/// Asks for a feed address (offering the clipboard's, if it holds one) and
/// follows it.
Future<void> addFeedByUrlFlow(BuildContext context, WidgetRef ref) async {
  // (Not on the web: browsers ask the listener's permission for that.)
  final clip = kIsWeb
      ? ''
      : (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
  if (!context.mounted) return;
  final url = await showDialog<Uri>(
    context: context,
    builder: (_) =>
        _FeedUrlDialog(initial: looksLikeFeedUrl(clip) ? clip.trim() : ''),
  );
  if (url == null || !context.mounted) return;
  await followFeedUrl(context, ref, url, showProgress: true);
}

class _FeedUrlDialog extends StatefulWidget {
  const _FeedUrlDialog({required this.initial});
  final String initial;

  @override
  State<_FeedUrlDialog> createState() => _FeedUrlDialogState();
}

class _FeedUrlDialogState extends State<_FeedUrlDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final url = parseFeedUrl(_text.text);
    if (url != null) Navigator.of(context).pop(url);
  }

  @override
  Widget build(BuildContext context) {
    final valid = parseFeedUrl(_text.text) != null;
    return AlertDialog(
      title: const Text('Add by feed URL'),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.url,
        autocorrect: false,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(
          hintText: 'https://example.com/feed.xml',
          helperText: 'The podcast\'s RSS feed address',
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid ? _submit : null,
          child: const Text('Follow'),
        ),
      ],
    );
  }
}
