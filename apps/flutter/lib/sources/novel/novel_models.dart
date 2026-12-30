import '../media/media_json.dart';
import '../../l10n/l10n.dart';

// The LNReader plugin API's shapes, as the novel runtime returns them (MangaKit `NovelModels`). JSON values are what
// `jsonDecode` produces; filter and setting declarations pass through as the plugin wrote them.

/// A row of a plugin's popular, latest or search list (LNReader `NovelItem`).
class NovelItem {
  const NovelItem({required this.name, required this.path, this.cover});

  factory NovelItem.fromJson(Object? json) {
    final o = jsonObject(json) ?? const {};
    return NovelItem(
      name: jsonString(o['name']) ?? '',
      path: jsonString(o['path']) ?? (throw const FormatException('a novel has no path')),
      cover: jsonString(o['cover']),
    );
  }

  final String name;

  /// The plugin's own path for the novel; the entry url.
  final String path;
  final String? cover;

  Map<String, Object?> toJson() => {'name': name, 'path': path, 'cover': ?cover};

  static List<NovelItem> list(Object? json) =>
      json is List ? [for (final item in json) NovelItem.fromJson(item)] : throw const FormatException('not a list');
}

/// One chapter a plugin lists (LNReader `ChapterItem`).
class ChapterItem {
  const ChapterItem({required this.name, required this.path, this.releaseTime, this.chapterNumber, this.page});

  factory ChapterItem.fromJson(Object? json) {
    final o = jsonObject(json) ?? const {};
    return ChapterItem(
      name: jsonString(o['name']) ?? '',
      path: jsonString(o['path']) ?? (throw const FormatException('a chapter has no path')),
      releaseTime: jsonString(o['releaseTime']),
      chapterNumber: jsonDouble(o['chapterNumber']),
      page: jsonString(o['page']),
    );
  }

  final String name;
  final String path;
  final String? releaseTime;
  final double? chapterNumber;

  /// For paged plugins: the page the chapter came from.
  final String? page;

  static List<ChapterItem> list(Object? json) =>
      json is List ? [for (final item in json) ChapterItem.fromJson(item)] : const [];
}

/// A novel's details (LNReader `SourceNovel`).
class SourceNovel {
  const SourceNovel({
    required this.path,
    required this.name,
    this.cover,
    this.genres,
    this.summary,
    this.author,
    this.artist,
    this.status,
    this.rating,
    this.chapters,
    this.totalPages,
  });

  factory SourceNovel.fromJson(Object? json) {
    final o = jsonObject(json) ?? (throw const FormatException('not an object'));
    return SourceNovel(
      path: jsonString(o['path']) ?? (throw const FormatException('the novel has no path')),
      name: jsonString(o['name']) ?? '',
      cover: jsonString(o['cover']),
      genres: jsonString(o['genres']),
      summary: jsonString(o['summary']),
      author: jsonString(o['author']),
      artist: jsonString(o['artist']),
      status: jsonString(o['status']),
      rating: jsonDouble(o['rating']),
      chapters: o['chapters'] == null ? null : ChapterItem.list(o['chapters']),
      totalPages: jsonInt(o['totalPages']),
    );
  }

  final String path;
  final String name;
  final String? cover;
  final String? genres;
  final String? summary;
  final String? author;
  final String? artist;

  /// `Ongoing`, `Completed`, `On Hiatus`, `Cancelled`, `Licensed` or `Unknown`.
  final String? status;
  final double? rating;
  final List<ChapterItem>? chapters;

  /// Paged plugins: the number of chapter pages; `parsePage` fetches the others.
  final int? totalPages;
}

/// A page of chapters of a paged plugin (`parsePage`).
class SourcePage {
  const SourcePage(this.chapters);

  factory SourcePage.fromJson(Object? json) =>
      SourcePage(ChapterItem.list((jsonObject(json) ?? (throw const FormatException('not an object')))['chapters']));

  final List<ChapterItem> chapters;
}

/// A value for a filter, as LNReader keeps it: `{type, value}`.
class NovelFilterValue {
  const NovelFilterValue({required this.type, required this.value});
  final String type;
  final Object? value;

  Map<String, Object?> toJson() => {'type': type, 'value': value};
}

/// One option of a filter or setting list.
class NovelFilterOption {
  const NovelFilterOption({required this.label, required this.value});

  factory NovelFilterOption.fromJson(Object? json) {
    final o = jsonObject(json) ?? const {};
    final value = jsonString(o['value']) ?? (throw const FormatException('an option has no value'));
    return NovelFilterOption(label: jsonString(o['label']) ?? value, value: value);
  }

  final String label;
  final String value;
}

/// What a plugin says about itself (`describe()`).
class NovelPluginDescription {
  const NovelPluginDescription({
    required this.id,
    required this.name,
    this.version = '',
    this.site = '',
    this.filters = const {},
    this.pluginSettings = const {},
    this.hasPages = false,
    this.bookFiles = false,
    this.resolveBookFile = false,
  });

  factory NovelPluginDescription.fromJson(Object? json) {
    final o = jsonObject(json) ?? (throw const FormatException('not an object'));
    final id = o['id'] is String ? o['id']! as String : throw const FormatException('no id');
    return NovelPluginDescription(
      id: id,
      name: (o['name'] as String?) ?? id,
      version: jsonString(o['version']) ?? '',
      site: (o['site'] as String?) ?? '',
      filters: o['filters'] ?? const <String, Object?>{},
      pluginSettings: o['pluginSettings'] ?? const <String, Object?>{},
      hasPages: o['hasPages'] == true,
      bookFiles: o['bookFiles'] == true,
      resolveBookFile: o['resolveBookFile'] == true,
    );
  }

  final String id;
  final String name;
  final String version;
  final String site;
  final Object? filters;
  final Object? pluginSettings;
  final bool hasPages;

  /// The plugin has `getBookFiles`.
  final bool bookFiles;

  /// The plugin has `resolveBookFile`.
  final bool resolveBookFile;
}

/// One whole-novel file a plugin offers (`getBookFiles`, already checked by the runtime).
class NovelBookFile {
  const NovelBookFile({required this.url, this.format, this.name, this.size, this.headers});

  factory NovelBookFile.fromJson(Object? json) {
    final o = jsonObject(json) ?? const {};
    final headers = jsonObject(o['headers']);
    return NovelBookFile(
      url: jsonString(o['url']) ?? (throw const FormatException('a file has no url')),
      format: jsonString(o['format']),
      name: jsonString(o['name']),
      size: jsonInt(o['size']),
      headers: headers == null ? null : {for (final e in headers.entries) e.key: ?jsonString(e.value)},
    );
  }

  final String url;

  /// The plugin's hint (`epub`, `pdf`, `mobi`, ...). The content decides.
  final String? format;
  final String? name;
  final int? size;

  /// Lower-case names; never cookie, host or content-length.
  final Map<String, String>? headers;

  String get id => url;

  Map<String, Object?> toJson() => {'url': url, 'format': ?format, 'name': ?name, 'size': ?size, 'headers': ?headers};

  /// What the sheet shows as the file's kind: the hint, else the url's extension, else "File".
  String get formatLabel {
    if (format != null && format!.isNotEmpty) return format!.toUpperCase();
    final last = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
    final dot = last.lastIndexOf('.');
    final ext = dot < 0 ? '' : last.substring(dot + 1);
    return ext.isNotEmpty && ext.length <= 5 && RegExp(r'^[A-Za-z0-9]+$').hasMatch(ext) ? ext.toUpperCase() : 'File';
  }

  /// The plugin's name, else the last part of the url's path.
  String get displayName {
    if (name != null && name!.isNotEmpty) return name!;
    final last = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
    return last.isEmpty ? url : last;
  }

  static List<NovelBookFile> list(Object? json) =>
      json is List ? [for (final item in json) NovelBookFile.fromJson(item)] : const [];
}

/// One `reportProgress` update of a running `resolveBookFile` (`@libs/progress`).
class NovelResolveProgress {
  const NovelResolveProgress({required this.phase, this.message, this.remainingSeconds});

  /// Null when [json] is not an update (the host ignores it).
  static NovelResolveProgress? fromJson(Object? json) {
    final o = jsonObject(json);
    final phase = o?['phase'];
    if (o == null || phase is! String) return null;
    return NovelResolveProgress(phase: phase, message: o['message'] as String?, remainingSeconds: jsonInt(o['remainingSeconds']));
  }

  final String phase;
  final String? message;
  final int? remainingSeconds;

  /// "Waiting for the download link — 12s": the plugin's message wins over the phase's default.
  String get text {
    final l10n = currentL10n();
    final defaults = {
      'preparing': l10n.coreNovelPhasePreparing,
      'checking': l10n.coreNovelPhaseChecking,
      'waiting': l10n.coreNovelPhaseWaiting,
      'resolving': l10n.coreNovelPhaseResolving,
      'downloading': l10n.coreNovelPhaseDownloading,
    };
    final trimmed = message?.trim() ?? '';
    final base = trimmed.isEmpty ? defaults[phase] ?? l10n.coreNovelPhasePreparing : trimmed;
    final left = remainingSeconds;
    if (left == null || left < 0) return base;
    return l10n.coreNovelPhaseSecondsLeft(base, left > 60 ? 60 : left);
  }
}

enum NovelFailure {
  load,
  missingModule,
  challenge,
  http,
  blocked,
  plugin,
  timeout,
  invalidResult,
  integrity,
  repository,
  notInstalled,
}

/// Why a plugin call failed. [failure] follows the host contract's kinds (`missingModule`, `challenge`, `http`,
/// `blocked`, `plugin`) plus the app's own.
class NovelRuntimeException implements Exception {
  const NovelRuntimeException(this.failure, this.message, {this.url});

  /// From a runtime reply's `{kind, message, url}`.
  factory NovelRuntimeException.fromKind(String kind, String message, {String? url}) => NovelRuntimeException(
        switch (kind) {
          'missingModule' => NovelFailure.missingModule,
          'challenge' => NovelFailure.challenge,
          'blocked' => NovelFailure.blocked,
          'http' => NovelFailure.http,
          _ => NovelFailure.plugin,
        },
        message,
        url: url,
      );

  final NovelFailure failure;
  final String message;

  /// For `challenge` and `blocked`: the address to open in the browser (the one that showed the check).
  final String? url;

  @override
  String toString() => switch (failure) {
        NovelFailure.load => currentL10n().coreNovelPluginLoadFailed(message),
        NovelFailure.missingModule => currentL10n().coreNovelPluginUnsupported(message),
        NovelFailure.integrity => currentL10n().coreNovelPluginChanged(message),
        NovelFailure.notInstalled => currentL10n().coreNovelSourceMissing,
        _ => message,
      };
}
