import 'dart:convert';

import '../domain/ad_marks.dart';
import '../domain/models.dart';
import 'database.dart';

/// The listener's ad marks as JSON, for training the ad model
/// (`podfree-ml marks import`). Per episode: where its audio is, the length of the
/// file the marks were made on, the model's segments and questions still stored for it, and
/// the marks in the order they were made (replay them in order: a later mark
/// overrides an earlier one, see [applyMarks]). Times are seconds.
Future<String> exportMarksJson(AppDatabase db, {String? appModel}) async {
  final rows = await db.allMarkRows();
  final byEpisode = <(String, String), List<AdMarkRow>>{};
  for (final r in rows) {
    (byEpisode[(r.feedUrl, r.guid)] ??= []).add(r);
  }
  double sec(int ms) => ms / 1000;
  final episodes = <Map<String, Object?>>[];
  for (final MapEntry(key: (feed, guid), value: marks) in byEpisode.entries) {
    final ep = await db.episode(feed, guid);
    final segs = await db.segmentsFor(feed, guid);
    final first = marks.first;
    episodes.add({
      'feed_url': feed,
      'guid': guid,
      'podcast': first.podcastTitle,
      'title': ep?.title ?? first.episodeTitle,
      'audio_url': ep?.audioUrl ?? first.audioUrl,
      'published': ep?.published?.toUtc().toIso8601String(),
      'analyzed_model': ep?.analyzedModel,
      'model_segments': [
        for (final s in segs)
          if (s.source == SegmentSource.model)
            {
              'start': sec(s.start.inMilliseconds),
              'end': sec(s.end.inMilliseconds),
              'category': s.category.name,
            },
      ],
      'model_questions': [
        for (final s in segs)
          if (s.source == SegmentSource.question)
            {
              'start': sec(s.start.inMilliseconds),
              'end': sec(s.end.inMilliseconds),
              'category': s.category.name,
            },
      ],
      'marks': [
        for (final mk in marks)
          {
            'start': sec(mk.startMs),
            'end': sec(mk.endMs),
            'label': mk.label == MarkLabel.ad ? 'ad' : 'not_ad',
            'file_duration': mk.fileDurationMs == null
                ? null
                : sec(mk.fileDurationMs!),
            'model': mk.modelId,
            'created': mk.created.toUtc().toIso8601String(),
          },
      ],
    });
  }
  return const JsonEncoder.withIndent(' ').convert({
    'format': 'podfree-marks',
    'version': 1,
    'app_model': appModel,
    'exported': DateTime.now().toUtc().toIso8601String(),
    'episodes': episodes,
  });
}
