import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/itunes_search.dart';
import '../state/providers.dart';
import 'add_feed_flow.dart';
import 'podcast_screen.dart';
import 'widgets.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SearchScreen());

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _query = TextEditingController();
  Timer? _debounce;
  Future<List<PodcastSearchResult>>? _results;
  String? _subscribing;

  /// The search text, when it is a feed address.
  Uri? get _feedUrl =>
      looksLikeFeedUrl(_query.text) ? parseFeedUrl(_query.text) : null;

  Future<void> _followUrl(Uri url) async {
    setState(() => _subscribing = url.toString());
    await followFeedUrl(context, ref, url, replace: true);
    if (mounted) setState(() => _subscribing = null);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _search(String q) {
    _debounce?.cancel();
    if (looksLikeFeedUrl(q)) {
      // An address, not a search: offer to follow it.
      setState(() => _results = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () {
      setState(
        () => _results = q.trim().isEmpty
            ? null
            : ref.read(repositoryProvider).search.search(q),
      );
    });
  }

  Future<void> _subscribe(PodcastSearchResult r) async {
    setState(() => _subscribing = r.feedUrl);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(subscriptionsProvider)
          .follow(r.feedUrl, artworkFallback: r.artworkUrl);
      await nav.pushReplacement(PodcastScreen.route(r.feedUrl));
    } on Exception catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not add ${r.title}: $e')),
      );
    } finally {
      if (mounted) setState(() => _subscribing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _feedUrl;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search podcasts or paste a feed URL',
            border: InputBorder.none,
          ),
          onChanged: _search,
          onSubmitted: _search,
        ),
      ),
      body: url != null
          ? ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.rss_feed),
                  title: const Text('Follow this feed'),
                  subtitle: Text(
                    url.toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _subscribing == url.toString()
                      ? const SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_circle_outline),
                  onTap: _subscribing == null ? () => _followUrl(url) : null,
                ),
              ],
            )
          : _results == null
          ? const Center(
              child: Text(
                'Search by show name, host or topic, or paste a feed URL',
              ),
            )
          : FutureBuilder(
              future: _results,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(child: Text('Search failed: ${snap.error}'));
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return const Center(child: Text('No podcasts found'));
                }
                return ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final r = list[i];
                    final busy = _subscribing == r.feedUrl;
                    return ListTile(
                      leading: Artwork(url: r.artworkUrl),
                      title: Text(
                        r.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        r.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: busy
                          ? const SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : IconButton(
                              tooltip: 'Follow',
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: _subscribing == null
                                  ? () => _subscribe(r)
                                  : null,
                            ),
                      onTap: _subscribing == null ? () => _subscribe(r) : null,
                    );
                  },
                );
              },
            ),
    );
  }
}
