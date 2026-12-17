import 'dart:io' show FileSystemException;
import 'dart:ui' show ImmutableBuffer;

import 'package:flutter/foundation.dart' show SynchronousFuture, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../data/artwork_cache.dart';

import '../domain/models.dart';
import '../platform/browser.dart';
import '../platform/local_files.dart';

/// `1:02:03` / `4:05`.
String formatDuration(Duration d) {
  final neg = d.isNegative;
  d = d.abs();
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  final body = h > 0 ? '$h:${_pad2(m)}:${_pad2(s)}' : '$m:${_pad2(s)}';
  return neg ? '-$body' : body;
}

/// `1 h 5 min` / `42 min`, for episode lists.
String formatLength(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h > 0) return m > 0 ? '$h h $m min' : '$h h';
  return '${d.inMinutes.clamp(1, 59)} min';
}

/// `512 KB`, `48 MB`, `1.4 GB`.
String formatBytes(int b) {
  if (b < 1 << 20) return '${(b / 1024).ceil()} KB';
  if (b < 1 << 30) return '${(b / (1 << 20)).round()} MB';
  return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
}

/// Total size of the files at [paths] (missing ones count as 0).
Future<int> fileBytes(Iterable<String> paths) async {
  var total = 0;
  for (final p in paths) {
    try {
      total += await localFileSize(p);
    } on FileSystemException {
      // Gone.
    }
  }
  return total;
}

String formatDate(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = d.toLocal();
  final now = DateTime.now();
  final base = '${local.day} ${months[local.month - 1]}';
  return local.year == now.year ? base : '$base ${local.year}';
}

String _pad2(int v) => v.toString().padLeft(2, '0');

/// Rounded podcast/episode artwork with a calm placeholder.
class Artwork extends StatelessWidget {
  const Artwork({
    required this.url,
    this.size = 56,
    this.radius = 10,
    this.dimmed = false,
    super.key,
  });

  final String? url;
  final double size;
  final double radius;

  /// Faded, e.g. for played episodes.
  final bool dimmed;

  static const _dim = AlwaysStoppedAnimation<double>(0.45);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.podcasts,
        size: size * 0.45,
        color: scheme.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? placeholder
            : Image(
                // Decoded at the size shown, from the disk cache.
                image: ResizeImage(
                  artworkImage(url!),
                  width: (size * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.cover,
                opacity: dimmed ? _dim : null,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// The colour that marks a segment category on the seek bar and in lists.
Color segmentColor(ColorScheme scheme, SegmentCategory c) => switch (c) {
  SegmentCategory.sponsor => scheme.error,
  SegmentCategory.selfpromo => scheme.tertiary,
};

/// Artwork from the disk cache (or straight from the network without one).
ImageProvider<Object> artworkImage(String url) {
  final cache = ArtworkCache.instance;
  if (cache != null) return _CachedArtwork(url, cache);
  // On the web the browser caches, and images whose host doesn't let pages
  // read them are shown by an HTML element instead.
  return kIsWeb
      ? NetworkImage(
          '${loadable(Uri.parse(url))}',
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        )
      : NetworkImage(url);
}

class _CachedArtwork extends ImageProvider<_CachedArtwork> {
  const _CachedArtwork(this.url, this.cache);

  final String url;
  final ArtworkCache cache;

  @override
  Future<_CachedArtwork> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _CachedArtwork key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    final bytes = await cache.get(url);
    try {
      final codec = await decode(await ImmutableBuffer.fromUint8List(bytes));
      return ImageInfo(image: (await codec.getNextFrame()).image);
    } on Object {
      await cache.evict(
        url,
      ); // not an image (e.g. an error page): refetch next time
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is _CachedArtwork && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
