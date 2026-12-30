/// The pure rules of "Import from Stremio" (docs/stremio-import.md), pinned by `contracts/fixtures/stremio-import`:
/// library items, the watched bitfield, merging into Yorin and which add-ons to add. Port of
/// `MediaCore/StremioImport/*.swift`; Android's `StremioImportRules.kt` is the reference.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder;

import '../core/stremio_addons.dart';

enum ImportKind { movie, series, anime }

enum ImportSkipReason { malformed, otherType, removed, unknownId, unsupportedType, noProgress }

class ImportResume {
  const ImportResume({required this.videoId, required this.positionMs, this.durationMs});
  final String videoId;
  final int positionMs;
  final int? durationMs;

  @override
  bool operator ==(Object other) =>
      other is ImportResume && other.videoId == videoId && other.positionMs == positionMs && other.durationMs == durationMs;

  @override
  int get hashCode => Object.hash(videoId, positionMs, durationMs);
}

class ImportEntry {
  const ImportEntry({
    required this.kind,
    required this.stremioType,
    this.imdbId,
    this.kitsuId,
    this.stremioUrl,
    required this.title,
    this.year,
    this.poster,
    required this.addedAt,
    required this.mtime,
    this.lastWatched,
    this.watched,
    this.watchedField,
    this.resume,
  });

  final ImportKind kind;
  final String stremioType;
  final String? imdbId;
  final int? kitsuId;

  /// `movie/tt...` or `series/tt...`; null for Kitsu ids, which go through the Kitsu mapping.
  final String? stremioUrl;
  final String title;
  final int? year;
  final String? poster;
  final int addedAt;
  final int mtime;
  final int? lastWatched;

  /// Movies only.
  final bool? watched;

  /// Series only: Stremio's watched bitfield, decoded with [StremioImportRules.decodeWatched].
  final String? watchedField;
  final ImportResume? resume;
}

sealed class ImportItem {
  const ImportItem();
  ImportEntry? get entry => null;
}

class ImportLibraryItem extends ImportItem {
  const ImportLibraryItem(this.item);
  final ImportEntry item;

  @override
  ImportEntry get entry => item;
}

/// Only in Continue watching: not in the library, but it carries progress.
class ImportHistoryItem extends ImportItem {
  const ImportHistoryItem(this.item);
  final ImportEntry item;

  @override
  ImportEntry get entry => item;
}

class ImportSkipped extends ImportItem {
  const ImportSkipped(this.reason);
  final ImportSkipReason reason;
}

/// How a library, history and skipped set reads in the preview.
class ImportSummary {
  ImportSummary(Iterable<ImportItem> items) {
    for (final item in items) {
      switch (item) {
        case ImportLibraryItem():
          library += 1;
        case ImportHistoryItem():
          history += 1;
        case ImportSkipped(:final reason):
          skipped[reason] = (skipped[reason] ?? 0) + 1;
      }
      final entry = item.entry;
      if (entry != null) {
        kinds[entry.kind] = (kinds[entry.kind] ?? 0) + 1;
        if (entry.resume != null) inProgress += 1;
      }
    }
  }

  int library = 0;
  int history = 0;
  final skipped = <ImportSkipReason, int>{};
  final kinds = <ImportKind, int>{};
  int inProgress = 0;
}

class LocalResume {
  const LocalResume({required this.videoId, required this.positionMs, this.durationMs, this.lastWatched});
  final String videoId;
  final int positionMs;
  final int? durationMs;
  final int? lastWatched;

  @override
  bool operator ==(Object other) =>
      other is LocalResume &&
      other.videoId == videoId &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.lastWatched == lastWatched;

  @override
  int get hashCode => Object.hash(videoId, positionMs, durationMs, lastWatched);
}

/// A title as Yorin has it; [inLibrary] is `Media.favorite`.
class ImportLocal {
  const ImportLocal({
    required this.inLibrary,
    this.categories = const [],
    required this.watched,
    this.watchedVideoIds = const {},
    this.resume,
  });
  final bool inLibrary;
  final List<String> categories;
  final bool watched;
  final Set<String> watchedVideoIds;
  final LocalResume? resume;

  ImportLocal copyWith({bool? inLibrary, bool? watched, Set<String>? watchedVideoIds, LocalResume? resume}) => ImportLocal(
    inLibrary: inLibrary ?? this.inLibrary,
    categories: categories,
    watched: watched ?? this.watched,
    watchedVideoIds: watchedVideoIds ?? this.watchedVideoIds,
    resume: resume ?? this.resume,
  );

  @override
  bool operator ==(Object other) =>
      other is ImportLocal &&
      other.inLibrary == inLibrary &&
      _listEq(other.categories, categories) &&
      other.watched == watched &&
      _setEq(other.watchedVideoIds, watchedVideoIds) &&
      other.resume == resume;

  @override
  int get hashCode => Object.hash(inLibrary, Object.hashAll(categories), watched, Object.hashAll(watchedVideoIds), resume);
}

bool _listEq(List<String> a, List<String> b) => a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((e) => e);
bool _setEq(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);

/// A mapped [ImportEntry] with its episodes decoded.
class ImportImported {
  const ImportImported({
    required this.inLibrary,
    this.watched,
    this.watchedVideoIds = const {},
    this.resume,
    this.lastWatched,
    required this.mtime,
  });
  final bool inLibrary;
  final bool? watched;
  final Set<String> watchedVideoIds;
  final ImportResume? resume;
  final int? lastWatched;
  final int mtime;
}

class ImportOptions {
  const ImportOptions({this.library = true, this.progress = true});
  final bool library;
  final bool progress;
}

enum ImportAction { added, updated, alreadyThere, notChanged, nothingToImport }

class ImportMerge {
  const ImportMerge(this.action, this.result);
  final ImportAction action;
  final ImportLocal? result;
}

class ImportInstalledAddon {
  const ImportInstalledAddon({required this.url, required this.manifestId});
  final String url;
  final String manifestId;
}

class ImportAddonToAdd {
  const ImportAddonToAdd({required this.url, required this.manifestId, required this.name, required this.secret});
  final String url;
  final String manifestId;
  final String name;
  final bool secret;
}

enum ImportAddonSkip { malformed, protected, cinemeta, installed, duplicate }

class ImportSkippedAddon {
  const ImportSkippedAddon({this.url, this.manifestId, required this.reason});
  final String? url;
  final String? manifestId;
  final ImportAddonSkip reason;
}

class ImportAddonPlan {
  const ImportAddonPlan({required this.add, required this.skip});
  final List<ImportAddonToAdd> add;
  final List<ImportSkippedAddon> skip;
}

/// A video as the watched bitfield's rules read it.
class ImportVideo {
  const ImportVideo({required this.id, this.season, this.episode, this.released});
  final String id;
  final int? season;
  final int? episode;
  final String? released;
}

/// JSON readers matching the reference's strictness: strings must be strings, numbers numbers.
abstract final class Lenient {
  static String? string(Object? value) => value is String ? value : null;

  static String? nonEmpty(Object? value) {
    final s = string(value);
    return s == null || s.isEmpty ? null : s;
  }

  static bool boolean(Object? value) => switch (value) {
    final bool b => b,
    final String s => s == 'true',
    _ => false,
  };

  static int long(Object? value) => switch (value) {
    final num n => n.toInt(),
    final String s => int.tryParse(s) ?? double.tryParse(s)?.toInt() ?? 0,
    _ => 0,
  };

  static int? year(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) {
      final match = RegExp(r'^\s*([0-9]{4})').firstMatch(value);
      return match == null ? null : int.parse(match.group(1)!);
    }
    return null;
  }

  static final _instant = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)$');

  /// An ISO-8601 instant as milliseconds since 1970.
  static int? time(Object? value) {
    if (value is! String || !_instant.hasMatch(value)) return null;
    final date = DateTime.tryParse(value);
    return date?.toUtc().millisecondsSinceEpoch;
  }
}

abstract final class StremioImportRules {
  static const cinemetaId = 'com.linvo.cinemeta';
  static final _imdb = RegExp(r'^tt[0-9]+$');

  /// One `datastoreGet` library item.
  static ImportItem classify(Object? element) {
    if (element is! Map) return const ImportSkipped(ImportSkipReason.malformed);
    final item = element.cast<String, Object?>();
    final id = Lenient.nonEmpty(item['_id']);
    final type = Lenient.nonEmpty(item['type']);
    final mtime = Lenient.time(item['_mtime']);
    if (id == null || type == null || mtime == null) return const ImportSkipped(ImportSkipReason.malformed);
    if (type == 'other') return const ImportSkipped(ImportSkipReason.otherType);
    final removed = Lenient.boolean(item['removed']);
    final temp = Lenient.boolean(item['temp']);
    if (removed && !temp) return const ImportSkipped(ImportSkipReason.removed);
    final imdbId = _imdb.hasMatch(id) ? id : null;
    int? kitsuId;
    if (id.startsWith('kitsu:')) {
      final digits = id.substring('kitsu:'.length);
      if (digits.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(digits)) kitsuId = int.tryParse(digits);
    }
    if (imdbId == null && kitsuId == null) return const ImportSkipped(ImportSkipReason.unknownId);
    if (type != 'movie' && type != 'series') return const ImportSkipped(ImportSkipReason.unsupportedType);

    final (entry, progress) = _entry(item, id: id, type: type, imdb: imdbId, kitsu: kitsuId, mtime: mtime);
    if (!removed) return ImportLibraryItem(entry);
    return progress ? ImportHistoryItem(entry) : const ImportSkipped(ImportSkipReason.noProgress);
  }

  static (ImportEntry, bool) _entry(
    Map<String, Object?> item, {
    required String id,
    required String type,
    String? imdb,
    int? kitsu,
    required int mtime,
  }) {
    final rawState = item['state'];
    final state = rawState is Map ? rawState.cast<String, Object?>() : const <String, Object?>{};
    final timesWatched = Lenient.long(state['timesWatched']);
    final flaggedWatched = Lenient.long(state['flaggedWatched']);
    final timeOffset = Lenient.long(state['timeOffset']);
    final watchedText = Lenient.nonEmpty(state['watched']);
    final videoId = Lenient.nonEmpty(state['video_id']);
    final movie = type == 'movie';
    final duration = Lenient.long(state['duration']);
    final name = Lenient.string(item['name'])?.trim();
    ImportResume? resume;
    if (timeOffset > 0 && videoId != null) {
      resume = ImportResume(videoId: videoId, positionMs: timeOffset, durationMs: duration > 0 ? duration : null);
    }
    final entry = ImportEntry(
      kind: kitsu != null ? ImportKind.anime : (movie ? ImportKind.movie : ImportKind.series),
      stremioType: type,
      imdbId: imdb,
      kitsuId: kitsu,
      stremioUrl: imdb == null ? null : '$type/$imdb',
      title: name == null || name.isEmpty ? id : name,
      year: Lenient.year(item['year']),
      poster: Lenient.nonEmpty(item['poster']),
      addedAt: Lenient.time(item['_ctime']) ?? mtime,
      mtime: mtime,
      lastWatched: Lenient.time(state['lastWatched']),
      watched: movie ? (timesWatched > 0 || flaggedWatched == 1) : null,
      watchedField: movie ? null : watchedText,
      resume: resume,
    );
    return (entry, timesWatched > 0 || flaggedWatched == 1 || timeOffset > 0 || watchedText != null);
  }

  /// `last import` time kept after an import that read items changed at [mtimes].
  static int? watermark({int? previous, required List<int> mtimes}) {
    final all = [?previous, ...mtimes];
    if (all.isEmpty) return null;
    return all.reduce((a, b) => a > b ? a : b);
  }

  // Merge

  /// Behaviour 5: nothing is lost; only items changed since [lastImportMtime] are looked at.
  static ImportMerge merge({
    ImportLocal? local,
    required ImportImported imported,
    int? lastImportMtime,
    required ImportOptions options,
  }) {
    if (lastImportMtime != null && imported.mtime <= lastImportMtime) return ImportMerge(ImportAction.notChanged, local);
    final inLibrary = options.library && imported.inLibrary;
    final watched = options.progress && imported.watched == true;
    final ids = options.progress ? imported.watchedVideoIds : const <String>{};
    final resume = options.progress && imported.resume != null
        ? LocalResume(
            videoId: imported.resume!.videoId,
            positionMs: imported.resume!.positionMs,
            durationMs: imported.resume!.durationMs,
            lastWatched: imported.lastWatched,
          )
        : null;
    if (local == null) {
      if (!inLibrary && !watched && ids.isEmpty && resume == null) {
        return const ImportMerge(ImportAction.nothingToImport, null);
      }
      return ImportMerge(
        ImportAction.added,
        ImportLocal(inLibrary: inLibrary, watched: watched, watchedVideoIds: ids, resume: resume),
      );
    }
    var newer = false;
    if (resume != null) {
      final localResume = local.resume;
      if (localResume != null) {
        if (resume.lastWatched != null) {
          newer = resume.lastWatched! > (localResume.lastWatched ?? -0x8000000000000000);
        }
      } else {
        newer = true;
      }
    }
    var result = local.copyWith(
      inLibrary: local.inLibrary || inLibrary,
      watched: local.watched || watched,
      watchedVideoIds: {...local.watchedVideoIds, ...ids},
    );
    if (newer) result = result.copyWith(resume: resume);
    return ImportMerge(result == local ? ImportAction.alreadyThere : ImportAction.updated, result);
  }

  // Add-ons

  static bool _isHttp(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// Which add-ons of an `addonCollectionGet` result to add.
  static ImportAddonPlan addons({required Map<String, Object?> collection, required List<ImportInstalledAddon> installed}) {
    final add = <ImportAddonToAdd>[];
    final skip = <ImportSkippedAddon>[];
    final list = collection['addons'];
    for (final element in list is List ? list : const []) {
      final addon = element is Map ? element.cast<String, Object?>() : null;
      final rawManifest = addon?['manifest'];
      final manifest = rawManifest is Map ? rawManifest.cast<String, Object?>() : null;
      final url = Lenient.nonEmpty(addon?['transportUrl']);
      final id = Lenient.nonEmpty(manifest?['id']);
      final rawFlags = addon?['flags'];
      final flags = rawFlags is Map ? rawFlags.cast<String, Object?>() : null;
      if (addon == null || manifest == null || url == null || id == null || !_isHttp(url)) {
        skip.add(ImportSkippedAddon(url: url, manifestId: id, reason: ImportAddonSkip.malformed));
        continue;
      }
      ImportAddonSkip? reason;
      if (Lenient.boolean(flags?['protected'])) {
        reason = ImportAddonSkip.protected;
      } else if (id == cinemetaId) {
        reason = ImportAddonSkip.cinemeta;
      } else if (installed.any((i) => i.manifestId == id || i.url == url)) {
        reason = ImportAddonSkip.installed;
      } else if (add.any((a) => a.manifestId == id || a.url == url)) {
        reason = ImportAddonSkip.duplicate;
      }
      if (reason != null) {
        skip.add(ImportSkippedAddon(url: url, manifestId: id, reason: reason));
        continue;
      }
      final rawHints = manifest['behaviorHints'];
      final hints = rawHints is Map ? rawHints.cast<String, Object?>() : null;
      final name = Lenient.nonEmpty(manifest['name']) ?? Lenient.string(addon['transportName']) ?? id;
      add.add(
        ImportAddonToAdd(
          url: url,
          manifestId: id,
          name: name,
          secret: StremioSecrets.isSecret(manifestUrl: url, configurable: Lenient.boolean(hints?['configurable'])),
        ),
      );
    }
    return ImportAddonPlan(add: add, skip: skip);
  }

  // Watched bitfield

  /// Stremio's order: season, episode, released; no season-and-episode first, then no release date first.
  static List<ImportVideo> sortVideos(List<ImportVideo> videos) {
    int cmp<T extends Comparable<T>>(T? a, T? b) {
      if (a == null && b == null) return 0;
      if (a == null) return -1;
      if (b == null) return 1;
      return a.compareTo(b);
    }

    final indexed = videos.indexed.toList()
      ..sort((x, y) {
        final l = x.$2, r = y.$2;
        final lSeason = l.episode != null ? l.season : null, rSeason = r.episode != null ? r.season : null;
        final lEpisode = l.season != null ? l.episode : null, rEpisode = r.season != null ? r.episode : null;
        var c = cmp(lSeason, rSeason);
        if (c != 0) return c;
        c = cmp(lEpisode, rEpisode);
        if (c != 0) return c;
        c = cmp(l.released, r.released);
        if (c != 0) return c;
        return x.$1.compareTo(y.$1);
      });
    return [for (final (_, v) in indexed) v];
  }

  /// The watched ids of [videos] from a `watched` field `anchorId:anchorLength:base64(zlib(bits))`, in sorted order,
  /// bits least significant first; empty when the anchor is not in the list, null when it is malformed.
  static List<String>? decodeWatched(String field, List<ImportVideo> videos) {
    final parts = field.split(':');
    if (parts.length < 3) return null;
    final lengthText = parts[parts.length - 2];
    if (lengthText.isEmpty || !RegExp(r'^[0-9]+$').hasMatch(lengthText)) return null;
    final anchorLength = int.tryParse(lengthText);
    if (anchorLength == null) return null;
    final anchor = parts.sublist(0, parts.length - 2).join(':');
    final bytes = inflate(parts.last);
    if (bytes == null) return null;
    final ids = [for (final v in sortVideos(videos)) v.id];
    final anchorIndex = ids.indexOf(anchor);
    if (anchorLength == 0 || anchorIndex < 0) return const [];
    final offset = anchorLength - anchorIndex - 1;
    final result = <String>[];
    for (final (index, id) in ids.indexed) {
      final bit = index + offset;
      if (bit < 0 || bit >= bytes.length * 8) continue;
      if ((bytes[bit ~/ 8] >> (bit % 8)) & 1 == 1) result.add(id);
    }
    return result;
  }

  /// How many episodes a `watched` field marks (its set bits), without a video list; null when malformed.
  static int? watchedCount(String field) {
    final parts = field.split(':');
    if (parts.length < 3) return null;
    final bytes = inflate(parts.last);
    if (bytes == null) return null;
    var count = 0;
    for (final b in bytes) {
      var v = b;
      while (v != 0) {
        count += v & 1;
        v >>= 1;
      }
    }
    return count;
  }

  /// Base64 of a zlib stream, inflated; null when either is malformed or truncated.
  static List<int>? inflate(String encoded) {
    var text = encoded;
    while (text.length % 4 != 0) {
      text += '=';
    }
    List<int> data;
    try {
      data = base64.decode(text);
    } catch (_) {
      return null;
    }
    if (data.length <= 2) return null;
    // zlib header: deflate method, header a multiple of 31, no preset dictionary.
    if (data[0] & 0x0F != 8 || ((data[0] << 8) | data[1]) % 31 != 0 || data[1] & 0x20 != 0) return null;
    try {
      return ZLibDecoder().convert(data);
    } catch (_) {
      return null;
    }
  }
}
