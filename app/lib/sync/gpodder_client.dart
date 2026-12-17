import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/opml.dart';
import '../platform/background.dart';

/// A gpodder.net API v2 request failed.
class GpodderException implements Exception {
  const GpodderException(this.message, {this.status});
  final String message;
  final int? status;

  bool get unauthorized => status == 401 || status == 403;

  @override
  String toString() => message;
}

/// A reply that came as OPML (some servers' subscription lists).
class OpmlReply {
  const OpmlReply(this.text);
  final String text;
}

/// One episode action (the API's "episode action" object).
class EpisodeAction {
  const EpisodeAction({
    required this.podcast,
    required this.episode,
    required this.action,
    required this.timestamp,
    this.guid,
    this.started,
    this.position,
    this.total,
    this.device,
  });

  /// Feed URL.
  final String podcast;

  /// Media (enclosure) URL.
  final String episode;

  /// `play`, `new`, `download` or `delete`.
  final String action;
  final DateTime timestamp;

  /// The episode's GUID (an extension AntennaPod and others send).
  final String? guid;

  /// Seconds (`play` only).
  final int? started;
  final int? position;
  final int? total;
  final String? device;

  Map<String, Object?> toJson() => {
    'podcast': podcast,
    'episode': episode,
    'action': action,
    'timestamp': _timestamp(timestamp),
    'guid': ?guid,
    'device': ?device,
    if (action == 'play') ...{
      'started': ?started,
      'position': ?position,
      'total': ?total,
    },
  };

  static EpisodeAction? fromJson(Object? j) {
    if (j is! Map) return null;
    final podcast = j['podcast'], episode = j['episode'], action = j['action'];
    if (podcast is! String || episode is! String || action is! String) {
      return null;
    }
    int? n(Object? v) => v is num ? v.round() : int.tryParse('$v');
    return EpisodeAction(
      podcast: podcast,
      episode: episode,
      action: action.toLowerCase(),
      timestamp: _parseTimestamp(j['timestamp']),
      guid: j['guid'] is String ? j['guid'] as String : null,
      started: n(j['started']),
      position: n(j['position']),
      total: n(j['total']),
      device: j['device'] is String ? j['device'] as String : null,
    );
  }
}

/// Changes to a device's subscriptions since a timestamp.
class SubscriptionChanges {
  const SubscriptionChanges(this.add, this.remove, this.timestamp);
  final List<String> add;
  final List<String> remove;
  final int timestamp;
}

/// The gpodder.net API v2 (also served by self-hosted servers such as
/// oPodSync and gpodder2go): devices, subscriptions and episode actions.
/// Authenticates every request with HTTP Basic auth.
class GpodderClient {
  GpodderClient({
    required String server,
    required this.username,
    required String password,
    http.Client? client,
  }) : base = normalizeServer(server),
       _auth = 'Basic ${base64.encode(utf8.encode('$username:$password'))}',
       _client = client ?? http.Client();

  final Uri base;
  final String username;
  final String _auth;
  final http.Client _client;

  static const _timeout = Duration(seconds: 30);

  /// `example.com` → `https://example.com/`; keeps a path prefix.
  static Uri normalizeServer(String s) {
    var t = s.trim();
    if (!t.contains('://')) t = 'https://$t';
    if (!t.endsWith('/')) t = '$t/';
    final u = Uri.parse(t);
    if (!u.hasAuthority) throw const FormatException('Not a server address');
    return u;
  }

  Uri _url(String path, [Map<String, String>? query]) => base
      .resolve(path.startsWith('/') ? path.substring(1) : 'api/2/$path')
      .replace(queryParameters: query?.isEmpty ?? true ? null : query);

  String get _user => Uri.encodeComponent(username);

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool opmlOk = false,
  }) async {
    final req = http.Request(method, _url(path, query))
      ..headers['Authorization'] = _auth
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response res;
    try {
      res = await http.Response.fromStream(
        await _client.send(req).timeout(_timeout),
      );
    } on Exception catch (e) {
      throw GpodderException('Server unreachable: $e');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw GpodderException(
        'Wrong username or password',
        status: res.statusCode,
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw GpodderException(
        'Server error (HTTP ${res.statusCode}) for $path',
        status: res.statusCode,
      );
    }
    if (res.bodyBytes.isEmpty) return null;
    final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
    if (text.startsWith('<')) {
      // XML or HTML: OPML from a subscriptions list, or a page that isn't the
      // gpodder API at all (a login page, a proxy's error, a different app).
      if (opmlOk && text.contains('<opml')) return OpmlReply(text);
      throw GpodderException(
        'The server answered $method $path with '
        '${text.contains('<html') ? 'a web page' : 'XML'} instead of JSON. '
        'Is the address the root of a gpodder.net-compatible API?',
        status: res.statusCode,
      );
    }
    // Episode actions can be large on a first sync: decode off the UI isolate.
    try {
      return await _decodeJson(res.bodyBytes);
    } on FormatException {
      throw GpodderException(
        'The server\'s answer to $method $path isn\'t valid JSON',
        status: res.statusCode,
      );
    }
  }

  /// Checks the credentials (and starts a session on servers that use one).
  Future<void> login() => _send('POST', 'auth/$_user/login.json');

  /// Registers (or renames) this device.
  Future<void> registerDevice(
    String deviceId, {
    required String caption,
    String type = 'mobile',
  }) => _send(
    'POST',
    'devices/$_user/${Uri.encodeComponent(deviceId)}.json',
    body: {'caption': caption, 'type': type},
  );

  Future<SubscriptionChanges> subscriptionChanges(
    String deviceId, {
    required int since,
  }) async {
    final j = await _send(
      'GET',
      'subscriptions/$_user/${Uri.encodeComponent(deviceId)}.json',
      query: {'since': '$since'},
    );
    if (j is! Map) throw const GpodderException('Unexpected reply');
    List<String> urls(Object? v) => [
      if (v is List)
        for (final u in v)
          if (u is String) u,
    ];
    return SubscriptionChanges(
      urls(j['add']),
      urls(j['remove']),
      (j['timestamp'] as num?)?.toInt() ?? since,
    );
  }

  /// Every feed the account follows, on any device (the "simple API"). In the
  /// gpodder.net model a new device starts with no subscriptions of its own,
  /// so this is how it learns them. Null if the server doesn't offer it.
  Future<List<String>?> allSubscriptions() async {
    try {
      final j = await _send('GET', '/subscriptions/$_user.json', opmlOk: true);
      if (j is OpmlReply) return [for (final f in parseOpml(j.text)) f.url];
      return [
        if (j is List)
          for (final u in j)
            if (u is String) u,
      ];
    } on GpodderException catch (e) {
      if (e.unauthorized || e.status == null) rethrow;
      return null; // 404 etc.: not supported
    }
  }

  /// Uploads subscription changes; returns the server timestamp.
  Future<int> uploadSubscriptionChanges(
    String deviceId, {
    required List<String> add,
    required List<String> remove,
  }) async {
    final j = await _send(
      'POST',
      'subscriptions/$_user/${Uri.encodeComponent(deviceId)}.json',
      body: {'add': add, 'remove': remove},
    );
    return j is Map ? (j['timestamp'] as num?)?.toInt() ?? 0 : 0;
  }

  /// The newest action per episode since [since] (from all devices).
  Future<(List<EpisodeAction>, int)> episodeActions({
    required int since,
  }) async {
    final j = await _send(
      'GET',
      'episodes/$_user.json',
      query: {'since': '$since', 'aggregated': 'true'},
    );
    if (j is! Map) throw const GpodderException('Unexpected reply');
    final actions = [
      if (j['actions'] case final List list)
        for (final a in list) ?EpisodeAction.fromJson(a),
    ];
    return (actions, (j['timestamp'] as num?)?.toInt() ?? since);
  }

  /// Uploads actions; returns the server timestamp.
  Future<int> uploadEpisodeActions(List<EpisodeAction> actions) async {
    var ts = 0;
    // Big backlogs go in chunks, which servers accept more readily.
    for (var i = 0; i < actions.length; i += 500) {
      final chunk = actions.sublist(i, (i + 500).clamp(0, actions.length));
      final j = await _send(
        'POST',
        'episodes/$_user.json',
        body: [for (final a in chunk) a.toJson()],
      );
      if (j is Map) ts = (j['timestamp'] as num?)?.toInt() ?? ts;
    }
    return ts;
  }

  void close() => _client.close();
}

/// `2009-12-12T09:00:00` (UTC, no zone), as the API writes it.
String _timestamp(DateTime t) =>
    t.toUtc().toIso8601String().split('.').first.replaceAll('Z', '');

DateTime _parseTimestamp(Object? v) {
  if (v is num) {
    return DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000, isUtc: true);
  }
  if (v is String) {
    final s = v.endsWith('Z') || v.contains('+') ? v : '${v}Z';
    final t = DateTime.tryParse(s);
    if (t != null) return t.toUtc();
  }
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

/// Top-level, so the isolate closure captures only the bytes.
Future<Object?> _decodeJson(List<int> bytes) => bytes.length < 64 * 1024
    ? Future.value(jsonDecode(utf8.decode(bytes)))
    : runInBackground(() => jsonDecode(utf8.decode(bytes)));
