import 'dart:async';
import 'dart:convert';

import '../../domain/novels/novel_ids.dart';
import '../js/js_engine.dart';
import 'novel_js_context.dart';
import 'novel_models.dart';
import 'novel_storage.dart';
import 'novel_transport.dart';

/// A loaded LNReader plugin: one script scope, typed calls, 60 s per call (MangaKit `NovelPlugin`).
class NovelPlugin {
  NovelPlugin._(NovelJsContext this._context, this.description, this.timeout);

  /// A plugin that is not a script scope: a subclass answers [call] itself (the Tsundoku sources of an installed
  /// extension, `MihonNovelPlugin`).
  NovelPlugin.external(this.description, {this.timeout = callTimeout}) : _context = null;

  /// The limit of one call (host contract: "the 60 s limit per call is the host's").
  static const callTimeout = Duration(seconds: 60);

  /// Loads [source] (a compiled plugin bundle) into a new scope and reads `describe()`. Throws
  /// [NovelRuntimeException].
  static NovelPlugin load({
    required JsEngines engines,
    required NovelScripts scripts,
    required String source,
    required String pluginId,
    required NovelHttpTransport transport,
    required NovelPluginStorage storage,
    Duration timeout = callTimeout,
    void Function(String level, String message)? log,
  }) {
    final context = NovelJsContext.load(
      engines: engines,
      scripts: scripts,
      source: source,
      pluginId: pluginId,
      transport: transport,
      storage: storage,
      log: log,
    );
    try {
      final json = context.describe();
      final error = NovelJsContext.errorIn(json);
      if (error != null) throw NovelRuntimeException(NovelFailure.load, error.toString());
      final NovelPluginDescription description;
      try {
        description = NovelPluginDescription.fromJson(jsonDecode(json));
      } on FormatException {
        throw const NovelRuntimeException(NovelFailure.load, 'describe() returned unexpected data');
      }
      return NovelPlugin._(context, description, timeout);
    } catch (_) {
      context.dispose();
      rethrow;
    }
  }

  final NovelJsContext? _context;
  final NovelPluginDescription description;
  final Duration timeout;

  int get sourceId => NovelIds.lnreaderSourceId(description.id);

  /// Ids the source was listed under before ([sourceId] is the current one).
  List<int> get legacyIds => const [];

  /// `showLatestNovels` and `filters` (`{key: {type, value}}`) are left out when default.
  Future<List<NovelItem>> popularNovels(
    int page, {
    bool showLatest = false,
    Map<String, NovelFilterValue> filters = const {},
    Future<void>? cancel,
  }) async {
    final options = <String, Object?>{
      if (showLatest) 'showLatestNovels': true,
      if (filters.isNotEmpty) 'filters': {for (final e in filters.entries) e.key: e.value.toJson()},
    };
    return _parse('popularNovels', await call('popularNovels', [page, options], cancel: cancel), NovelItem.list);
  }

  Future<List<NovelItem>> searchNovels(String term, int page, {Future<void>? cancel}) async =>
      _parse('searchNovels', await call('searchNovels', [term, page], cancel: cancel), NovelItem.list);

  Future<SourceNovel> parseNovel(String path, {Future<void>? cancel}) async =>
      _parse('parseNovel', await call('parseNovel', [path], cancel: cancel), SourceNovel.fromJson);

  /// One page of chapters of a paged plugin (pages start at "1").
  Future<SourcePage> parsePage(String path, String page, {Future<void>? cancel}) async =>
      _parse('parsePage', await call('parsePage', [path, page], cancel: cancel), SourcePage.fromJson);

  /// The chapter's HTML.
  Future<String> parseChapter(String path, {Future<void>? cancel}) async =>
      _parse('parseChapter', await call('parseChapter', [path], cancel: cancel), _string);

  Future<List<NovelFilterOption>> filterSuggestions(String filterKey, String query) async => _parse(
        'getFilterSuggestions',
        await call('getFilterSuggestions', [filterKey, query]),
        (json) => json is List ? [for (final o in json) NovelFilterOption.fromJson(o)] : throw const FormatException('not a list'),
      );

  /// The plugin's own `resolveUrl`, else `site/path`.
  Future<String> resolveUrl(String path, {bool isNovel = false}) async =>
      _parse('resolveUrl', await call('resolveUrl', [path, isNovel]), _string);

  /// The whole-novel files the plugin offers for [path].
  Future<List<NovelBookFile>> bookFiles(String path) async =>
      _parse('getBookFiles', await call('getBookFiles', [path]), NovelBookFile.list);

  /// Turns a listed candidate into the file's own address, right before a download, never cached. [progress]
  /// receives the plugin's `reportProgress` updates; completing [cancel] stops the call, its timers and its updates.
  Future<NovelBookFile> resolveBookFile(
    NovelBookFile candidate,
    String novelPath, {
    void Function(NovelResolveProgress progress)? progress,
    Future<void>? cancel,
  }) async =>
      _parse(
        'resolveBookFile',
        await call('resolveBookFile', [candidate.toJson(), novelPath], progress: progress, cancel: cancel),
        NovelBookFile.fromJson,
      );

  /// `invoke(method, args)`: the decoded reply. A reply with an `error` throws it as a [NovelRuntimeException].
  Future<Object?> call(
    String method,
    List<Object?> arguments, {
    void Function(NovelResolveProgress progress)? progress,
    Future<void>? cancel,
  }) async {
    final reply = await invokeRaw(method, jsonEncode(arguments), progress: progress, cancel: cancel);
    final error = NovelJsContext.errorIn(reply);
    if (error != null) throw error;
    try {
      return jsonDecode(reply);
    } on FormatException {
      throw NovelRuntimeException(NovelFailure.invalidResult, '$method returned unexpected data: not JSON');
    }
  }

  /// The reply JSON as the runtime wrote it; a failure reply is returned as is.
  Future<String> invokeRaw(
    String method,
    String argumentsJson, {
    void Function(NovelResolveProgress progress)? progress,
    Future<void>? cancel,
  }) async {
    final stop = Completer<void>();
    cancel?.then((_) {
      if (!stop.isCompleted) stop.complete();
    });
    try {
      return await _context!
          .invoke(method, argumentsJson, progress: progress, cancel: stop.future)
          .timeout(timeout, onTimeout: () {
        if (!stop.isCompleted) stop.complete();
        throw NovelRuntimeException(NovelFailure.timeout, '$method took longer than ${timeout.inSeconds} s.');
      });
    } finally {
      // Ends the call's cancel hook; a finished call is already gone, so this changes nothing for it.
      if (!stop.isCompleted) stop.complete();
    }
  }

  void dispose() => _context?.dispose();

  static T _parse<T>(String method, Object? json, T Function(Object? json) read) {
    try {
      return read(json);
    } on FormatException catch (e) {
      throw NovelRuntimeException(NovelFailure.invalidResult, '$method returned unexpected data: ${e.message}');
    } on TypeError catch (e) {
      throw NovelRuntimeException(NovelFailure.invalidResult, '$method returned unexpected data: $e');
    }
  }

  static String _string(Object? json) => json is String ? json : throw const FormatException('not a string');
}
