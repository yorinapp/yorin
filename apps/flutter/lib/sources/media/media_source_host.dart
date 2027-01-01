import 'dart:async';
import 'dart:convert';

import '../../domain/media/media_models.dart';
import 'media_errors.dart';
import 'media_js_context.dart';
import 'media_models.dart';
import 'media_stream_mapping.dart';

/// What answers a media source's calls when it is not a script: the same methods and result shapes (Aniyomi
/// extensions through the `yorin_extensions` plugin, for example).
abstract interface class MediaNativeBackend {
  Future<Object?> invoke(String method, List<Object?> arguments);
}

/// The `media` of a search for [query]: the AniList entry the words name, else AniList's first answer.
typedef MediaSearchLookup = Future<Map<String, Object?>?> Function(String query);

/// One loaded media source and the calls the app makes (docs/MEDIA-HOST.md "Calls"; MangaKit `MediaSourceHost`).
///
/// Errors: [ChallengeRequired] (offer the WebView, never solve it), [MediaSourceException] (the script failed),
/// [MediaRuntimeException] with `timeout`, [MediaCallCancelled] when the caller's `cancel` future completed first.
class MediaSourceHost {
  MediaSourceHost.script(
    MediaJsContext context, {
    this.configuration = const MediaHostConfiguration(),
    this.opaqueIds = false,
    this.mediaLookup,
  })  : _context = context,
        _native = null,
        scriptId = context.sourceId,
        description = context.description;

  MediaSourceHost.native(
    MediaNativeBackend backend, {
    required this.scriptId,
    required this.description,
    this.configuration = const MediaHostConfiguration(),
  })  : _context = null,
        _native = backend,
        opaqueIds = false,
        mediaLookup = null;

  /// The source's title ids are its own keys, not paths of its site (a Seanime provider): only a link has a web page.
  final bool opaqueIds;

  /// Set for a Seanime provider: a search that names no `media` looks one up for its words.
  final MediaSearchLookup? mediaLookup;

  /// The source's `__SOURCE_ID` (`id` in the repository index).
  final String scriptId;

  /// What `describe()` reported at load: format, info, declared settings, methods.
  final MediaSourceDescription description;
  final MediaHostConfiguration configuration;
  final MediaJsContext? _context;
  final MediaNativeBackend? _native;
  Map<String, Object?> _settings = const {};

  Future<MediaSourceInfo> getInfo({Future<void>? cancel}) async =>
      MediaSourceInfo.fromJson(await invoke('getInfo', const [], cancel: cancel));

  Future<List<MediaHomeSection>> getHome({MediaCallOptions options = MediaCallOptions.none, Future<void>? cancel}) async =>
      [
        for (final row in _list(await invoke('getHome', [options.toJson()], cancel: cancel), 'getHome'))
          MediaHomeSection.fromJson(row),
      ];

  Future<List<MediaItem>> getHomePage(
    String rowId,
    int page, {
    MediaCallOptions options = MediaCallOptions.none,
    Future<void>? cancel,
  }) async =>
      MediaItem.list(_list(await invoke('getHomePage', [rowId, page, options.toJson()], cancel: cancel), 'getHomePage'));

  Future<List<MediaItem>> search(
    String query, {
    int page = 1,
    MediaCallOptions options = MediaCallOptions.none,
    Future<void>? cancel,
  }) async {
    final json = options.toJson();
    if (options.media == null && mediaLookup != null && query.trim().isNotEmpty) {
      try {
        final media = await mediaLookup!(query);
        if (media != null) json['media'] = media;
      } on Object {
        // AniList can't be asked: the provider searches by the words alone.
      }
    }
    return MediaItem.list(_list(await invoke('search', [query, page, json], cancel: cancel), 'search'));
  }

  Future<MediaDetail> getDetail(String url, {MediaCallOptions options = MediaCallOptions.none, Future<void>? cancel}) async {
    final result = await invoke('getDetail', [url, options.toJson()], cancel: cancel);
    if (result is! Map) throw MediaRuntimeException.invalidResult('getDetail', 'not an object');
    return MediaDetail.fromJson(result);
  }

  Future<List<MediaEpisode>> getEpisodes(
    String url, {
    MediaCallOptions options = MediaCallOptions.none,
    Future<void>? cancel,
  }) async =>
      MediaEpisode.list(_list(await invoke('getEpisodes', [url, options.toJson()], cancel: cancel), 'getEpisodes'));

  /// The streams for an episode, normalised by the prelude and mapped to domain models. Send each stream's `headers`
  /// with every request for it (playlist, segments, keys, subtitles).
  Future<List<MediaStream>> getVideoSources(
    String episodeUrl, {
    MediaCallOptions options = MediaCallOptions.none,
    Future<void>? cancel,
  }) async {
    final result = await invoke(
      'getVideoSources',
      [episodeUrl, options.toJson()],
      timeout: configuration.videoSourcesTimeout,
      cancel: cancel,
    );
    return MediaStreamMapping.streams(_list(result, 'getVideoSources'));
  }

  /// The settings the source declares now.
  Future<List<MediaSettingDef>> getSettings({Future<void>? cancel}) async =>
      MediaSettingDef.list(_list(await invoke('getSettings', const [], cancel: cancel), 'getSettings'));

  /// The values the script currently sees in `__settings[__SOURCE_ID]`.
  Map<String, Object?> get currentSettings => _settings;

  /// Replaces the script's `__settings` with [values] (the whole object, as the contract asks).
  void updateSettings(Map<String, Object?> values) {
    _settings = Map.unmodifiable(values);
    _context?.setSettings(values);
  }

  /// Calls [method] with [arguments] and returns the decoded JSON result, for tools and tests.
  Future<Object?> invoke(String method, List<Object?> arguments, {Duration? timeout, Future<void>? cancel}) async {
    final limit = timeout ?? configuration.callTimeout;
    final native = _native;
    if (native != null) {
      return native.invoke(method, arguments).timeout(limit, onTimeout: () {
        throw MediaRuntimeException.timeout(method, limit);
      });
    }
    final context = _context!;
    final stop = Completer<void>();
    cancel?.then((_) {
      if (!stop.isCompleted) stop.complete();
    });
    final String json;
    try {
      json = await context.invoke(method, jsonEncode(arguments), cancel: stop.future).timeout(limit, onTimeout: () {
        if (!stop.isCompleted) stop.complete();
        throw MediaRuntimeException.timeout(method, limit);
      });
    } finally {
      if (!stop.isCompleted) stop.complete();
    }
    try {
      return jsonDecode(json);
    } on FormatException {
      throw MediaRuntimeException.invalidResult(method, 'not JSON');
    }
  }

  void dispose() => _context?.dispose();

  static List<Object?> _list(Object? value, String method) {
    if (value == null) return const [];
    if (value is! List) throw MediaRuntimeException.invalidResult(method, 'not a list');
    return value;
  }
}

class MediaHostConfiguration {
  const MediaHostConfiguration({
    this.callTimeout = const Duration(seconds: 60),
    this.videoSourcesTimeout = const Duration(seconds: 90),
  });

  /// The limit for browse and detail calls.
  final Duration callTimeout;

  /// The limit for `getVideoSources`, which often walks several embed hosts.
  final Duration videoSourcesTimeout;
}
