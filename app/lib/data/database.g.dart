// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $PodcastsTable extends Podcasts
    with TableInfo<$PodcastsTable, PodcastRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PodcastsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorMeta = const VerificationMeta('author');
  @override
  late final GeneratedColumn<String> author = GeneratedColumn<String>(
    'author',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _artworkUrlMeta = const VerificationMeta(
    'artworkUrl',
  );
  @override
  late final GeneratedColumn<String> artworkUrl = GeneratedColumn<String>(
    'artwork_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _subscribedAtMeta = const VerificationMeta(
    'subscribedAt',
  );
  @override
  late final GeneratedColumn<DateTime> subscribedAt = GeneratedColumn<DateTime>(
    'subscribed_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _refreshedAtMeta = const VerificationMeta(
    'refreshedAt',
  );
  @override
  late final GeneratedColumn<DateTime> refreshedAt = GeneratedColumn<DateTime>(
    'refreshed_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    feedUrl,
    title,
    author,
    description,
    artworkUrl,
    subscribedAt,
    refreshedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'podcasts';
  @override
  VerificationContext validateIntegrity(
    Insertable<PodcastRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('author')) {
      context.handle(
        _authorMeta,
        author.isAcceptableOrUnknown(data['author']!, _authorMeta),
      );
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('artwork_url')) {
      context.handle(
        _artworkUrlMeta,
        artworkUrl.isAcceptableOrUnknown(data['artwork_url']!, _artworkUrlMeta),
      );
    }
    if (data.containsKey('subscribed_at')) {
      context.handle(
        _subscribedAtMeta,
        subscribedAt.isAcceptableOrUnknown(
          data['subscribed_at']!,
          _subscribedAtMeta,
        ),
      );
    }
    if (data.containsKey('refreshed_at')) {
      context.handle(
        _refreshedAtMeta,
        refreshedAt.isAcceptableOrUnknown(
          data['refreshed_at']!,
          _refreshedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {feedUrl};
  @override
  PodcastRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PodcastRow(
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      author: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      artworkUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artwork_url'],
      ),
      subscribedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}subscribed_at'],
      )!,
      refreshedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}refreshed_at'],
      ),
    );
  }

  @override
  $PodcastsTable createAlias(String alias) {
    return $PodcastsTable(attachedDatabase, alias);
  }
}

class PodcastRow extends DataClass implements Insertable<PodcastRow> {
  final String feedUrl;
  final String title;
  final String author;
  final String description;
  final String? artworkUrl;
  final DateTime subscribedAt;
  final DateTime? refreshedAt;
  const PodcastRow({
    required this.feedUrl,
    required this.title,
    required this.author,
    required this.description,
    this.artworkUrl,
    required this.subscribedAt,
    this.refreshedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['feed_url'] = Variable<String>(feedUrl);
    map['title'] = Variable<String>(title);
    map['author'] = Variable<String>(author);
    map['description'] = Variable<String>(description);
    if (!nullToAbsent || artworkUrl != null) {
      map['artwork_url'] = Variable<String>(artworkUrl);
    }
    map['subscribed_at'] = Variable<DateTime>(subscribedAt);
    if (!nullToAbsent || refreshedAt != null) {
      map['refreshed_at'] = Variable<DateTime>(refreshedAt);
    }
    return map;
  }

  PodcastsCompanion toCompanion(bool nullToAbsent) {
    return PodcastsCompanion(
      feedUrl: Value(feedUrl),
      title: Value(title),
      author: Value(author),
      description: Value(description),
      artworkUrl: artworkUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(artworkUrl),
      subscribedAt: Value(subscribedAt),
      refreshedAt: refreshedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(refreshedAt),
    );
  }

  factory PodcastRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PodcastRow(
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      title: serializer.fromJson<String>(json['title']),
      author: serializer.fromJson<String>(json['author']),
      description: serializer.fromJson<String>(json['description']),
      artworkUrl: serializer.fromJson<String?>(json['artworkUrl']),
      subscribedAt: serializer.fromJson<DateTime>(json['subscribedAt']),
      refreshedAt: serializer.fromJson<DateTime?>(json['refreshedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'feedUrl': serializer.toJson<String>(feedUrl),
      'title': serializer.toJson<String>(title),
      'author': serializer.toJson<String>(author),
      'description': serializer.toJson<String>(description),
      'artworkUrl': serializer.toJson<String?>(artworkUrl),
      'subscribedAt': serializer.toJson<DateTime>(subscribedAt),
      'refreshedAt': serializer.toJson<DateTime?>(refreshedAt),
    };
  }

  PodcastRow copyWith({
    String? feedUrl,
    String? title,
    String? author,
    String? description,
    Value<String?> artworkUrl = const Value.absent(),
    DateTime? subscribedAt,
    Value<DateTime?> refreshedAt = const Value.absent(),
  }) => PodcastRow(
    feedUrl: feedUrl ?? this.feedUrl,
    title: title ?? this.title,
    author: author ?? this.author,
    description: description ?? this.description,
    artworkUrl: artworkUrl.present ? artworkUrl.value : this.artworkUrl,
    subscribedAt: subscribedAt ?? this.subscribedAt,
    refreshedAt: refreshedAt.present ? refreshedAt.value : this.refreshedAt,
  );
  PodcastRow copyWithCompanion(PodcastsCompanion data) {
    return PodcastRow(
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      title: data.title.present ? data.title.value : this.title,
      author: data.author.present ? data.author.value : this.author,
      description: data.description.present
          ? data.description.value
          : this.description,
      artworkUrl: data.artworkUrl.present
          ? data.artworkUrl.value
          : this.artworkUrl,
      subscribedAt: data.subscribedAt.present
          ? data.subscribedAt.value
          : this.subscribedAt,
      refreshedAt: data.refreshedAt.present
          ? data.refreshedAt.value
          : this.refreshedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PodcastRow(')
          ..write('feedUrl: $feedUrl, ')
          ..write('title: $title, ')
          ..write('author: $author, ')
          ..write('description: $description, ')
          ..write('artworkUrl: $artworkUrl, ')
          ..write('subscribedAt: $subscribedAt, ')
          ..write('refreshedAt: $refreshedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    feedUrl,
    title,
    author,
    description,
    artworkUrl,
    subscribedAt,
    refreshedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PodcastRow &&
          other.feedUrl == this.feedUrl &&
          other.title == this.title &&
          other.author == this.author &&
          other.description == this.description &&
          other.artworkUrl == this.artworkUrl &&
          other.subscribedAt == this.subscribedAt &&
          other.refreshedAt == this.refreshedAt);
}

class PodcastsCompanion extends UpdateCompanion<PodcastRow> {
  final Value<String> feedUrl;
  final Value<String> title;
  final Value<String> author;
  final Value<String> description;
  final Value<String?> artworkUrl;
  final Value<DateTime> subscribedAt;
  final Value<DateTime?> refreshedAt;
  final Value<int> rowid;
  const PodcastsCompanion({
    this.feedUrl = const Value.absent(),
    this.title = const Value.absent(),
    this.author = const Value.absent(),
    this.description = const Value.absent(),
    this.artworkUrl = const Value.absent(),
    this.subscribedAt = const Value.absent(),
    this.refreshedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PodcastsCompanion.insert({
    required String feedUrl,
    required String title,
    this.author = const Value.absent(),
    this.description = const Value.absent(),
    this.artworkUrl = const Value.absent(),
    this.subscribedAt = const Value.absent(),
    this.refreshedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : feedUrl = Value(feedUrl),
       title = Value(title);
  static Insertable<PodcastRow> custom({
    Expression<String>? feedUrl,
    Expression<String>? title,
    Expression<String>? author,
    Expression<String>? description,
    Expression<String>? artworkUrl,
    Expression<DateTime>? subscribedAt,
    Expression<DateTime>? refreshedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (feedUrl != null) 'feed_url': feedUrl,
      if (title != null) 'title': title,
      if (author != null) 'author': author,
      if (description != null) 'description': description,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (subscribedAt != null) 'subscribed_at': subscribedAt,
      if (refreshedAt != null) 'refreshed_at': refreshedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PodcastsCompanion copyWith({
    Value<String>? feedUrl,
    Value<String>? title,
    Value<String>? author,
    Value<String>? description,
    Value<String?>? artworkUrl,
    Value<DateTime>? subscribedAt,
    Value<DateTime?>? refreshedAt,
    Value<int>? rowid,
  }) {
    return PodcastsCompanion(
      feedUrl: feedUrl ?? this.feedUrl,
      title: title ?? this.title,
      author: author ?? this.author,
      description: description ?? this.description,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      subscribedAt: subscribedAt ?? this.subscribedAt,
      refreshedAt: refreshedAt ?? this.refreshedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (author.present) {
      map['author'] = Variable<String>(author.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (artworkUrl.present) {
      map['artwork_url'] = Variable<String>(artworkUrl.value);
    }
    if (subscribedAt.present) {
      map['subscribed_at'] = Variable<DateTime>(subscribedAt.value);
    }
    if (refreshedAt.present) {
      map['refreshed_at'] = Variable<DateTime>(refreshedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PodcastsCompanion(')
          ..write('feedUrl: $feedUrl, ')
          ..write('title: $title, ')
          ..write('author: $author, ')
          ..write('description: $description, ')
          ..write('artworkUrl: $artworkUrl, ')
          ..write('subscribedAt: $subscribedAt, ')
          ..write('refreshedAt: $refreshedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $EpisodesTable extends Episodes
    with TableInfo<$EpisodesTable, EpisodeRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EpisodesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES podcasts (feed_url) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _audioUrlMeta = const VerificationMeta(
    'audioUrl',
  );
  @override
  late final GeneratedColumn<String> audioUrl = GeneratedColumn<String>(
    'audio_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publishedMeta = const VerificationMeta(
    'published',
  );
  @override
  late final GeneratedColumn<DateTime> published = GeneratedColumn<DateTime>(
    'published',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _artworkUrlMeta = const VerificationMeta(
    'artworkUrl',
  );
  @override
  late final GeneratedColumn<String> artworkUrl = GeneratedColumn<String>(
    'artwork_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _localPathMeta = const VerificationMeta(
    'localPath',
  );
  @override
  late final GeneratedColumn<String> localPath = GeneratedColumn<String>(
    'local_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _playedMeta = const VerificationMeta('played');
  @override
  late final GeneratedColumn<bool> played = GeneratedColumn<bool>(
    'played',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("played" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _chaptersUrlMeta = const VerificationMeta(
    'chaptersUrl',
  );
  @override
  late final GeneratedColumn<String> chaptersUrl = GeneratedColumn<String>(
    'chapters_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isNewMeta = const VerificationMeta('isNew');
  @override
  late final GeneratedColumn<bool> isNew = GeneratedColumn<bool>(
    'is_new',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_new" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _analyzedModelMeta = const VerificationMeta(
    'analyzedModel',
  );
  @override
  late final GeneratedColumn<String> analyzedModel = GeneratedColumn<String>(
    'analyzed_model',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _analysisErrorMeta = const VerificationMeta(
    'analysisError',
  );
  @override
  late final GeneratedColumn<String> analysisError = GeneratedColumn<String>(
    'analysis_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _loudnessMeta = const VerificationMeta(
    'loudness',
  );
  @override
  late final GeneratedColumn<double> loudness = GeneratedColumn<double>(
    'loudness',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    feedUrl,
    guid,
    title,
    audioUrl,
    published,
    durationMs,
    description,
    artworkUrl,
    localPath,
    positionMs,
    played,
    chaptersUrl,
    isNew,
    analyzedModel,
    analysisError,
    loudness,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'episodes';
  @override
  VerificationContext validateIntegrity(
    Insertable<EpisodeRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    } else if (isInserting) {
      context.missing(_guidMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('audio_url')) {
      context.handle(
        _audioUrlMeta,
        audioUrl.isAcceptableOrUnknown(data['audio_url']!, _audioUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_audioUrlMeta);
    }
    if (data.containsKey('published')) {
      context.handle(
        _publishedMeta,
        published.isAcceptableOrUnknown(data['published']!, _publishedMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('artwork_url')) {
      context.handle(
        _artworkUrlMeta,
        artworkUrl.isAcceptableOrUnknown(data['artwork_url']!, _artworkUrlMeta),
      );
    }
    if (data.containsKey('local_path')) {
      context.handle(
        _localPathMeta,
        localPath.isAcceptableOrUnknown(data['local_path']!, _localPathMeta),
      );
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    }
    if (data.containsKey('played')) {
      context.handle(
        _playedMeta,
        played.isAcceptableOrUnknown(data['played']!, _playedMeta),
      );
    }
    if (data.containsKey('chapters_url')) {
      context.handle(
        _chaptersUrlMeta,
        chaptersUrl.isAcceptableOrUnknown(
          data['chapters_url']!,
          _chaptersUrlMeta,
        ),
      );
    }
    if (data.containsKey('is_new')) {
      context.handle(
        _isNewMeta,
        isNew.isAcceptableOrUnknown(data['is_new']!, _isNewMeta),
      );
    }
    if (data.containsKey('analyzed_model')) {
      context.handle(
        _analyzedModelMeta,
        analyzedModel.isAcceptableOrUnknown(
          data['analyzed_model']!,
          _analyzedModelMeta,
        ),
      );
    }
    if (data.containsKey('analysis_error')) {
      context.handle(
        _analysisErrorMeta,
        analysisError.isAcceptableOrUnknown(
          data['analysis_error']!,
          _analysisErrorMeta,
        ),
      );
    }
    if (data.containsKey('loudness')) {
      context.handle(
        _loudnessMeta,
        loudness.isAcceptableOrUnknown(data['loudness']!, _loudnessMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {feedUrl, guid};
  @override
  EpisodeRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EpisodeRow(
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      audioUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audio_url'],
      )!,
      published: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}published'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      ),
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      artworkUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artwork_url'],
      ),
      localPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_path'],
      ),
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      played: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}played'],
      )!,
      chaptersUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chapters_url'],
      ),
      isNew: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_new'],
      )!,
      analyzedModel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}analyzed_model'],
      ),
      analysisError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}analysis_error'],
      ),
      loudness: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}loudness'],
      ),
    );
  }

  @override
  $EpisodesTable createAlias(String alias) {
    return $EpisodesTable(attachedDatabase, alias);
  }
}

class EpisodeRow extends DataClass implements Insertable<EpisodeRow> {
  final String feedUrl;
  final String guid;
  final String title;
  final String audioUrl;
  final DateTime? published;
  final int? durationMs;
  final String description;
  final String? artworkUrl;
  final String? localPath;
  final int positionMs;
  final bool played;

  /// `<podcast:chapters>` JSON link from the feed.
  final String? chaptersUrl;

  /// In the "New" inbox: arrived with a feed refresh and not yet played, queued
  /// or dismissed.
  final bool isNew;

  /// Id of the on-device model whose segments are stored for the downloaded file
  /// (null: not analysed). A different id after an app update means "analyse again".
  final String? analyzedModel;
  final String? analysisError;

  /// Integrated loudness from the analysis (LUFS, mono downmix).
  final double? loudness;
  const EpisodeRow({
    required this.feedUrl,
    required this.guid,
    required this.title,
    required this.audioUrl,
    this.published,
    this.durationMs,
    required this.description,
    this.artworkUrl,
    this.localPath,
    required this.positionMs,
    required this.played,
    this.chaptersUrl,
    required this.isNew,
    this.analyzedModel,
    this.analysisError,
    this.loudness,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['feed_url'] = Variable<String>(feedUrl);
    map['guid'] = Variable<String>(guid);
    map['title'] = Variable<String>(title);
    map['audio_url'] = Variable<String>(audioUrl);
    if (!nullToAbsent || published != null) {
      map['published'] = Variable<DateTime>(published);
    }
    if (!nullToAbsent || durationMs != null) {
      map['duration_ms'] = Variable<int>(durationMs);
    }
    map['description'] = Variable<String>(description);
    if (!nullToAbsent || artworkUrl != null) {
      map['artwork_url'] = Variable<String>(artworkUrl);
    }
    if (!nullToAbsent || localPath != null) {
      map['local_path'] = Variable<String>(localPath);
    }
    map['position_ms'] = Variable<int>(positionMs);
    map['played'] = Variable<bool>(played);
    if (!nullToAbsent || chaptersUrl != null) {
      map['chapters_url'] = Variable<String>(chaptersUrl);
    }
    map['is_new'] = Variable<bool>(isNew);
    if (!nullToAbsent || analyzedModel != null) {
      map['analyzed_model'] = Variable<String>(analyzedModel);
    }
    if (!nullToAbsent || analysisError != null) {
      map['analysis_error'] = Variable<String>(analysisError);
    }
    if (!nullToAbsent || loudness != null) {
      map['loudness'] = Variable<double>(loudness);
    }
    return map;
  }

  EpisodesCompanion toCompanion(bool nullToAbsent) {
    return EpisodesCompanion(
      feedUrl: Value(feedUrl),
      guid: Value(guid),
      title: Value(title),
      audioUrl: Value(audioUrl),
      published: published == null && nullToAbsent
          ? const Value.absent()
          : Value(published),
      durationMs: durationMs == null && nullToAbsent
          ? const Value.absent()
          : Value(durationMs),
      description: Value(description),
      artworkUrl: artworkUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(artworkUrl),
      localPath: localPath == null && nullToAbsent
          ? const Value.absent()
          : Value(localPath),
      positionMs: Value(positionMs),
      played: Value(played),
      chaptersUrl: chaptersUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(chaptersUrl),
      isNew: Value(isNew),
      analyzedModel: analyzedModel == null && nullToAbsent
          ? const Value.absent()
          : Value(analyzedModel),
      analysisError: analysisError == null && nullToAbsent
          ? const Value.absent()
          : Value(analysisError),
      loudness: loudness == null && nullToAbsent
          ? const Value.absent()
          : Value(loudness),
    );
  }

  factory EpisodeRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EpisodeRow(
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      guid: serializer.fromJson<String>(json['guid']),
      title: serializer.fromJson<String>(json['title']),
      audioUrl: serializer.fromJson<String>(json['audioUrl']),
      published: serializer.fromJson<DateTime?>(json['published']),
      durationMs: serializer.fromJson<int?>(json['durationMs']),
      description: serializer.fromJson<String>(json['description']),
      artworkUrl: serializer.fromJson<String?>(json['artworkUrl']),
      localPath: serializer.fromJson<String?>(json['localPath']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      played: serializer.fromJson<bool>(json['played']),
      chaptersUrl: serializer.fromJson<String?>(json['chaptersUrl']),
      isNew: serializer.fromJson<bool>(json['isNew']),
      analyzedModel: serializer.fromJson<String?>(json['analyzedModel']),
      analysisError: serializer.fromJson<String?>(json['analysisError']),
      loudness: serializer.fromJson<double?>(json['loudness']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'feedUrl': serializer.toJson<String>(feedUrl),
      'guid': serializer.toJson<String>(guid),
      'title': serializer.toJson<String>(title),
      'audioUrl': serializer.toJson<String>(audioUrl),
      'published': serializer.toJson<DateTime?>(published),
      'durationMs': serializer.toJson<int?>(durationMs),
      'description': serializer.toJson<String>(description),
      'artworkUrl': serializer.toJson<String?>(artworkUrl),
      'localPath': serializer.toJson<String?>(localPath),
      'positionMs': serializer.toJson<int>(positionMs),
      'played': serializer.toJson<bool>(played),
      'chaptersUrl': serializer.toJson<String?>(chaptersUrl),
      'isNew': serializer.toJson<bool>(isNew),
      'analyzedModel': serializer.toJson<String?>(analyzedModel),
      'analysisError': serializer.toJson<String?>(analysisError),
      'loudness': serializer.toJson<double?>(loudness),
    };
  }

  EpisodeRow copyWith({
    String? feedUrl,
    String? guid,
    String? title,
    String? audioUrl,
    Value<DateTime?> published = const Value.absent(),
    Value<int?> durationMs = const Value.absent(),
    String? description,
    Value<String?> artworkUrl = const Value.absent(),
    Value<String?> localPath = const Value.absent(),
    int? positionMs,
    bool? played,
    Value<String?> chaptersUrl = const Value.absent(),
    bool? isNew,
    Value<String?> analyzedModel = const Value.absent(),
    Value<String?> analysisError = const Value.absent(),
    Value<double?> loudness = const Value.absent(),
  }) => EpisodeRow(
    feedUrl: feedUrl ?? this.feedUrl,
    guid: guid ?? this.guid,
    title: title ?? this.title,
    audioUrl: audioUrl ?? this.audioUrl,
    published: published.present ? published.value : this.published,
    durationMs: durationMs.present ? durationMs.value : this.durationMs,
    description: description ?? this.description,
    artworkUrl: artworkUrl.present ? artworkUrl.value : this.artworkUrl,
    localPath: localPath.present ? localPath.value : this.localPath,
    positionMs: positionMs ?? this.positionMs,
    played: played ?? this.played,
    chaptersUrl: chaptersUrl.present ? chaptersUrl.value : this.chaptersUrl,
    isNew: isNew ?? this.isNew,
    analyzedModel: analyzedModel.present
        ? analyzedModel.value
        : this.analyzedModel,
    analysisError: analysisError.present
        ? analysisError.value
        : this.analysisError,
    loudness: loudness.present ? loudness.value : this.loudness,
  );
  EpisodeRow copyWithCompanion(EpisodesCompanion data) {
    return EpisodeRow(
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      guid: data.guid.present ? data.guid.value : this.guid,
      title: data.title.present ? data.title.value : this.title,
      audioUrl: data.audioUrl.present ? data.audioUrl.value : this.audioUrl,
      published: data.published.present ? data.published.value : this.published,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      description: data.description.present
          ? data.description.value
          : this.description,
      artworkUrl: data.artworkUrl.present
          ? data.artworkUrl.value
          : this.artworkUrl,
      localPath: data.localPath.present ? data.localPath.value : this.localPath,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      played: data.played.present ? data.played.value : this.played,
      chaptersUrl: data.chaptersUrl.present
          ? data.chaptersUrl.value
          : this.chaptersUrl,
      isNew: data.isNew.present ? data.isNew.value : this.isNew,
      analyzedModel: data.analyzedModel.present
          ? data.analyzedModel.value
          : this.analyzedModel,
      analysisError: data.analysisError.present
          ? data.analysisError.value
          : this.analysisError,
      loudness: data.loudness.present ? data.loudness.value : this.loudness,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EpisodeRow(')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('title: $title, ')
          ..write('audioUrl: $audioUrl, ')
          ..write('published: $published, ')
          ..write('durationMs: $durationMs, ')
          ..write('description: $description, ')
          ..write('artworkUrl: $artworkUrl, ')
          ..write('localPath: $localPath, ')
          ..write('positionMs: $positionMs, ')
          ..write('played: $played, ')
          ..write('chaptersUrl: $chaptersUrl, ')
          ..write('isNew: $isNew, ')
          ..write('analyzedModel: $analyzedModel, ')
          ..write('analysisError: $analysisError, ')
          ..write('loudness: $loudness')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    feedUrl,
    guid,
    title,
    audioUrl,
    published,
    durationMs,
    description,
    artworkUrl,
    localPath,
    positionMs,
    played,
    chaptersUrl,
    isNew,
    analyzedModel,
    analysisError,
    loudness,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EpisodeRow &&
          other.feedUrl == this.feedUrl &&
          other.guid == this.guid &&
          other.title == this.title &&
          other.audioUrl == this.audioUrl &&
          other.published == this.published &&
          other.durationMs == this.durationMs &&
          other.description == this.description &&
          other.artworkUrl == this.artworkUrl &&
          other.localPath == this.localPath &&
          other.positionMs == this.positionMs &&
          other.played == this.played &&
          other.chaptersUrl == this.chaptersUrl &&
          other.isNew == this.isNew &&
          other.analyzedModel == this.analyzedModel &&
          other.analysisError == this.analysisError &&
          other.loudness == this.loudness);
}

class EpisodesCompanion extends UpdateCompanion<EpisodeRow> {
  final Value<String> feedUrl;
  final Value<String> guid;
  final Value<String> title;
  final Value<String> audioUrl;
  final Value<DateTime?> published;
  final Value<int?> durationMs;
  final Value<String> description;
  final Value<String?> artworkUrl;
  final Value<String?> localPath;
  final Value<int> positionMs;
  final Value<bool> played;
  final Value<String?> chaptersUrl;
  final Value<bool> isNew;
  final Value<String?> analyzedModel;
  final Value<String?> analysisError;
  final Value<double?> loudness;
  final Value<int> rowid;
  const EpisodesCompanion({
    this.feedUrl = const Value.absent(),
    this.guid = const Value.absent(),
    this.title = const Value.absent(),
    this.audioUrl = const Value.absent(),
    this.published = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.description = const Value.absent(),
    this.artworkUrl = const Value.absent(),
    this.localPath = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.played = const Value.absent(),
    this.chaptersUrl = const Value.absent(),
    this.isNew = const Value.absent(),
    this.analyzedModel = const Value.absent(),
    this.analysisError = const Value.absent(),
    this.loudness = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  EpisodesCompanion.insert({
    required String feedUrl,
    required String guid,
    required String title,
    required String audioUrl,
    this.published = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.description = const Value.absent(),
    this.artworkUrl = const Value.absent(),
    this.localPath = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.played = const Value.absent(),
    this.chaptersUrl = const Value.absent(),
    this.isNew = const Value.absent(),
    this.analyzedModel = const Value.absent(),
    this.analysisError = const Value.absent(),
    this.loudness = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : feedUrl = Value(feedUrl),
       guid = Value(guid),
       title = Value(title),
       audioUrl = Value(audioUrl);
  static Insertable<EpisodeRow> custom({
    Expression<String>? feedUrl,
    Expression<String>? guid,
    Expression<String>? title,
    Expression<String>? audioUrl,
    Expression<DateTime>? published,
    Expression<int>? durationMs,
    Expression<String>? description,
    Expression<String>? artworkUrl,
    Expression<String>? localPath,
    Expression<int>? positionMs,
    Expression<bool>? played,
    Expression<String>? chaptersUrl,
    Expression<bool>? isNew,
    Expression<String>? analyzedModel,
    Expression<String>? analysisError,
    Expression<double>? loudness,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (feedUrl != null) 'feed_url': feedUrl,
      if (guid != null) 'guid': guid,
      if (title != null) 'title': title,
      if (audioUrl != null) 'audio_url': audioUrl,
      if (published != null) 'published': published,
      if (durationMs != null) 'duration_ms': durationMs,
      if (description != null) 'description': description,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (localPath != null) 'local_path': localPath,
      if (positionMs != null) 'position_ms': positionMs,
      if (played != null) 'played': played,
      if (chaptersUrl != null) 'chapters_url': chaptersUrl,
      if (isNew != null) 'is_new': isNew,
      if (analyzedModel != null) 'analyzed_model': analyzedModel,
      if (analysisError != null) 'analysis_error': analysisError,
      if (loudness != null) 'loudness': loudness,
      if (rowid != null) 'rowid': rowid,
    });
  }

  EpisodesCompanion copyWith({
    Value<String>? feedUrl,
    Value<String>? guid,
    Value<String>? title,
    Value<String>? audioUrl,
    Value<DateTime?>? published,
    Value<int?>? durationMs,
    Value<String>? description,
    Value<String?>? artworkUrl,
    Value<String?>? localPath,
    Value<int>? positionMs,
    Value<bool>? played,
    Value<String?>? chaptersUrl,
    Value<bool>? isNew,
    Value<String?>? analyzedModel,
    Value<String?>? analysisError,
    Value<double?>? loudness,
    Value<int>? rowid,
  }) {
    return EpisodesCompanion(
      feedUrl: feedUrl ?? this.feedUrl,
      guid: guid ?? this.guid,
      title: title ?? this.title,
      audioUrl: audioUrl ?? this.audioUrl,
      published: published ?? this.published,
      durationMs: durationMs ?? this.durationMs,
      description: description ?? this.description,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      localPath: localPath ?? this.localPath,
      positionMs: positionMs ?? this.positionMs,
      played: played ?? this.played,
      chaptersUrl: chaptersUrl ?? this.chaptersUrl,
      isNew: isNew ?? this.isNew,
      analyzedModel: analyzedModel ?? this.analyzedModel,
      analysisError: analysisError ?? this.analysisError,
      loudness: loudness ?? this.loudness,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (audioUrl.present) {
      map['audio_url'] = Variable<String>(audioUrl.value);
    }
    if (published.present) {
      map['published'] = Variable<DateTime>(published.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (artworkUrl.present) {
      map['artwork_url'] = Variable<String>(artworkUrl.value);
    }
    if (localPath.present) {
      map['local_path'] = Variable<String>(localPath.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (played.present) {
      map['played'] = Variable<bool>(played.value);
    }
    if (chaptersUrl.present) {
      map['chapters_url'] = Variable<String>(chaptersUrl.value);
    }
    if (isNew.present) {
      map['is_new'] = Variable<bool>(isNew.value);
    }
    if (analyzedModel.present) {
      map['analyzed_model'] = Variable<String>(analyzedModel.value);
    }
    if (analysisError.present) {
      map['analysis_error'] = Variable<String>(analysisError.value);
    }
    if (loudness.present) {
      map['loudness'] = Variable<double>(loudness.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EpisodesCompanion(')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('title: $title, ')
          ..write('audioUrl: $audioUrl, ')
          ..write('published: $published, ')
          ..write('durationMs: $durationMs, ')
          ..write('description: $description, ')
          ..write('artworkUrl: $artworkUrl, ')
          ..write('localPath: $localPath, ')
          ..write('positionMs: $positionMs, ')
          ..write('played: $played, ')
          ..write('chaptersUrl: $chaptersUrl, ')
          ..write('isNew: $isNew, ')
          ..write('analyzedModel: $analyzedModel, ')
          ..write('analysisError: $analysisError, ')
          ..write('loudness: $loudness, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SegmentsTable extends Segments
    with TableInfo<$SegmentsTable, SegmentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SegmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<m.SegmentCategory, String>
  category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  ).withConverter<m.SegmentCategory>($SegmentsTable.$convertercategory);
  @override
  late final GeneratedColumnWithTypeConverter<m.SegmentSource, String> source =
      GeneratedColumn<String>(
        'source',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<m.SegmentSource>($SegmentsTable.$convertersource);
  @override
  List<GeneratedColumn> get $columns => [
    id,
    feedUrl,
    guid,
    startMs,
    endMs,
    category,
    source,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'segments';
  @override
  VerificationContext validateIntegrity(
    Insertable<SegmentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    } else if (isInserting) {
      context.missing(_guidMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SegmentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SegmentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
      category: $SegmentsTable.$convertercategory.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}category'],
        )!,
      ),
      source: $SegmentsTable.$convertersource.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}source'],
        )!,
      ),
    );
  }

  @override
  $SegmentsTable createAlias(String alias) {
    return $SegmentsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<m.SegmentCategory, String, String>
  $convertercategory = const EnumNameConverter<m.SegmentCategory>(
    m.SegmentCategory.values,
  );
  static JsonTypeConverter2<m.SegmentSource, String, String> $convertersource =
      const EnumNameConverter<m.SegmentSource>(m.SegmentSource.values);
}

class SegmentRow extends DataClass implements Insertable<SegmentRow> {
  final int id;
  final String feedUrl;
  final String guid;
  final int startMs;
  final int endMs;
  final m.SegmentCategory category;
  final m.SegmentSource source;
  const SegmentRow({
    required this.id,
    required this.feedUrl,
    required this.guid,
    required this.startMs,
    required this.endMs,
    required this.category,
    required this.source,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['feed_url'] = Variable<String>(feedUrl);
    map['guid'] = Variable<String>(guid);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    {
      map['category'] = Variable<String>(
        $SegmentsTable.$convertercategory.toSql(category),
      );
    }
    {
      map['source'] = Variable<String>(
        $SegmentsTable.$convertersource.toSql(source),
      );
    }
    return map;
  }

  SegmentsCompanion toCompanion(bool nullToAbsent) {
    return SegmentsCompanion(
      id: Value(id),
      feedUrl: Value(feedUrl),
      guid: Value(guid),
      startMs: Value(startMs),
      endMs: Value(endMs),
      category: Value(category),
      source: Value(source),
    );
  }

  factory SegmentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SegmentRow(
      id: serializer.fromJson<int>(json['id']),
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      guid: serializer.fromJson<String>(json['guid']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
      category: $SegmentsTable.$convertercategory.fromJson(
        serializer.fromJson<String>(json['category']),
      ),
      source: $SegmentsTable.$convertersource.fromJson(
        serializer.fromJson<String>(json['source']),
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'feedUrl': serializer.toJson<String>(feedUrl),
      'guid': serializer.toJson<String>(guid),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
      'category': serializer.toJson<String>(
        $SegmentsTable.$convertercategory.toJson(category),
      ),
      'source': serializer.toJson<String>(
        $SegmentsTable.$convertersource.toJson(source),
      ),
    };
  }

  SegmentRow copyWith({
    int? id,
    String? feedUrl,
    String? guid,
    int? startMs,
    int? endMs,
    m.SegmentCategory? category,
    m.SegmentSource? source,
  }) => SegmentRow(
    id: id ?? this.id,
    feedUrl: feedUrl ?? this.feedUrl,
    guid: guid ?? this.guid,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    category: category ?? this.category,
    source: source ?? this.source,
  );
  SegmentRow copyWithCompanion(SegmentsCompanion data) {
    return SegmentRow(
      id: data.id.present ? data.id.value : this.id,
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      guid: data.guid.present ? data.guid.value : this.guid,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      category: data.category.present ? data.category.value : this.category,
      source: data.source.present ? data.source.value : this.source,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SegmentRow(')
          ..write('id: $id, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('category: $category, ')
          ..write('source: $source')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, feedUrl, guid, startMs, endMs, category, source);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SegmentRow &&
          other.id == this.id &&
          other.feedUrl == this.feedUrl &&
          other.guid == this.guid &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          other.category == this.category &&
          other.source == this.source);
}

class SegmentsCompanion extends UpdateCompanion<SegmentRow> {
  final Value<int> id;
  final Value<String> feedUrl;
  final Value<String> guid;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<m.SegmentCategory> category;
  final Value<m.SegmentSource> source;
  const SegmentsCompanion({
    this.id = const Value.absent(),
    this.feedUrl = const Value.absent(),
    this.guid = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.category = const Value.absent(),
    this.source = const Value.absent(),
  });
  SegmentsCompanion.insert({
    this.id = const Value.absent(),
    required String feedUrl,
    required String guid,
    required int startMs,
    required int endMs,
    required m.SegmentCategory category,
    required m.SegmentSource source,
  }) : feedUrl = Value(feedUrl),
       guid = Value(guid),
       startMs = Value(startMs),
       endMs = Value(endMs),
       category = Value(category),
       source = Value(source);
  static Insertable<SegmentRow> custom({
    Expression<int>? id,
    Expression<String>? feedUrl,
    Expression<String>? guid,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<String>? category,
    Expression<String>? source,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (feedUrl != null) 'feed_url': feedUrl,
      if (guid != null) 'guid': guid,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (category != null) 'category': category,
      if (source != null) 'source': source,
    });
  }

  SegmentsCompanion copyWith({
    Value<int>? id,
    Value<String>? feedUrl,
    Value<String>? guid,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<m.SegmentCategory>? category,
    Value<m.SegmentSource>? source,
  }) {
    return SegmentsCompanion(
      id: id ?? this.id,
      feedUrl: feedUrl ?? this.feedUrl,
      guid: guid ?? this.guid,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      category: category ?? this.category,
      source: source ?? this.source,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(
        $SegmentsTable.$convertercategory.toSql(category.value),
      );
    }
    if (source.present) {
      map['source'] = Variable<String>(
        $SegmentsTable.$convertersource.toSql(source.value),
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SegmentsCompanion(')
          ..write('id: $id, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('category: $category, ')
          ..write('source: $source')
          ..write(')'))
        .toString();
  }
}

class $QueueEntriesTable extends QueueEntries
    with TableInfo<$QueueEntriesTable, QueueRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $QueueEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [feedUrl, guid, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'queue';
  @override
  VerificationContext validateIntegrity(
    Insertable<QueueRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    } else if (isInserting) {
      context.missing(_guidMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {feedUrl, guid};
  @override
  QueueRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return QueueRow(
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $QueueEntriesTable createAlias(String alias) {
    return $QueueEntriesTable(attachedDatabase, alias);
  }
}

class QueueRow extends DataClass implements Insertable<QueueRow> {
  final String feedUrl;
  final String guid;
  final int position;
  const QueueRow({
    required this.feedUrl,
    required this.guid,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['feed_url'] = Variable<String>(feedUrl);
    map['guid'] = Variable<String>(guid);
    map['position'] = Variable<int>(position);
    return map;
  }

  QueueEntriesCompanion toCompanion(bool nullToAbsent) {
    return QueueEntriesCompanion(
      feedUrl: Value(feedUrl),
      guid: Value(guid),
      position: Value(position),
    );
  }

  factory QueueRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return QueueRow(
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      guid: serializer.fromJson<String>(json['guid']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'feedUrl': serializer.toJson<String>(feedUrl),
      'guid': serializer.toJson<String>(guid),
      'position': serializer.toJson<int>(position),
    };
  }

  QueueRow copyWith({String? feedUrl, String? guid, int? position}) => QueueRow(
    feedUrl: feedUrl ?? this.feedUrl,
    guid: guid ?? this.guid,
    position: position ?? this.position,
  );
  QueueRow copyWithCompanion(QueueEntriesCompanion data) {
    return QueueRow(
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      guid: data.guid.present ? data.guid.value : this.guid,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('QueueRow(')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(feedUrl, guid, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is QueueRow &&
          other.feedUrl == this.feedUrl &&
          other.guid == this.guid &&
          other.position == this.position);
}

class QueueEntriesCompanion extends UpdateCompanion<QueueRow> {
  final Value<String> feedUrl;
  final Value<String> guid;
  final Value<int> position;
  final Value<int> rowid;
  const QueueEntriesCompanion({
    this.feedUrl = const Value.absent(),
    this.guid = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  QueueEntriesCompanion.insert({
    required String feedUrl,
    required String guid,
    required int position,
    this.rowid = const Value.absent(),
  }) : feedUrl = Value(feedUrl),
       guid = Value(guid),
       position = Value(position);
  static Insertable<QueueRow> custom({
    Expression<String>? feedUrl,
    Expression<String>? guid,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (feedUrl != null) 'feed_url': feedUrl,
      if (guid != null) 'guid': guid,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  QueueEntriesCompanion copyWith({
    Value<String>? feedUrl,
    Value<String>? guid,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return QueueEntriesCompanion(
      feedUrl: feedUrl ?? this.feedUrl,
      guid: guid ?? this.guid,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('QueueEntriesCompanion(')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PodcastSettingsTable extends PodcastSettings
    with TableInfo<$PodcastSettingsTable, PodcastSettingsRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PodcastSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _autoDownloadMeta = const VerificationMeta(
    'autoDownload',
  );
  @override
  late final GeneratedColumn<bool> autoDownload = GeneratedColumn<bool>(
    'auto_download',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("auto_download" IN (0, 1))',
    ),
  );
  static const VerificationMeta _keepDownloadsMeta = const VerificationMeta(
    'keepDownloads',
  );
  @override
  late final GeneratedColumn<int> keepDownloads = GeneratedColumn<int>(
    'keep_downloads',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _newEpisodesMeta = const VerificationMeta(
    'newEpisodes',
  );
  @override
  late final GeneratedColumn<String> newEpisodes = GeneratedColumn<String>(
    'new_episodes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _speedMeta = const VerificationMeta('speed');
  @override
  late final GeneratedColumn<double> speed = GeneratedColumn<double>(
    'speed',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _normalizeVolumeMeta = const VerificationMeta(
    'normalizeVolume',
  );
  @override
  late final GeneratedColumn<bool> normalizeVolume = GeneratedColumn<bool>(
    'normalize_volume',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("normalize_volume" IN (0, 1))',
    ),
  );
  static const VerificationMeta _skipModesMeta = const VerificationMeta(
    'skipModes',
  );
  @override
  late final GeneratedColumn<String> skipModes = GeneratedColumn<String>(
    'skip_modes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    feedUrl,
    autoDownload,
    keepDownloads,
    newEpisodes,
    speed,
    normalizeVolume,
    skipModes,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'podcast_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<PodcastSettingsRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('auto_download')) {
      context.handle(
        _autoDownloadMeta,
        autoDownload.isAcceptableOrUnknown(
          data['auto_download']!,
          _autoDownloadMeta,
        ),
      );
    }
    if (data.containsKey('keep_downloads')) {
      context.handle(
        _keepDownloadsMeta,
        keepDownloads.isAcceptableOrUnknown(
          data['keep_downloads']!,
          _keepDownloadsMeta,
        ),
      );
    }
    if (data.containsKey('new_episodes')) {
      context.handle(
        _newEpisodesMeta,
        newEpisodes.isAcceptableOrUnknown(
          data['new_episodes']!,
          _newEpisodesMeta,
        ),
      );
    }
    if (data.containsKey('speed')) {
      context.handle(
        _speedMeta,
        speed.isAcceptableOrUnknown(data['speed']!, _speedMeta),
      );
    }
    if (data.containsKey('normalize_volume')) {
      context.handle(
        _normalizeVolumeMeta,
        normalizeVolume.isAcceptableOrUnknown(
          data['normalize_volume']!,
          _normalizeVolumeMeta,
        ),
      );
    }
    if (data.containsKey('skip_modes')) {
      context.handle(
        _skipModesMeta,
        skipModes.isAcceptableOrUnknown(data['skip_modes']!, _skipModesMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {feedUrl};
  @override
  PodcastSettingsRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PodcastSettingsRow(
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      autoDownload: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_download'],
      ),
      keepDownloads: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}keep_downloads'],
      ),
      newEpisodes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}new_episodes'],
      ),
      speed: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}speed'],
      ),
      normalizeVolume: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}normalize_volume'],
      ),
      skipModes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}skip_modes'],
      ),
    );
  }

  @override
  $PodcastSettingsTable createAlias(String alias) {
    return $PodcastSettingsTable(attachedDatabase, alias);
  }
}

class PodcastSettingsRow extends DataClass
    implements Insertable<PodcastSettingsRow> {
  final String feedUrl;
  final bool? autoDownload;
  final int? keepDownloads;
  final String? newEpisodes;
  final double? speed;
  final bool? normalizeVolume;

  /// `category=mode` pairs, comma-separated (only the overridden categories).
  final String? skipModes;
  const PodcastSettingsRow({
    required this.feedUrl,
    this.autoDownload,
    this.keepDownloads,
    this.newEpisodes,
    this.speed,
    this.normalizeVolume,
    this.skipModes,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['feed_url'] = Variable<String>(feedUrl);
    if (!nullToAbsent || autoDownload != null) {
      map['auto_download'] = Variable<bool>(autoDownload);
    }
    if (!nullToAbsent || keepDownloads != null) {
      map['keep_downloads'] = Variable<int>(keepDownloads);
    }
    if (!nullToAbsent || newEpisodes != null) {
      map['new_episodes'] = Variable<String>(newEpisodes);
    }
    if (!nullToAbsent || speed != null) {
      map['speed'] = Variable<double>(speed);
    }
    if (!nullToAbsent || normalizeVolume != null) {
      map['normalize_volume'] = Variable<bool>(normalizeVolume);
    }
    if (!nullToAbsent || skipModes != null) {
      map['skip_modes'] = Variable<String>(skipModes);
    }
    return map;
  }

  PodcastSettingsCompanion toCompanion(bool nullToAbsent) {
    return PodcastSettingsCompanion(
      feedUrl: Value(feedUrl),
      autoDownload: autoDownload == null && nullToAbsent
          ? const Value.absent()
          : Value(autoDownload),
      keepDownloads: keepDownloads == null && nullToAbsent
          ? const Value.absent()
          : Value(keepDownloads),
      newEpisodes: newEpisodes == null && nullToAbsent
          ? const Value.absent()
          : Value(newEpisodes),
      speed: speed == null && nullToAbsent
          ? const Value.absent()
          : Value(speed),
      normalizeVolume: normalizeVolume == null && nullToAbsent
          ? const Value.absent()
          : Value(normalizeVolume),
      skipModes: skipModes == null && nullToAbsent
          ? const Value.absent()
          : Value(skipModes),
    );
  }

  factory PodcastSettingsRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PodcastSettingsRow(
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      autoDownload: serializer.fromJson<bool?>(json['autoDownload']),
      keepDownloads: serializer.fromJson<int?>(json['keepDownloads']),
      newEpisodes: serializer.fromJson<String?>(json['newEpisodes']),
      speed: serializer.fromJson<double?>(json['speed']),
      normalizeVolume: serializer.fromJson<bool?>(json['normalizeVolume']),
      skipModes: serializer.fromJson<String?>(json['skipModes']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'feedUrl': serializer.toJson<String>(feedUrl),
      'autoDownload': serializer.toJson<bool?>(autoDownload),
      'keepDownloads': serializer.toJson<int?>(keepDownloads),
      'newEpisodes': serializer.toJson<String?>(newEpisodes),
      'speed': serializer.toJson<double?>(speed),
      'normalizeVolume': serializer.toJson<bool?>(normalizeVolume),
      'skipModes': serializer.toJson<String?>(skipModes),
    };
  }

  PodcastSettingsRow copyWith({
    String? feedUrl,
    Value<bool?> autoDownload = const Value.absent(),
    Value<int?> keepDownloads = const Value.absent(),
    Value<String?> newEpisodes = const Value.absent(),
    Value<double?> speed = const Value.absent(),
    Value<bool?> normalizeVolume = const Value.absent(),
    Value<String?> skipModes = const Value.absent(),
  }) => PodcastSettingsRow(
    feedUrl: feedUrl ?? this.feedUrl,
    autoDownload: autoDownload.present ? autoDownload.value : this.autoDownload,
    keepDownloads: keepDownloads.present
        ? keepDownloads.value
        : this.keepDownloads,
    newEpisodes: newEpisodes.present ? newEpisodes.value : this.newEpisodes,
    speed: speed.present ? speed.value : this.speed,
    normalizeVolume: normalizeVolume.present
        ? normalizeVolume.value
        : this.normalizeVolume,
    skipModes: skipModes.present ? skipModes.value : this.skipModes,
  );
  PodcastSettingsRow copyWithCompanion(PodcastSettingsCompanion data) {
    return PodcastSettingsRow(
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      autoDownload: data.autoDownload.present
          ? data.autoDownload.value
          : this.autoDownload,
      keepDownloads: data.keepDownloads.present
          ? data.keepDownloads.value
          : this.keepDownloads,
      newEpisodes: data.newEpisodes.present
          ? data.newEpisodes.value
          : this.newEpisodes,
      speed: data.speed.present ? data.speed.value : this.speed,
      normalizeVolume: data.normalizeVolume.present
          ? data.normalizeVolume.value
          : this.normalizeVolume,
      skipModes: data.skipModes.present ? data.skipModes.value : this.skipModes,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PodcastSettingsRow(')
          ..write('feedUrl: $feedUrl, ')
          ..write('autoDownload: $autoDownload, ')
          ..write('keepDownloads: $keepDownloads, ')
          ..write('newEpisodes: $newEpisodes, ')
          ..write('speed: $speed, ')
          ..write('normalizeVolume: $normalizeVolume, ')
          ..write('skipModes: $skipModes')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    feedUrl,
    autoDownload,
    keepDownloads,
    newEpisodes,
    speed,
    normalizeVolume,
    skipModes,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PodcastSettingsRow &&
          other.feedUrl == this.feedUrl &&
          other.autoDownload == this.autoDownload &&
          other.keepDownloads == this.keepDownloads &&
          other.newEpisodes == this.newEpisodes &&
          other.speed == this.speed &&
          other.normalizeVolume == this.normalizeVolume &&
          other.skipModes == this.skipModes);
}

class PodcastSettingsCompanion extends UpdateCompanion<PodcastSettingsRow> {
  final Value<String> feedUrl;
  final Value<bool?> autoDownload;
  final Value<int?> keepDownloads;
  final Value<String?> newEpisodes;
  final Value<double?> speed;
  final Value<bool?> normalizeVolume;
  final Value<String?> skipModes;
  final Value<int> rowid;
  const PodcastSettingsCompanion({
    this.feedUrl = const Value.absent(),
    this.autoDownload = const Value.absent(),
    this.keepDownloads = const Value.absent(),
    this.newEpisodes = const Value.absent(),
    this.speed = const Value.absent(),
    this.normalizeVolume = const Value.absent(),
    this.skipModes = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PodcastSettingsCompanion.insert({
    required String feedUrl,
    this.autoDownload = const Value.absent(),
    this.keepDownloads = const Value.absent(),
    this.newEpisodes = const Value.absent(),
    this.speed = const Value.absent(),
    this.normalizeVolume = const Value.absent(),
    this.skipModes = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : feedUrl = Value(feedUrl);
  static Insertable<PodcastSettingsRow> custom({
    Expression<String>? feedUrl,
    Expression<bool>? autoDownload,
    Expression<int>? keepDownloads,
    Expression<String>? newEpisodes,
    Expression<double>? speed,
    Expression<bool>? normalizeVolume,
    Expression<String>? skipModes,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (feedUrl != null) 'feed_url': feedUrl,
      if (autoDownload != null) 'auto_download': autoDownload,
      if (keepDownloads != null) 'keep_downloads': keepDownloads,
      if (newEpisodes != null) 'new_episodes': newEpisodes,
      if (speed != null) 'speed': speed,
      if (normalizeVolume != null) 'normalize_volume': normalizeVolume,
      if (skipModes != null) 'skip_modes': skipModes,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PodcastSettingsCompanion copyWith({
    Value<String>? feedUrl,
    Value<bool?>? autoDownload,
    Value<int?>? keepDownloads,
    Value<String?>? newEpisodes,
    Value<double?>? speed,
    Value<bool?>? normalizeVolume,
    Value<String?>? skipModes,
    Value<int>? rowid,
  }) {
    return PodcastSettingsCompanion(
      feedUrl: feedUrl ?? this.feedUrl,
      autoDownload: autoDownload ?? this.autoDownload,
      keepDownloads: keepDownloads ?? this.keepDownloads,
      newEpisodes: newEpisodes ?? this.newEpisodes,
      speed: speed ?? this.speed,
      normalizeVolume: normalizeVolume ?? this.normalizeVolume,
      skipModes: skipModes ?? this.skipModes,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (autoDownload.present) {
      map['auto_download'] = Variable<bool>(autoDownload.value);
    }
    if (keepDownloads.present) {
      map['keep_downloads'] = Variable<int>(keepDownloads.value);
    }
    if (newEpisodes.present) {
      map['new_episodes'] = Variable<String>(newEpisodes.value);
    }
    if (speed.present) {
      map['speed'] = Variable<double>(speed.value);
    }
    if (normalizeVolume.present) {
      map['normalize_volume'] = Variable<bool>(normalizeVolume.value);
    }
    if (skipModes.present) {
      map['skip_modes'] = Variable<String>(skipModes.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PodcastSettingsCompanion(')
          ..write('feedUrl: $feedUrl, ')
          ..write('autoDownload: $autoDownload, ')
          ..write('keepDownloads: $keepDownloads, ')
          ..write('newEpisodes: $newEpisodes, ')
          ..write('speed: $speed, ')
          ..write('normalizeVolume: $normalizeVolume, ')
          ..write('skipModes: $skipModes, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncActionsTable extends SyncActions
    with TableInfo<$SyncActionsTable, SyncActionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncActionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startedMeta = const VerificationMeta(
    'started',
  );
  @override
  late final GeneratedColumn<int> started = GeneratedColumn<int>(
    'started',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalMeta = const VerificationMeta('total');
  @override
  late final GeneratedColumn<int> total = GeneratedColumn<int>(
    'total',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<DateTime> at = GeneratedColumn<DateTime>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    feedUrl,
    guid,
    action,
    started,
    position,
    total,
    at,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_actions';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncActionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    } else if (isInserting) {
      context.missing(_guidMeta);
    }
    if (data.containsKey('action')) {
      context.handle(
        _actionMeta,
        action.isAcceptableOrUnknown(data['action']!, _actionMeta),
      );
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('started')) {
      context.handle(
        _startedMeta,
        started.isAcceptableOrUnknown(data['started']!, _startedMeta),
      );
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    }
    if (data.containsKey('total')) {
      context.handle(
        _totalMeta,
        total.isAcceptableOrUnknown(data['total']!, _totalMeta),
      );
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncActionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncActionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      )!,
      action: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action'],
      )!,
      started: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}started'],
      ),
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      ),
      total: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total'],
      ),
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $SyncActionsTable createAlias(String alias) {
    return $SyncActionsTable(attachedDatabase, alias);
  }
}

class SyncActionRow extends DataClass implements Insertable<SyncActionRow> {
  final int id;
  final String feedUrl;
  final String guid;

  /// `play` or `new`.
  final String action;

  /// Seconds, for `play`.
  final int? started;
  final int? position;
  final int? total;
  final DateTime at;
  const SyncActionRow({
    required this.id,
    required this.feedUrl,
    required this.guid,
    required this.action,
    this.started,
    this.position,
    this.total,
    required this.at,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['feed_url'] = Variable<String>(feedUrl);
    map['guid'] = Variable<String>(guid);
    map['action'] = Variable<String>(action);
    if (!nullToAbsent || started != null) {
      map['started'] = Variable<int>(started);
    }
    if (!nullToAbsent || position != null) {
      map['position'] = Variable<int>(position);
    }
    if (!nullToAbsent || total != null) {
      map['total'] = Variable<int>(total);
    }
    map['at'] = Variable<DateTime>(at);
    return map;
  }

  SyncActionsCompanion toCompanion(bool nullToAbsent) {
    return SyncActionsCompanion(
      id: Value(id),
      feedUrl: Value(feedUrl),
      guid: Value(guid),
      action: Value(action),
      started: started == null && nullToAbsent
          ? const Value.absent()
          : Value(started),
      position: position == null && nullToAbsent
          ? const Value.absent()
          : Value(position),
      total: total == null && nullToAbsent
          ? const Value.absent()
          : Value(total),
      at: Value(at),
    );
  }

  factory SyncActionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncActionRow(
      id: serializer.fromJson<int>(json['id']),
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      guid: serializer.fromJson<String>(json['guid']),
      action: serializer.fromJson<String>(json['action']),
      started: serializer.fromJson<int?>(json['started']),
      position: serializer.fromJson<int?>(json['position']),
      total: serializer.fromJson<int?>(json['total']),
      at: serializer.fromJson<DateTime>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'feedUrl': serializer.toJson<String>(feedUrl),
      'guid': serializer.toJson<String>(guid),
      'action': serializer.toJson<String>(action),
      'started': serializer.toJson<int?>(started),
      'position': serializer.toJson<int?>(position),
      'total': serializer.toJson<int?>(total),
      'at': serializer.toJson<DateTime>(at),
    };
  }

  SyncActionRow copyWith({
    int? id,
    String? feedUrl,
    String? guid,
    String? action,
    Value<int?> started = const Value.absent(),
    Value<int?> position = const Value.absent(),
    Value<int?> total = const Value.absent(),
    DateTime? at,
  }) => SyncActionRow(
    id: id ?? this.id,
    feedUrl: feedUrl ?? this.feedUrl,
    guid: guid ?? this.guid,
    action: action ?? this.action,
    started: started.present ? started.value : this.started,
    position: position.present ? position.value : this.position,
    total: total.present ? total.value : this.total,
    at: at ?? this.at,
  );
  SyncActionRow copyWithCompanion(SyncActionsCompanion data) {
    return SyncActionRow(
      id: data.id.present ? data.id.value : this.id,
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      guid: data.guid.present ? data.guid.value : this.guid,
      action: data.action.present ? data.action.value : this.action,
      started: data.started.present ? data.started.value : this.started,
      position: data.position.present ? data.position.value : this.position,
      total: data.total.present ? data.total.value : this.total,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncActionRow(')
          ..write('id: $id, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('action: $action, ')
          ..write('started: $started, ')
          ..write('position: $position, ')
          ..write('total: $total, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, feedUrl, guid, action, started, position, total, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncActionRow &&
          other.id == this.id &&
          other.feedUrl == this.feedUrl &&
          other.guid == this.guid &&
          other.action == this.action &&
          other.started == this.started &&
          other.position == this.position &&
          other.total == this.total &&
          other.at == this.at);
}

class SyncActionsCompanion extends UpdateCompanion<SyncActionRow> {
  final Value<int> id;
  final Value<String> feedUrl;
  final Value<String> guid;
  final Value<String> action;
  final Value<int?> started;
  final Value<int?> position;
  final Value<int?> total;
  final Value<DateTime> at;
  const SyncActionsCompanion({
    this.id = const Value.absent(),
    this.feedUrl = const Value.absent(),
    this.guid = const Value.absent(),
    this.action = const Value.absent(),
    this.started = const Value.absent(),
    this.position = const Value.absent(),
    this.total = const Value.absent(),
    this.at = const Value.absent(),
  });
  SyncActionsCompanion.insert({
    this.id = const Value.absent(),
    required String feedUrl,
    required String guid,
    required String action,
    this.started = const Value.absent(),
    this.position = const Value.absent(),
    this.total = const Value.absent(),
    required DateTime at,
  }) : feedUrl = Value(feedUrl),
       guid = Value(guid),
       action = Value(action),
       at = Value(at);
  static Insertable<SyncActionRow> custom({
    Expression<int>? id,
    Expression<String>? feedUrl,
    Expression<String>? guid,
    Expression<String>? action,
    Expression<int>? started,
    Expression<int>? position,
    Expression<int>? total,
    Expression<DateTime>? at,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (feedUrl != null) 'feed_url': feedUrl,
      if (guid != null) 'guid': guid,
      if (action != null) 'action': action,
      if (started != null) 'started': started,
      if (position != null) 'position': position,
      if (total != null) 'total': total,
      if (at != null) 'at': at,
    });
  }

  SyncActionsCompanion copyWith({
    Value<int>? id,
    Value<String>? feedUrl,
    Value<String>? guid,
    Value<String>? action,
    Value<int?>? started,
    Value<int?>? position,
    Value<int?>? total,
    Value<DateTime>? at,
  }) {
    return SyncActionsCompanion(
      id: id ?? this.id,
      feedUrl: feedUrl ?? this.feedUrl,
      guid: guid ?? this.guid,
      action: action ?? this.action,
      started: started ?? this.started,
      position: position ?? this.position,
      total: total ?? this.total,
      at: at ?? this.at,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (started.present) {
      map['started'] = Variable<int>(started.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (total.present) {
      map['total'] = Variable<int>(total.value);
    }
    if (at.present) {
      map['at'] = Variable<DateTime>(at.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncActionsCompanion(')
          ..write('id: $id, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('action: $action, ')
          ..write('started: $started, ')
          ..write('position: $position, ')
          ..write('total: $total, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }
}

class $SettingsTable extends Settings
    with TableInfo<$SettingsTable, SettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<SettingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  SettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SettingRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $SettingsTable createAlias(String alias) {
    return $SettingsTable(attachedDatabase, alias);
  }
}

class SettingRow extends DataClass implements Insertable<SettingRow> {
  final String key;
  final String value;
  const SettingRow({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  SettingsCompanion toCompanion(bool nullToAbsent) {
    return SettingsCompanion(key: Value(key), value: Value(value));
  }

  factory SettingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SettingRow(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  SettingRow copyWith({String? key, String? value}) =>
      SettingRow(key: key ?? this.key, value: value ?? this.value);
  SettingRow copyWithCompanion(SettingsCompanion data) {
    return SettingRow(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SettingRow(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SettingRow &&
          other.key == this.key &&
          other.value == this.value);
}

class SettingsCompanion extends UpdateCompanion<SettingRow> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const SettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<SettingRow> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return SettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AdMarksTable extends AdMarks with TableInfo<$AdMarksTable, AdMarkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AdMarksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _feedUrlMeta = const VerificationMeta(
    'feedUrl',
  );
  @override
  late final GeneratedColumn<String> feedUrl = GeneratedColumn<String>(
    'feed_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _guidMeta = const VerificationMeta('guid');
  @override
  late final GeneratedColumn<String> guid = GeneratedColumn<String>(
    'guid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<MarkLabel, String> label =
      GeneratedColumn<String>(
        'label',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<MarkLabel>($AdMarksTable.$converterlabel);
  static const VerificationMeta _fileDurationMsMeta = const VerificationMeta(
    'fileDurationMs',
  );
  @override
  late final GeneratedColumn<int> fileDurationMs = GeneratedColumn<int>(
    'file_duration_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _modelIdMeta = const VerificationMeta(
    'modelId',
  );
  @override
  late final GeneratedColumn<String> modelId = GeneratedColumn<String>(
    'model_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _podcastTitleMeta = const VerificationMeta(
    'podcastTitle',
  );
  @override
  late final GeneratedColumn<String> podcastTitle = GeneratedColumn<String>(
    'podcast_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _episodeTitleMeta = const VerificationMeta(
    'episodeTitle',
  );
  @override
  late final GeneratedColumn<String> episodeTitle = GeneratedColumn<String>(
    'episode_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _audioUrlMeta = const VerificationMeta(
    'audioUrl',
  );
  @override
  late final GeneratedColumn<String> audioUrl = GeneratedColumn<String>(
    'audio_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _createdMeta = const VerificationMeta(
    'created',
  );
  @override
  late final GeneratedColumn<DateTime> created = GeneratedColumn<DateTime>(
    'created',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    feedUrl,
    guid,
    startMs,
    endMs,
    label,
    fileDurationMs,
    modelId,
    podcastTitle,
    episodeTitle,
    audioUrl,
    created,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ad_marks';
  @override
  VerificationContext validateIntegrity(
    Insertable<AdMarkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('feed_url')) {
      context.handle(
        _feedUrlMeta,
        feedUrl.isAcceptableOrUnknown(data['feed_url']!, _feedUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_feedUrlMeta);
    }
    if (data.containsKey('guid')) {
      context.handle(
        _guidMeta,
        guid.isAcceptableOrUnknown(data['guid']!, _guidMeta),
      );
    } else if (isInserting) {
      context.missing(_guidMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    if (data.containsKey('file_duration_ms')) {
      context.handle(
        _fileDurationMsMeta,
        fileDurationMs.isAcceptableOrUnknown(
          data['file_duration_ms']!,
          _fileDurationMsMeta,
        ),
      );
    }
    if (data.containsKey('model_id')) {
      context.handle(
        _modelIdMeta,
        modelId.isAcceptableOrUnknown(data['model_id']!, _modelIdMeta),
      );
    }
    if (data.containsKey('podcast_title')) {
      context.handle(
        _podcastTitleMeta,
        podcastTitle.isAcceptableOrUnknown(
          data['podcast_title']!,
          _podcastTitleMeta,
        ),
      );
    }
    if (data.containsKey('episode_title')) {
      context.handle(
        _episodeTitleMeta,
        episodeTitle.isAcceptableOrUnknown(
          data['episode_title']!,
          _episodeTitleMeta,
        ),
      );
    }
    if (data.containsKey('audio_url')) {
      context.handle(
        _audioUrlMeta,
        audioUrl.isAcceptableOrUnknown(data['audio_url']!, _audioUrlMeta),
      );
    }
    if (data.containsKey('created')) {
      context.handle(
        _createdMeta,
        created.isAcceptableOrUnknown(data['created']!, _createdMeta),
      );
    } else if (isInserting) {
      context.missing(_createdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AdMarkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AdMarkRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      feedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feed_url'],
      )!,
      guid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}guid'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
      label: $AdMarksTable.$converterlabel.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}label'],
        )!,
      ),
      fileDurationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_duration_ms'],
      ),
      modelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_id'],
      ),
      podcastTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}podcast_title'],
      )!,
      episodeTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}episode_title'],
      )!,
      audioUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audio_url'],
      )!,
      created: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created'],
      )!,
    );
  }

  @override
  $AdMarksTable createAlias(String alias) {
    return $AdMarksTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<MarkLabel, String, String> $converterlabel =
      const EnumNameConverter<MarkLabel>(MarkLabel.values);
}

class AdMarkRow extends DataClass implements Insertable<AdMarkRow> {
  final int id;
  final String feedUrl;
  final String guid;
  final int startMs;
  final int endMs;
  final MarkLabel label;
  final int? fileDurationMs;
  final String? modelId;
  final String podcastTitle;
  final String episodeTitle;
  final String audioUrl;
  final DateTime created;
  const AdMarkRow({
    required this.id,
    required this.feedUrl,
    required this.guid,
    required this.startMs,
    required this.endMs,
    required this.label,
    this.fileDurationMs,
    this.modelId,
    required this.podcastTitle,
    required this.episodeTitle,
    required this.audioUrl,
    required this.created,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['feed_url'] = Variable<String>(feedUrl);
    map['guid'] = Variable<String>(guid);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    {
      map['label'] = Variable<String>(
        $AdMarksTable.$converterlabel.toSql(label),
      );
    }
    if (!nullToAbsent || fileDurationMs != null) {
      map['file_duration_ms'] = Variable<int>(fileDurationMs);
    }
    if (!nullToAbsent || modelId != null) {
      map['model_id'] = Variable<String>(modelId);
    }
    map['podcast_title'] = Variable<String>(podcastTitle);
    map['episode_title'] = Variable<String>(episodeTitle);
    map['audio_url'] = Variable<String>(audioUrl);
    map['created'] = Variable<DateTime>(created);
    return map;
  }

  AdMarksCompanion toCompanion(bool nullToAbsent) {
    return AdMarksCompanion(
      id: Value(id),
      feedUrl: Value(feedUrl),
      guid: Value(guid),
      startMs: Value(startMs),
      endMs: Value(endMs),
      label: Value(label),
      fileDurationMs: fileDurationMs == null && nullToAbsent
          ? const Value.absent()
          : Value(fileDurationMs),
      modelId: modelId == null && nullToAbsent
          ? const Value.absent()
          : Value(modelId),
      podcastTitle: Value(podcastTitle),
      episodeTitle: Value(episodeTitle),
      audioUrl: Value(audioUrl),
      created: Value(created),
    );
  }

  factory AdMarkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AdMarkRow(
      id: serializer.fromJson<int>(json['id']),
      feedUrl: serializer.fromJson<String>(json['feedUrl']),
      guid: serializer.fromJson<String>(json['guid']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
      label: $AdMarksTable.$converterlabel.fromJson(
        serializer.fromJson<String>(json['label']),
      ),
      fileDurationMs: serializer.fromJson<int?>(json['fileDurationMs']),
      modelId: serializer.fromJson<String?>(json['modelId']),
      podcastTitle: serializer.fromJson<String>(json['podcastTitle']),
      episodeTitle: serializer.fromJson<String>(json['episodeTitle']),
      audioUrl: serializer.fromJson<String>(json['audioUrl']),
      created: serializer.fromJson<DateTime>(json['created']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'feedUrl': serializer.toJson<String>(feedUrl),
      'guid': serializer.toJson<String>(guid),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
      'label': serializer.toJson<String>(
        $AdMarksTable.$converterlabel.toJson(label),
      ),
      'fileDurationMs': serializer.toJson<int?>(fileDurationMs),
      'modelId': serializer.toJson<String?>(modelId),
      'podcastTitle': serializer.toJson<String>(podcastTitle),
      'episodeTitle': serializer.toJson<String>(episodeTitle),
      'audioUrl': serializer.toJson<String>(audioUrl),
      'created': serializer.toJson<DateTime>(created),
    };
  }

  AdMarkRow copyWith({
    int? id,
    String? feedUrl,
    String? guid,
    int? startMs,
    int? endMs,
    MarkLabel? label,
    Value<int?> fileDurationMs = const Value.absent(),
    Value<String?> modelId = const Value.absent(),
    String? podcastTitle,
    String? episodeTitle,
    String? audioUrl,
    DateTime? created,
  }) => AdMarkRow(
    id: id ?? this.id,
    feedUrl: feedUrl ?? this.feedUrl,
    guid: guid ?? this.guid,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    label: label ?? this.label,
    fileDurationMs: fileDurationMs.present
        ? fileDurationMs.value
        : this.fileDurationMs,
    modelId: modelId.present ? modelId.value : this.modelId,
    podcastTitle: podcastTitle ?? this.podcastTitle,
    episodeTitle: episodeTitle ?? this.episodeTitle,
    audioUrl: audioUrl ?? this.audioUrl,
    created: created ?? this.created,
  );
  AdMarkRow copyWithCompanion(AdMarksCompanion data) {
    return AdMarkRow(
      id: data.id.present ? data.id.value : this.id,
      feedUrl: data.feedUrl.present ? data.feedUrl.value : this.feedUrl,
      guid: data.guid.present ? data.guid.value : this.guid,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      label: data.label.present ? data.label.value : this.label,
      fileDurationMs: data.fileDurationMs.present
          ? data.fileDurationMs.value
          : this.fileDurationMs,
      modelId: data.modelId.present ? data.modelId.value : this.modelId,
      podcastTitle: data.podcastTitle.present
          ? data.podcastTitle.value
          : this.podcastTitle,
      episodeTitle: data.episodeTitle.present
          ? data.episodeTitle.value
          : this.episodeTitle,
      audioUrl: data.audioUrl.present ? data.audioUrl.value : this.audioUrl,
      created: data.created.present ? data.created.value : this.created,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AdMarkRow(')
          ..write('id: $id, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('label: $label, ')
          ..write('fileDurationMs: $fileDurationMs, ')
          ..write('modelId: $modelId, ')
          ..write('podcastTitle: $podcastTitle, ')
          ..write('episodeTitle: $episodeTitle, ')
          ..write('audioUrl: $audioUrl, ')
          ..write('created: $created')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    feedUrl,
    guid,
    startMs,
    endMs,
    label,
    fileDurationMs,
    modelId,
    podcastTitle,
    episodeTitle,
    audioUrl,
    created,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AdMarkRow &&
          other.id == this.id &&
          other.feedUrl == this.feedUrl &&
          other.guid == this.guid &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          other.label == this.label &&
          other.fileDurationMs == this.fileDurationMs &&
          other.modelId == this.modelId &&
          other.podcastTitle == this.podcastTitle &&
          other.episodeTitle == this.episodeTitle &&
          other.audioUrl == this.audioUrl &&
          other.created == this.created);
}

class AdMarksCompanion extends UpdateCompanion<AdMarkRow> {
  final Value<int> id;
  final Value<String> feedUrl;
  final Value<String> guid;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<MarkLabel> label;
  final Value<int?> fileDurationMs;
  final Value<String?> modelId;
  final Value<String> podcastTitle;
  final Value<String> episodeTitle;
  final Value<String> audioUrl;
  final Value<DateTime> created;
  const AdMarksCompanion({
    this.id = const Value.absent(),
    this.feedUrl = const Value.absent(),
    this.guid = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.label = const Value.absent(),
    this.fileDurationMs = const Value.absent(),
    this.modelId = const Value.absent(),
    this.podcastTitle = const Value.absent(),
    this.episodeTitle = const Value.absent(),
    this.audioUrl = const Value.absent(),
    this.created = const Value.absent(),
  });
  AdMarksCompanion.insert({
    this.id = const Value.absent(),
    required String feedUrl,
    required String guid,
    required int startMs,
    required int endMs,
    required MarkLabel label,
    this.fileDurationMs = const Value.absent(),
    this.modelId = const Value.absent(),
    this.podcastTitle = const Value.absent(),
    this.episodeTitle = const Value.absent(),
    this.audioUrl = const Value.absent(),
    required DateTime created,
  }) : feedUrl = Value(feedUrl),
       guid = Value(guid),
       startMs = Value(startMs),
       endMs = Value(endMs),
       label = Value(label),
       created = Value(created);
  static Insertable<AdMarkRow> custom({
    Expression<int>? id,
    Expression<String>? feedUrl,
    Expression<String>? guid,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<String>? label,
    Expression<int>? fileDurationMs,
    Expression<String>? modelId,
    Expression<String>? podcastTitle,
    Expression<String>? episodeTitle,
    Expression<String>? audioUrl,
    Expression<DateTime>? created,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (feedUrl != null) 'feed_url': feedUrl,
      if (guid != null) 'guid': guid,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (label != null) 'label': label,
      if (fileDurationMs != null) 'file_duration_ms': fileDurationMs,
      if (modelId != null) 'model_id': modelId,
      if (podcastTitle != null) 'podcast_title': podcastTitle,
      if (episodeTitle != null) 'episode_title': episodeTitle,
      if (audioUrl != null) 'audio_url': audioUrl,
      if (created != null) 'created': created,
    });
  }

  AdMarksCompanion copyWith({
    Value<int>? id,
    Value<String>? feedUrl,
    Value<String>? guid,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<MarkLabel>? label,
    Value<int?>? fileDurationMs,
    Value<String?>? modelId,
    Value<String>? podcastTitle,
    Value<String>? episodeTitle,
    Value<String>? audioUrl,
    Value<DateTime>? created,
  }) {
    return AdMarksCompanion(
      id: id ?? this.id,
      feedUrl: feedUrl ?? this.feedUrl,
      guid: guid ?? this.guid,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      label: label ?? this.label,
      fileDurationMs: fileDurationMs ?? this.fileDurationMs,
      modelId: modelId ?? this.modelId,
      podcastTitle: podcastTitle ?? this.podcastTitle,
      episodeTitle: episodeTitle ?? this.episodeTitle,
      audioUrl: audioUrl ?? this.audioUrl,
      created: created ?? this.created,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (feedUrl.present) {
      map['feed_url'] = Variable<String>(feedUrl.value);
    }
    if (guid.present) {
      map['guid'] = Variable<String>(guid.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(
        $AdMarksTable.$converterlabel.toSql(label.value),
      );
    }
    if (fileDurationMs.present) {
      map['file_duration_ms'] = Variable<int>(fileDurationMs.value);
    }
    if (modelId.present) {
      map['model_id'] = Variable<String>(modelId.value);
    }
    if (podcastTitle.present) {
      map['podcast_title'] = Variable<String>(podcastTitle.value);
    }
    if (episodeTitle.present) {
      map['episode_title'] = Variable<String>(episodeTitle.value);
    }
    if (audioUrl.present) {
      map['audio_url'] = Variable<String>(audioUrl.value);
    }
    if (created.present) {
      map['created'] = Variable<DateTime>(created.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AdMarksCompanion(')
          ..write('id: $id, ')
          ..write('feedUrl: $feedUrl, ')
          ..write('guid: $guid, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('label: $label, ')
          ..write('fileDurationMs: $fileDurationMs, ')
          ..write('modelId: $modelId, ')
          ..write('podcastTitle: $podcastTitle, ')
          ..write('episodeTitle: $episodeTitle, ')
          ..write('audioUrl: $audioUrl, ')
          ..write('created: $created')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PodcastsTable podcasts = $PodcastsTable(this);
  late final $EpisodesTable episodes = $EpisodesTable(this);
  late final $SegmentsTable segments = $SegmentsTable(this);
  late final $QueueEntriesTable queueEntries = $QueueEntriesTable(this);
  late final $PodcastSettingsTable podcastSettings = $PodcastSettingsTable(
    this,
  );
  late final $SyncActionsTable syncActions = $SyncActionsTable(this);
  late final $SettingsTable settings = $SettingsTable(this);
  late final $AdMarksTable adMarks = $AdMarksTable(this);
  late final Index episodesNew = Index(
    'episodes_new',
    'CREATE INDEX episodes_new ON episodes (is_new, published)',
  );
  late final Index episodesFeedPublished = Index(
    'episodes_feed_published',
    'CREATE INDEX episodes_feed_published ON episodes (feed_url, published)',
  );
  late final Index segmentsEpisode = Index(
    'segments_episode',
    'CREATE INDEX segments_episode ON segments (feed_url, guid)',
  );
  late final Index adMarksEpisode = Index(
    'ad_marks_episode',
    'CREATE INDEX ad_marks_episode ON ad_marks (feed_url, guid)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    podcasts,
    episodes,
    segments,
    queueEntries,
    podcastSettings,
    syncActions,
    settings,
    adMarks,
    episodesNew,
    episodesFeedPublished,
    segmentsEpisode,
    adMarksEpisode,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'podcasts',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('episodes', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$PodcastsTableCreateCompanionBuilder = PodcastsCompanion Function({
  required String feedUrl,
  required String title,
  Value<String> author,
  Value<String> description,
  Value<String?> artworkUrl,
  Value<DateTime> subscribedAt,
  Value<DateTime?> refreshedAt,
  Value<int> rowid,
});
typedef $$PodcastsTableUpdateCompanionBuilder = PodcastsCompanion Function({
  Value<String> feedUrl,
  Value<String> title,
  Value<String> author,
  Value<String> description,
  Value<String?> artworkUrl,
  Value<DateTime> subscribedAt,
  Value<DateTime?> refreshedAt,
  Value<int> rowid,
});

final class $$PodcastsTableReferences
    extends BaseReferences<_$AppDatabase, $PodcastsTable, PodcastRow> {
  $$PodcastsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$EpisodesTable, List<EpisodeRow>>
  _episodesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.episodes,
    aliasName: 'podcasts__feed_url__episodes__feed_url',
  );

  $$EpisodesTableProcessedTableManager get episodesRefs {
    final manager = $$EpisodesTableTableManager($_db, $_db.episodes).filter(
      (f) => f.feedUrl.feedUrl.sqlEquals($_itemColumn<String>('feed_url')!),
    );

    final cache = $_typedResult.readTableOrNull(_episodesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PodcastsTableFilterComposer
    extends Composer<_$AppDatabase, $PodcastsTable> {
  $$PodcastsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get subscribedAt => $composableBuilder(
    column: $table.subscribedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get refreshedAt => $composableBuilder(
    column: $table.refreshedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> episodesRefs(
    Expression<bool> Function($$EpisodesTableFilterComposer f) f,
  ) {
    final $$EpisodesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.feedUrl,
      referencedTable: $db.episodes,
      getReferencedColumn: (t) => t.feedUrl,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$EpisodesTableFilterComposer(
            $db: $db,
            $table: $db.episodes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PodcastsTableOrderingComposer
    extends Composer<_$AppDatabase, $PodcastsTable> {
  $$PodcastsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get subscribedAt => $composableBuilder(
    column: $table.subscribedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get refreshedAt => $composableBuilder(
    column: $table.refreshedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PodcastsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PodcastsTable> {
  $$PodcastsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get author =>
      $composableBuilder(column: $table.author, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get subscribedAt => $composableBuilder(
    column: $table.subscribedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get refreshedAt => $composableBuilder(
    column: $table.refreshedAt,
    builder: (column) => column,
  );

  Expression<T> episodesRefs<T extends Object>(
    Expression<T> Function($$EpisodesTableAnnotationComposer a) f,
  ) {
    final $$EpisodesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.feedUrl,
      referencedTable: $db.episodes,
      getReferencedColumn: (t) => t.feedUrl,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$EpisodesTableAnnotationComposer(
            $db: $db,
            $table: $db.episodes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PodcastsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PodcastsTable,
          PodcastRow,
          $$PodcastsTableFilterComposer,
          $$PodcastsTableOrderingComposer,
          $$PodcastsTableAnnotationComposer,
          $$PodcastsTableCreateCompanionBuilder,
          $$PodcastsTableUpdateCompanionBuilder,
          (PodcastRow, $$PodcastsTableReferences),
          PodcastRow,
          PrefetchHooks Function({bool episodesRefs})
        > {
  $$PodcastsTableTableManager(_$AppDatabase db, $PodcastsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PodcastsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PodcastsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PodcastsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> feedUrl = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> author = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String?> artworkUrl = const Value.absent(),
                Value<DateTime> subscribedAt = const Value.absent(),
                Value<DateTime?> refreshedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PodcastsCompanion(
                feedUrl: feedUrl,
                title: title,
                author: author,
                description: description,
                artworkUrl: artworkUrl,
                subscribedAt: subscribedAt,
                refreshedAt: refreshedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String feedUrl,
                required String title,
                Value<String> author = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String?> artworkUrl = const Value.absent(),
                Value<DateTime> subscribedAt = const Value.absent(),
                Value<DateTime?> refreshedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PodcastsCompanion.insert(
                feedUrl: feedUrl,
                title: title,
                author: author,
                description: description,
                artworkUrl: artworkUrl,
                subscribedAt: subscribedAt,
                refreshedAt: refreshedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PodcastsTable, PodcastRow>(table),
                  $$PodcastsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({episodesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (episodesRefs) db.episodes],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (episodesRefs)
                    await $_getPrefetchedDataByColumns<
                      PodcastRow,
                      $PodcastsTable,
                      EpisodeRow,
                      $EpisodesTable
                    >(
                      currentTable: table,
                      referencedTable: $$PodcastsTableReferences
                          ._episodesRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$PodcastsTableReferences(db, table, p0).episodesRefs,
                      currentColumn: 'feed_url',
                      referencedColumn: 'feed_url',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$PodcastsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PodcastsTable,
      PodcastRow,
      $$PodcastsTableFilterComposer,
      $$PodcastsTableOrderingComposer,
      $$PodcastsTableAnnotationComposer,
      $$PodcastsTableCreateCompanionBuilder,
      $$PodcastsTableUpdateCompanionBuilder,
      (PodcastRow, $$PodcastsTableReferences),
      PodcastRow,
      PrefetchHooks Function({bool episodesRefs})
    >;
typedef $$EpisodesTableCreateCompanionBuilder = EpisodesCompanion Function({
  required String feedUrl,
  required String guid,
  required String title,
  required String audioUrl,
  Value<DateTime?> published,
  Value<int?> durationMs,
  Value<String> description,
  Value<String?> artworkUrl,
  Value<String?> localPath,
  Value<int> positionMs,
  Value<bool> played,
  Value<String?> chaptersUrl,
  Value<bool> isNew,
  Value<String?> analyzedModel,
  Value<String?> analysisError,
  Value<double?> loudness,
  Value<int> rowid,
});
typedef $$EpisodesTableUpdateCompanionBuilder = EpisodesCompanion Function({
  Value<String> feedUrl,
  Value<String> guid,
  Value<String> title,
  Value<String> audioUrl,
  Value<DateTime?> published,
  Value<int?> durationMs,
  Value<String> description,
  Value<String?> artworkUrl,
  Value<String?> localPath,
  Value<int> positionMs,
  Value<bool> played,
  Value<String?> chaptersUrl,
  Value<bool> isNew,
  Value<String?> analyzedModel,
  Value<String?> analysisError,
  Value<double?> loudness,
  Value<int> rowid,
});

final class $$EpisodesTableReferences
    extends BaseReferences<_$AppDatabase, $EpisodesTable, EpisodeRow> {
  $$EpisodesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $PodcastsTable _feedUrlTable(_$AppDatabase db) =>
      db.podcasts.createAlias('episodes__feed_url__podcasts__feed_url');

  $$PodcastsTableProcessedTableManager get feedUrl {
    final $_column = $_itemColumn<String>('feed_url')!;

    final manager = $$PodcastsTableTableManager(
      $_db,
      $_db.podcasts,
    ).filter((f) => f.feedUrl.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_feedUrlTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$EpisodesTableFilterComposer
    extends Composer<_$AppDatabase, $EpisodesTable> {
  $$EpisodesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get audioUrl => $composableBuilder(
    column: $table.audioUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get published => $composableBuilder(
    column: $table.published,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get played => $composableBuilder(
    column: $table.played,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chaptersUrl => $composableBuilder(
    column: $table.chaptersUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isNew => $composableBuilder(
    column: $table.isNew,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get analyzedModel => $composableBuilder(
    column: $table.analyzedModel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get analysisError => $composableBuilder(
    column: $table.analysisError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get loudness => $composableBuilder(
    column: $table.loudness,
    builder: (column) => ColumnFilters(column),
  );

  $$PodcastsTableFilterComposer get feedUrl {
    final $$PodcastsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.feedUrl,
      referencedTable: $db.podcasts,
      getReferencedColumn: (t) => t.feedUrl,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PodcastsTableFilterComposer(
            $db: $db,
            $table: $db.podcasts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$EpisodesTableOrderingComposer
    extends Composer<_$AppDatabase, $EpisodesTable> {
  $$EpisodesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get audioUrl => $composableBuilder(
    column: $table.audioUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get published => $composableBuilder(
    column: $table.published,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get played => $composableBuilder(
    column: $table.played,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chaptersUrl => $composableBuilder(
    column: $table.chaptersUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isNew => $composableBuilder(
    column: $table.isNew,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get analyzedModel => $composableBuilder(
    column: $table.analyzedModel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get analysisError => $composableBuilder(
    column: $table.analysisError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get loudness => $composableBuilder(
    column: $table.loudness,
    builder: (column) => ColumnOrderings(column),
  );

  $$PodcastsTableOrderingComposer get feedUrl {
    final $$PodcastsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.feedUrl,
      referencedTable: $db.podcasts,
      getReferencedColumn: (t) => t.feedUrl,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PodcastsTableOrderingComposer(
            $db: $db,
            $table: $db.podcasts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$EpisodesTableAnnotationComposer
    extends Composer<_$AppDatabase, $EpisodesTable> {
  $$EpisodesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get audioUrl =>
      $composableBuilder(column: $table.audioUrl, builder: (column) => column);

  GeneratedColumn<DateTime> get published =>
      $composableBuilder(column: $table.published, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => column);

  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get played =>
      $composableBuilder(column: $table.played, builder: (column) => column);

  GeneratedColumn<String> get chaptersUrl => $composableBuilder(
    column: $table.chaptersUrl,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isNew =>
      $composableBuilder(column: $table.isNew, builder: (column) => column);

  GeneratedColumn<String> get analyzedModel => $composableBuilder(
    column: $table.analyzedModel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get analysisError => $composableBuilder(
    column: $table.analysisError,
    builder: (column) => column,
  );

  GeneratedColumn<double> get loudness =>
      $composableBuilder(column: $table.loudness, builder: (column) => column);

  $$PodcastsTableAnnotationComposer get feedUrl {
    final $$PodcastsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.feedUrl,
      referencedTable: $db.podcasts,
      getReferencedColumn: (t) => t.feedUrl,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PodcastsTableAnnotationComposer(
            $db: $db,
            $table: $db.podcasts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$EpisodesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $EpisodesTable,
          EpisodeRow,
          $$EpisodesTableFilterComposer,
          $$EpisodesTableOrderingComposer,
          $$EpisodesTableAnnotationComposer,
          $$EpisodesTableCreateCompanionBuilder,
          $$EpisodesTableUpdateCompanionBuilder,
          (EpisodeRow, $$EpisodesTableReferences),
          EpisodeRow,
          PrefetchHooks Function({bool feedUrl})
        > {
  $$EpisodesTableTableManager(_$AppDatabase db, $EpisodesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EpisodesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EpisodesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EpisodesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> feedUrl = const Value.absent(),
                Value<String> guid = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> audioUrl = const Value.absent(),
                Value<DateTime?> published = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String?> artworkUrl = const Value.absent(),
                Value<String?> localPath = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<bool> played = const Value.absent(),
                Value<String?> chaptersUrl = const Value.absent(),
                Value<bool> isNew = const Value.absent(),
                Value<String?> analyzedModel = const Value.absent(),
                Value<String?> analysisError = const Value.absent(),
                Value<double?> loudness = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => EpisodesCompanion(
                feedUrl: feedUrl,
                guid: guid,
                title: title,
                audioUrl: audioUrl,
                published: published,
                durationMs: durationMs,
                description: description,
                artworkUrl: artworkUrl,
                localPath: localPath,
                positionMs: positionMs,
                played: played,
                chaptersUrl: chaptersUrl,
                isNew: isNew,
                analyzedModel: analyzedModel,
                analysisError: analysisError,
                loudness: loudness,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String feedUrl,
                required String guid,
                required String title,
                required String audioUrl,
                Value<DateTime?> published = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String?> artworkUrl = const Value.absent(),
                Value<String?> localPath = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<bool> played = const Value.absent(),
                Value<String?> chaptersUrl = const Value.absent(),
                Value<bool> isNew = const Value.absent(),
                Value<String?> analyzedModel = const Value.absent(),
                Value<String?> analysisError = const Value.absent(),
                Value<double?> loudness = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => EpisodesCompanion.insert(
                feedUrl: feedUrl,
                guid: guid,
                title: title,
                audioUrl: audioUrl,
                published: published,
                durationMs: durationMs,
                description: description,
                artworkUrl: artworkUrl,
                localPath: localPath,
                positionMs: positionMs,
                played: played,
                chaptersUrl: chaptersUrl,
                isNew: isNew,
                analyzedModel: analyzedModel,
                analysisError: analysisError,
                loudness: loudness,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$EpisodesTable, EpisodeRow>(table),
                  $$EpisodesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({feedUrl = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (feedUrl) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.feedUrl,
                        referencedTable: $$EpisodesTableReferences
                            ._feedUrlTable(db),
                        referencedColumn: $$EpisodesTableReferences
                            ._feedUrlTable(db)
                            .feedUrl,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$EpisodesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $EpisodesTable,
      EpisodeRow,
      $$EpisodesTableFilterComposer,
      $$EpisodesTableOrderingComposer,
      $$EpisodesTableAnnotationComposer,
      $$EpisodesTableCreateCompanionBuilder,
      $$EpisodesTableUpdateCompanionBuilder,
      (EpisodeRow, $$EpisodesTableReferences),
      EpisodeRow,
      PrefetchHooks Function({bool feedUrl})
    >;
typedef $$SegmentsTableCreateCompanionBuilder = SegmentsCompanion Function({
  Value<int> id,
  required String feedUrl,
  required String guid,
  required int startMs,
  required int endMs,
  required m.SegmentCategory category,
  required m.SegmentSource source,
});
typedef $$SegmentsTableUpdateCompanionBuilder = SegmentsCompanion Function({
  Value<int> id,
  Value<String> feedUrl,
  Value<String> guid,
  Value<int> startMs,
  Value<int> endMs,
  Value<m.SegmentCategory> category,
  Value<m.SegmentSource> source,
});

class $$SegmentsTableFilterComposer
    extends Composer<_$AppDatabase, $SegmentsTable> {
  $$SegmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<m.SegmentCategory, m.SegmentCategory, String>
  get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnWithTypeConverterFilters<m.SegmentSource, m.SegmentSource, String>
  get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );
}

class $$SegmentsTableOrderingComposer
    extends Composer<_$AppDatabase, $SegmentsTable> {
  $$SegmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SegmentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SegmentsTable> {
  $$SegmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumnWithTypeConverter<m.SegmentCategory, String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumnWithTypeConverter<m.SegmentSource, String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);
}

class $$SegmentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SegmentsTable,
          SegmentRow,
          $$SegmentsTableFilterComposer,
          $$SegmentsTableOrderingComposer,
          $$SegmentsTableAnnotationComposer,
          $$SegmentsTableCreateCompanionBuilder,
          $$SegmentsTableUpdateCompanionBuilder,
          (
            SegmentRow,
            BaseReferences<_$AppDatabase, $SegmentsTable, SegmentRow>,
          ),
          SegmentRow,
          PrefetchHooks Function()
        > {
  $$SegmentsTableTableManager(_$AppDatabase db, $SegmentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SegmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SegmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SegmentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> feedUrl = const Value.absent(),
                Value<String> guid = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<m.SegmentCategory> category = const Value.absent(),
                Value<m.SegmentSource> source = const Value.absent(),
              }) => SegmentsCompanion(
                id: id,
                feedUrl: feedUrl,
                guid: guid,
                startMs: startMs,
                endMs: endMs,
                category: category,
                source: source,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String feedUrl,
                required String guid,
                required int startMs,
                required int endMs,
                required m.SegmentCategory category,
                required m.SegmentSource source,
              }) => SegmentsCompanion.insert(
                id: id,
                feedUrl: feedUrl,
                guid: guid,
                startMs: startMs,
                endMs: endMs,
                category: category,
                source: source,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SegmentsTable, SegmentRow>(table),
                  BaseReferences<_$AppDatabase, $SegmentsTable, SegmentRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SegmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SegmentsTable,
      SegmentRow,
      $$SegmentsTableFilterComposer,
      $$SegmentsTableOrderingComposer,
      $$SegmentsTableAnnotationComposer,
      $$SegmentsTableCreateCompanionBuilder,
      $$SegmentsTableUpdateCompanionBuilder,
      (SegmentRow, BaseReferences<_$AppDatabase, $SegmentsTable, SegmentRow>),
      SegmentRow,
      PrefetchHooks Function()
    >;
typedef $$QueueEntriesTableCreateCompanionBuilder =
    QueueEntriesCompanion Function({
      required String feedUrl,
      required String guid,
      required int position,
      Value<int> rowid,
    });
typedef $$QueueEntriesTableUpdateCompanionBuilder =
    QueueEntriesCompanion Function({
      Value<String> feedUrl,
      Value<String> guid,
      Value<int> position,
      Value<int> rowid,
    });

class $$QueueEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $QueueEntriesTable> {
  $$QueueEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );
}

class $$QueueEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $QueueEntriesTable> {
  $$QueueEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$QueueEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $QueueEntriesTable> {
  $$QueueEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$QueueEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $QueueEntriesTable,
          QueueRow,
          $$QueueEntriesTableFilterComposer,
          $$QueueEntriesTableOrderingComposer,
          $$QueueEntriesTableAnnotationComposer,
          $$QueueEntriesTableCreateCompanionBuilder,
          $$QueueEntriesTableUpdateCompanionBuilder,
          (
            QueueRow,
            BaseReferences<_$AppDatabase, $QueueEntriesTable, QueueRow>,
          ),
          QueueRow,
          PrefetchHooks Function()
        > {
  $$QueueEntriesTableTableManager(_$AppDatabase db, $QueueEntriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$QueueEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$QueueEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$QueueEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> feedUrl = const Value.absent(),
                Value<String> guid = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => QueueEntriesCompanion(
                feedUrl: feedUrl,
                guid: guid,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String feedUrl,
                required String guid,
                required int position,
                Value<int> rowid = const Value.absent(),
              }) => QueueEntriesCompanion.insert(
                feedUrl: feedUrl,
                guid: guid,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$QueueEntriesTable, QueueRow>(table),
                  BaseReferences<_$AppDatabase, $QueueEntriesTable, QueueRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$QueueEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $QueueEntriesTable,
      QueueRow,
      $$QueueEntriesTableFilterComposer,
      $$QueueEntriesTableOrderingComposer,
      $$QueueEntriesTableAnnotationComposer,
      $$QueueEntriesTableCreateCompanionBuilder,
      $$QueueEntriesTableUpdateCompanionBuilder,
      (QueueRow, BaseReferences<_$AppDatabase, $QueueEntriesTable, QueueRow>),
      QueueRow,
      PrefetchHooks Function()
    >;
typedef $$PodcastSettingsTableCreateCompanionBuilder =
    PodcastSettingsCompanion Function({
      required String feedUrl,
      Value<bool?> autoDownload,
      Value<int?> keepDownloads,
      Value<String?> newEpisodes,
      Value<double?> speed,
      Value<bool?> normalizeVolume,
      Value<String?> skipModes,
      Value<int> rowid,
    });
typedef $$PodcastSettingsTableUpdateCompanionBuilder =
    PodcastSettingsCompanion Function({
      Value<String> feedUrl,
      Value<bool?> autoDownload,
      Value<int?> keepDownloads,
      Value<String?> newEpisodes,
      Value<double?> speed,
      Value<bool?> normalizeVolume,
      Value<String?> skipModes,
      Value<int> rowid,
    });

class $$PodcastSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $PodcastSettingsTable> {
  $$PodcastSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoDownload => $composableBuilder(
    column: $table.autoDownload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get keepDownloads => $composableBuilder(
    column: $table.keepDownloads,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get newEpisodes => $composableBuilder(
    column: $table.newEpisodes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get speed => $composableBuilder(
    column: $table.speed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get normalizeVolume => $composableBuilder(
    column: $table.normalizeVolume,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get skipModes => $composableBuilder(
    column: $table.skipModes,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PodcastSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $PodcastSettingsTable> {
  $$PodcastSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoDownload => $composableBuilder(
    column: $table.autoDownload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get keepDownloads => $composableBuilder(
    column: $table.keepDownloads,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get newEpisodes => $composableBuilder(
    column: $table.newEpisodes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get speed => $composableBuilder(
    column: $table.speed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get normalizeVolume => $composableBuilder(
    column: $table.normalizeVolume,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get skipModes => $composableBuilder(
    column: $table.skipModes,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PodcastSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PodcastSettingsTable> {
  $$PodcastSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<bool> get autoDownload => $composableBuilder(
    column: $table.autoDownload,
    builder: (column) => column,
  );

  GeneratedColumn<int> get keepDownloads => $composableBuilder(
    column: $table.keepDownloads,
    builder: (column) => column,
  );

  GeneratedColumn<String> get newEpisodes => $composableBuilder(
    column: $table.newEpisodes,
    builder: (column) => column,
  );

  GeneratedColumn<double> get speed =>
      $composableBuilder(column: $table.speed, builder: (column) => column);

  GeneratedColumn<bool> get normalizeVolume => $composableBuilder(
    column: $table.normalizeVolume,
    builder: (column) => column,
  );

  GeneratedColumn<String> get skipModes =>
      $composableBuilder(column: $table.skipModes, builder: (column) => column);
}

class $$PodcastSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PodcastSettingsTable,
          PodcastSettingsRow,
          $$PodcastSettingsTableFilterComposer,
          $$PodcastSettingsTableOrderingComposer,
          $$PodcastSettingsTableAnnotationComposer,
          $$PodcastSettingsTableCreateCompanionBuilder,
          $$PodcastSettingsTableUpdateCompanionBuilder,
          (
            PodcastSettingsRow,
            BaseReferences<
              _$AppDatabase,
              $PodcastSettingsTable,
              PodcastSettingsRow
            >,
          ),
          PodcastSettingsRow,
          PrefetchHooks Function()
        > {
  $$PodcastSettingsTableTableManager(
    _$AppDatabase db,
    $PodcastSettingsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PodcastSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PodcastSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PodcastSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> feedUrl = const Value.absent(),
                Value<bool?> autoDownload = const Value.absent(),
                Value<int?> keepDownloads = const Value.absent(),
                Value<String?> newEpisodes = const Value.absent(),
                Value<double?> speed = const Value.absent(),
                Value<bool?> normalizeVolume = const Value.absent(),
                Value<String?> skipModes = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PodcastSettingsCompanion(
                feedUrl: feedUrl,
                autoDownload: autoDownload,
                keepDownloads: keepDownloads,
                newEpisodes: newEpisodes,
                speed: speed,
                normalizeVolume: normalizeVolume,
                skipModes: skipModes,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String feedUrl,
                Value<bool?> autoDownload = const Value.absent(),
                Value<int?> keepDownloads = const Value.absent(),
                Value<String?> newEpisodes = const Value.absent(),
                Value<double?> speed = const Value.absent(),
                Value<bool?> normalizeVolume = const Value.absent(),
                Value<String?> skipModes = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PodcastSettingsCompanion.insert(
                feedUrl: feedUrl,
                autoDownload: autoDownload,
                keepDownloads: keepDownloads,
                newEpisodes: newEpisodes,
                speed: speed,
                normalizeVolume: normalizeVolume,
                skipModes: skipModes,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PodcastSettingsTable, PodcastSettingsRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PodcastSettingsTable,
                    PodcastSettingsRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PodcastSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PodcastSettingsTable,
      PodcastSettingsRow,
      $$PodcastSettingsTableFilterComposer,
      $$PodcastSettingsTableOrderingComposer,
      $$PodcastSettingsTableAnnotationComposer,
      $$PodcastSettingsTableCreateCompanionBuilder,
      $$PodcastSettingsTableUpdateCompanionBuilder,
      (
        PodcastSettingsRow,
        BaseReferences<
          _$AppDatabase,
          $PodcastSettingsTable,
          PodcastSettingsRow
        >,
      ),
      PodcastSettingsRow,
      PrefetchHooks Function()
    >;
typedef $$SyncActionsTableCreateCompanionBuilder =
    SyncActionsCompanion Function({
      Value<int> id,
      required String feedUrl,
      required String guid,
      required String action,
      Value<int?> started,
      Value<int?> position,
      Value<int?> total,
      required DateTime at,
    });
typedef $$SyncActionsTableUpdateCompanionBuilder =
    SyncActionsCompanion Function({
      Value<int> id,
      Value<String> feedUrl,
      Value<String> guid,
      Value<String> action,
      Value<int?> started,
      Value<int?> position,
      Value<int?> total,
      Value<DateTime> at,
    });

class $$SyncActionsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncActionsTable> {
  $$SyncActionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get started => $composableBuilder(
    column: $table.started,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncActionsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncActionsTable> {
  $$SyncActionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get started => $composableBuilder(
    column: $table.started,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncActionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncActionsTable> {
  $$SyncActionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => column);

  GeneratedColumn<int> get started =>
      $composableBuilder(column: $table.started, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<int> get total =>
      $composableBuilder(column: $table.total, builder: (column) => column);

  GeneratedColumn<DateTime> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);
}

class $$SyncActionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncActionsTable,
          SyncActionRow,
          $$SyncActionsTableFilterComposer,
          $$SyncActionsTableOrderingComposer,
          $$SyncActionsTableAnnotationComposer,
          $$SyncActionsTableCreateCompanionBuilder,
          $$SyncActionsTableUpdateCompanionBuilder,
          (
            SyncActionRow,
            BaseReferences<_$AppDatabase, $SyncActionsTable, SyncActionRow>,
          ),
          SyncActionRow,
          PrefetchHooks Function()
        > {
  $$SyncActionsTableTableManager(_$AppDatabase db, $SyncActionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncActionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncActionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncActionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> feedUrl = const Value.absent(),
                Value<String> guid = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<int?> started = const Value.absent(),
                Value<int?> position = const Value.absent(),
                Value<int?> total = const Value.absent(),
                Value<DateTime> at = const Value.absent(),
              }) => SyncActionsCompanion(
                id: id,
                feedUrl: feedUrl,
                guid: guid,
                action: action,
                started: started,
                position: position,
                total: total,
                at: at,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String feedUrl,
                required String guid,
                required String action,
                Value<int?> started = const Value.absent(),
                Value<int?> position = const Value.absent(),
                Value<int?> total = const Value.absent(),
                required DateTime at,
              }) => SyncActionsCompanion.insert(
                id: id,
                feedUrl: feedUrl,
                guid: guid,
                action: action,
                started: started,
                position: position,
                total: total,
                at: at,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncActionsTable, SyncActionRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncActionsTable,
                    SyncActionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncActionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncActionsTable,
      SyncActionRow,
      $$SyncActionsTableFilterComposer,
      $$SyncActionsTableOrderingComposer,
      $$SyncActionsTableAnnotationComposer,
      $$SyncActionsTableCreateCompanionBuilder,
      $$SyncActionsTableUpdateCompanionBuilder,
      (
        SyncActionRow,
        BaseReferences<_$AppDatabase, $SyncActionsTable, SyncActionRow>,
      ),
      SyncActionRow,
      PrefetchHooks Function()
    >;
typedef $$SettingsTableCreateCompanionBuilder = SettingsCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$SettingsTableUpdateCompanionBuilder = SettingsCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$SettingsTableFilterComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$SettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SettingsTable,
          SettingRow,
          $$SettingsTableFilterComposer,
          $$SettingsTableOrderingComposer,
          $$SettingsTableAnnotationComposer,
          $$SettingsTableCreateCompanionBuilder,
          $$SettingsTableUpdateCompanionBuilder,
          (
            SettingRow,
            BaseReferences<_$AppDatabase, $SettingsTable, SettingRow>,
          ),
          SettingRow,
          PrefetchHooks Function()
        > {
  $$SettingsTableTableManager(_$AppDatabase db, $SettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SettingsTable, SettingRow>(table),
                  BaseReferences<_$AppDatabase, $SettingsTable, SettingRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SettingsTable,
      SettingRow,
      $$SettingsTableFilterComposer,
      $$SettingsTableOrderingComposer,
      $$SettingsTableAnnotationComposer,
      $$SettingsTableCreateCompanionBuilder,
      $$SettingsTableUpdateCompanionBuilder,
      (SettingRow, BaseReferences<_$AppDatabase, $SettingsTable, SettingRow>),
      SettingRow,
      PrefetchHooks Function()
    >;
typedef $$AdMarksTableCreateCompanionBuilder = AdMarksCompanion Function({
  Value<int> id,
  required String feedUrl,
  required String guid,
  required int startMs,
  required int endMs,
  required MarkLabel label,
  Value<int?> fileDurationMs,
  Value<String?> modelId,
  Value<String> podcastTitle,
  Value<String> episodeTitle,
  Value<String> audioUrl,
  required DateTime created,
});
typedef $$AdMarksTableUpdateCompanionBuilder = AdMarksCompanion Function({
  Value<int> id,
  Value<String> feedUrl,
  Value<String> guid,
  Value<int> startMs,
  Value<int> endMs,
  Value<MarkLabel> label,
  Value<int?> fileDurationMs,
  Value<String?> modelId,
  Value<String> podcastTitle,
  Value<String> episodeTitle,
  Value<String> audioUrl,
  Value<DateTime> created,
});

class $$AdMarksTableFilterComposer
    extends Composer<_$AppDatabase, $AdMarksTable> {
  $$AdMarksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<MarkLabel, MarkLabel, String> get label =>
      $composableBuilder(
        column: $table.label,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<int> get fileDurationMs => $composableBuilder(
    column: $table.fileDurationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get podcastTitle => $composableBuilder(
    column: $table.podcastTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get episodeTitle => $composableBuilder(
    column: $table.episodeTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get audioUrl => $composableBuilder(
    column: $table.audioUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get created => $composableBuilder(
    column: $table.created,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AdMarksTableOrderingComposer
    extends Composer<_$AppDatabase, $AdMarksTable> {
  $$AdMarksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get feedUrl => $composableBuilder(
    column: $table.feedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get guid => $composableBuilder(
    column: $table.guid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileDurationMs => $composableBuilder(
    column: $table.fileDurationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get podcastTitle => $composableBuilder(
    column: $table.podcastTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get episodeTitle => $composableBuilder(
    column: $table.episodeTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get audioUrl => $composableBuilder(
    column: $table.audioUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get created => $composableBuilder(
    column: $table.created,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AdMarksTableAnnotationComposer
    extends Composer<_$AppDatabase, $AdMarksTable> {
  $$AdMarksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get feedUrl =>
      $composableBuilder(column: $table.feedUrl, builder: (column) => column);

  GeneratedColumn<String> get guid =>
      $composableBuilder(column: $table.guid, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumnWithTypeConverter<MarkLabel, String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<int> get fileDurationMs => $composableBuilder(
    column: $table.fileDurationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get modelId =>
      $composableBuilder(column: $table.modelId, builder: (column) => column);

  GeneratedColumn<String> get podcastTitle => $composableBuilder(
    column: $table.podcastTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get episodeTitle => $composableBuilder(
    column: $table.episodeTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get audioUrl =>
      $composableBuilder(column: $table.audioUrl, builder: (column) => column);

  GeneratedColumn<DateTime> get created =>
      $composableBuilder(column: $table.created, builder: (column) => column);
}

class $$AdMarksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AdMarksTable,
          AdMarkRow,
          $$AdMarksTableFilterComposer,
          $$AdMarksTableOrderingComposer,
          $$AdMarksTableAnnotationComposer,
          $$AdMarksTableCreateCompanionBuilder,
          $$AdMarksTableUpdateCompanionBuilder,
          (AdMarkRow, BaseReferences<_$AppDatabase, $AdMarksTable, AdMarkRow>),
          AdMarkRow,
          PrefetchHooks Function()
        > {
  $$AdMarksTableTableManager(_$AppDatabase db, $AdMarksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AdMarksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AdMarksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AdMarksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> feedUrl = const Value.absent(),
                Value<String> guid = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<MarkLabel> label = const Value.absent(),
                Value<int?> fileDurationMs = const Value.absent(),
                Value<String?> modelId = const Value.absent(),
                Value<String> podcastTitle = const Value.absent(),
                Value<String> episodeTitle = const Value.absent(),
                Value<String> audioUrl = const Value.absent(),
                Value<DateTime> created = const Value.absent(),
              }) => AdMarksCompanion(
                id: id,
                feedUrl: feedUrl,
                guid: guid,
                startMs: startMs,
                endMs: endMs,
                label: label,
                fileDurationMs: fileDurationMs,
                modelId: modelId,
                podcastTitle: podcastTitle,
                episodeTitle: episodeTitle,
                audioUrl: audioUrl,
                created: created,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String feedUrl,
                required String guid,
                required int startMs,
                required int endMs,
                required MarkLabel label,
                Value<int?> fileDurationMs = const Value.absent(),
                Value<String?> modelId = const Value.absent(),
                Value<String> podcastTitle = const Value.absent(),
                Value<String> episodeTitle = const Value.absent(),
                Value<String> audioUrl = const Value.absent(),
                required DateTime created,
              }) => AdMarksCompanion.insert(
                id: id,
                feedUrl: feedUrl,
                guid: guid,
                startMs: startMs,
                endMs: endMs,
                label: label,
                fileDurationMs: fileDurationMs,
                modelId: modelId,
                podcastTitle: podcastTitle,
                episodeTitle: episodeTitle,
                audioUrl: audioUrl,
                created: created,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AdMarksTable, AdMarkRow>(table),
                  BaseReferences<_$AppDatabase, $AdMarksTable, AdMarkRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AdMarksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AdMarksTable,
      AdMarkRow,
      $$AdMarksTableFilterComposer,
      $$AdMarksTableOrderingComposer,
      $$AdMarksTableAnnotationComposer,
      $$AdMarksTableCreateCompanionBuilder,
      $$AdMarksTableUpdateCompanionBuilder,
      (AdMarkRow, BaseReferences<_$AppDatabase, $AdMarksTable, AdMarkRow>),
      AdMarkRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PodcastsTableTableManager get podcasts =>
      $$PodcastsTableTableManager(_db, _db.podcasts);
  $$EpisodesTableTableManager get episodes =>
      $$EpisodesTableTableManager(_db, _db.episodes);
  $$SegmentsTableTableManager get segments =>
      $$SegmentsTableTableManager(_db, _db.segments);
  $$QueueEntriesTableTableManager get queueEntries =>
      $$QueueEntriesTableTableManager(_db, _db.queueEntries);
  $$PodcastSettingsTableTableManager get podcastSettings =>
      $$PodcastSettingsTableTableManager(_db, _db.podcastSettings);
  $$SyncActionsTableTableManager get syncActions =>
      $$SyncActionsTableTableManager(_db, _db.syncActions);
  $$SettingsTableTableManager get settings =>
      $$SettingsTableTableManager(_db, _db.settings);
  $$AdMarksTableTableManager get adMarks =>
      $$AdMarksTableTableManager(_db, _db.adMarks);
}
