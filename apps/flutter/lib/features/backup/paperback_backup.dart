/// A Paperback backup (`.pas4`) turned into the app's own `Backup`, so the usual restore brings it in (iOS
/// `PaperbackBackup`). A `.pas4` is a ZIP of JSON files, each a dictionary keyed by UUID: `__LIBRARY_MANGA_V4`,
/// `__SOURCE_MANGA_V4`, `__MANGA_INFO_V4`, `__CHAPTER_V4`, `__CHAPTER_PROGRESS_MARKER_V4-<n>` and, with categories,
/// `__LIBRARY_TAB_V4`. Dates are seconds since 2001-01-01. Every part is read defensively: a missing or odd part or
/// entry is skipped, never fatal.
///
/// Paperback extensions do not run here, so each Paperback source becomes a placeholder source (a stable id from
/// `paperback:<sourceId>`, named like the Paperback source), always: the Paperback manga and chapter ids are stored
/// as the URLs and do not fit an installed source's URL scheme, so a later migration finds each title by name. An
/// installed source with the same name is only reported ([PaperbackSource.installedId]) as the suggested target.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../data/backup/backup.dart';
import '../../sources/runtime/source_ids.dart';

/// One Paperback source in the backup and what became of it.
class PaperbackSource {
  PaperbackSource({required this.id, required this.name, this.titles = 0, this.installedId});

  /// The placeholder source id the titles are stored under.
  final int id;
  final String name;
  int titles;

  /// The id of the installed source with the same name, when there is one: the suggested migration target.
  final int? installedId;

  bool get isMatched => installedId != null;
}

/// The backup, ready for `restore`, with the counts the result screen shows.
class PaperbackImport {
  const PaperbackImport({
    required this.backup,
    required this.sources,
    required this.titles,
    required this.categories,
    required this.chapters,
    required this.read,
  });

  final Backup backup;
  final List<PaperbackSource> sources;
  final int titles;
  final int categories;
  final int chapters;
  final int read;
}

class NotPaperbackException implements Exception {
  const NotPaperbackException();
  @override
  String toString() => 'This is not a Paperback backup.';
}

typedef _Record = ({String key, Map<String, Object?> value});

abstract final class PaperbackBackup {
  static const partLimit = 512 * 1024 * 1024;

  /// Seconds between 1970-01-01 and 2001-01-01.
  static const referenceOffset = 978307200.0;

  static String _base(String path) => path.split('/').last;

  /// Whether [data] is a ZIP with Paperback's parts, so a file is recognised by what is in it, not by its name.
  static bool isPaperback(List<int> data) {
    if (data.length <= 22 || data[0] != 0x50 || data[1] != 0x4B) return false;
    try {
      final zip = ZipDecoder().decodeBytes(data);
      return zip.files.any((f) {
        final base = _base(f.name);
        return base.startsWith('__LIBRARY_MANGA_V4') ||
            base.startsWith('__SOURCE_MANGA_V4') ||
            base.startsWith('__MANGA_INFO_V4');
      });
    } catch (_) {
      return false;
    }
  }

  /// Reads a `.pas4`. [installed] are the installed sources (id and name) to match Paperback sources against.
  static PaperbackImport read(List<int> data, {List<({int id, String name})> installed = const []}) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(data);
    } catch (_) {
      throw const NotPaperbackException();
    }
    final parts = <String, List<Uint8List>>{};
    final files = [...zip.files]..sort((a, b) => a.name.compareTo(b.name));
    for (final file in files) {
      if (!file.isFile) continue;
      final name = _base(file.name);
      if (!name.startsWith('__') || file.name.startsWith('__MACOSX')) continue;
      if (file.size > partLimit) continue;
      final base = name.split('-').first;
      try {
        parts.putIfAbsent(base, () => []).add(Uint8List.fromList(file.content as List<int>));
      } catch (_) {
        continue;
      }
    }
    if (parts['__LIBRARY_MANGA_V4'] == null && parts['__SOURCE_MANGA_V4'] == null) throw const NotPaperbackException();
    return map(parts, installed: installed);
  }

  /// The mapping from the parts' bytes (part name without its `-<n>` suffix) to a backup.
  static PaperbackImport map(Map<String, List<Uint8List>> rawParts, {List<({int id, String name})> installed = const []}) {
    List<_Record> records(String name) => [for (final bytes in rawParts[name] ?? const <Uint8List>[]) ..._recordsIn(bytes)];

    final library = records('__LIBRARY_MANGA_V4');
    final sourceManga = <String, Map<String, Object?>>{};
    for (final r in records('__SOURCE_MANGA_V4')) {
      sourceManga.putIfAbsent(_id(r), () => r.value);
    }
    final infos = <String, Map<String, Object?>>{};
    for (final r in records('__MANGA_INFO_V4')) {
      infos.putIfAbsent(_id(r), () => r.value);
    }
    final tabs = records('__LIBRARY_TAB_V4');
    final progress = <String, Map<String, Object?>>{};
    for (final marker in records('__CHAPTER_PROGRESS_MARKER_V4')) {
      final chapterId = _string((marker.value['chapter'] as Map<String, Object?>?)?['id']) ?? marker.key;
      progress[chapterId] = marker.value;
    }
    final chaptersByManga = <String, List<Map<String, Object?>>>{};
    final seen = <String>{};
    for (final chapter in records('__CHAPTER_V4')) {
      final chapterId = _id(chapter);
      final mangaId = _string((chapter.value['sourceManga'] as Map<String, Object?>?)?['id']);
      if (!seen.add(chapterId) || mangaId == null) continue;
      chaptersByManga.putIfAbsent(mangaId, () => []).add({...chapter.value, 'id': chapterId});
    }

    // Categories: Paperback's library tabs, in their sort order, numbered 0... as a Mihon backup's `order`.
    final orderedTabs = [
      for (final t in tabs)
        (id: _id(t), name: _string(t.value['name']) ?? '', sort: _double(t.value['sortOrder']) ?? 0.0),
    ].where((t) => t.name.isNotEmpty).toList()
      ..sort((a, b) {
        final c = a.sort.compareTo(b.sort);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    final categories = <BackupCategory>[];
    final orderByTab = <String, int>{};
    for (var i = 0; i < orderedTabs.length; i++) {
      categories.add(BackupCategory(name: orderedTabs[i].name, order: i));
      orderByTab[orderedTabs[i].id] = i;
    }

    final sources = <String, PaperbackSource>{};
    final sourceOrder = <String>[];
    final manga = <BackupManga>[];
    var read = 0;
    var chapterCount = 0;
    for (final entry in library) {
      final primary = (entry.value['primarySource'] as Map<String, Object?>?)?['id'];
      final secondary = [
        for (final s in (entry.value['secondarySources'] as List<Object?>? ?? const []))
          if (s is Map<String, Object?>) s['id'],
      ];
      final sourceMangaId = _string(primary) ?? secondary.map(_string).whereType<String>().firstOrNull;
      if (sourceMangaId == null) continue;
      final link = sourceManga[sourceMangaId];
      if (link == null) continue;
      final paperbackSource = _string(link['sourceId']);
      final mangaUrl = _string(link['mangaId']);
      if (paperbackSource == null || paperbackSource.isEmpty || mangaUrl == null || mangaUrl.isEmpty) continue;
      final infoId = _string((link['mangaInfo'] as Map<String, Object?>?)?['id']);

      final key = normalized(paperbackSource);
      var source = sources[key];
      if (source == null) {
        final match = installed.where((s) => normalized(s.name) == key).firstOrNull;
        source = PaperbackSource(id: placeholderId(paperbackSource), name: paperbackSource, installedId: match?.id);
        sources[key] = source;
        sourceOrder.add(key);
      }
      source.titles += 1;

      final info = infoId == null ? const <String, Object?>{} : infos[infoId] ?? const <String, Object?>{};
      final dateAdded = _milliseconds(entry.value['dateBookmarked']) ?? 0;
      final categoryOrders = [
        for (final t in (entry.value['libraryTabs'] as List<Object?>? ?? const []))
          ?orderByTab[_string(t)],
      ];
      final rows = [...(chaptersByManga[sourceMangaId] ?? const <Map<String, Object?>>[])]
        ..sort((a, b) => (_double(a['sortingIndex']) ?? 0).compareTo(_double(b['sortingIndex']) ?? 0));
      final chapters = <BackupChapter>[];
      final history = <BackupHistory>[];
      for (var i = 0; i < rows.length; i++) {
        final chapter = _chapter(
          rows[i],
          order: rows.length - 1 - i,
          added: dateAdded,
          marker: progress[_string(rows[i]['id']) ?? ''],
          history: history,
        );
        if (chapter == null) continue;
        if (chapter.read) read += 1;
        chapterCount += 1;
        chapters.add(chapter);
      }
      final titles = (info['titles'] as List<Object?>? ?? const []).map(_string).whereType<String>();
      final covers = (info['covers'] as List<Object?>? ?? const []).map(_string).whereType<String>();
      manga.add(
        BackupManga(
          source: source.id,
          url: mangaUrl,
          title: titles.where((t) => t.isNotEmpty).firstOrNull ?? mangaUrl,
          artist: _string(info['artist']),
          author: _string(info['author']),
          description: _string(info['desc']),
          thumbnailUrl: _string(info['image']) ?? covers.firstOrNull,
          status: _status(info['status']),
          genre: _labels(info['tags']),
          dateAdded: dateAdded,
          categories: categoryOrders,
          chapters: chapters,
          history: history,
        ),
      );
    }
    final ordered = [for (final k in sourceOrder) sources[k]!];
    return PaperbackImport(
      backup: Backup(
        manga: manga,
        categories: categories,
        sources: [for (final s in ordered) BackupSource(name: s.name, sourceId: s.id)],
      ),
      sources: ordered,
      titles: manga.length,
      categories: categories.length,
      chapters: chapterCount,
      read: read,
    );
  }

  /// A chapter with its read state and last page, and its history entry. Null without a chapter id.
  static BackupChapter? _chapter(
    Map<String, Object?> row, {
    required int order,
    required int added,
    required Map<String, Object?>? marker,
    required List<BackupHistory> history,
  }) {
    final url = _string(row['chapterId']);
    if (url == null || url.isEmpty) return null;
    final number = _double(row['chapNum']) ?? 0;
    final group = _string(row['group']);
    final dateUpload = _milliseconds(row['time']) ?? 0;
    var isRead = false;
    var lastPage = 0;
    var pagesLeft = 0;
    if (marker != null) {
      final completed = _bool(marker['completed']);
      final page = _count(marker['lastPage']);
      final total = _count(marker['totalPages']);
      isRead = completed;
      if (!completed) {
        lastPage = page;
        pagesLeft = total > page ? total - page : 0;
      }
      final time = _milliseconds(marker['time']);
      if ((completed || page > 0) && time != null && time > 0) history.add(BackupHistory(url: url, lastRead: time));
    }
    return BackupChapter(
      url: url,
      name: _chapterName(row, number),
      scanlator: group != null && group.isNotEmpty ? group : null,
      chapterNumber: number,
      dateUpload: dateUpload,
      dateFetch: added,
      // Paperback numbers oldest first; a Mihon backup counts from the newest chapter.
      sourceOrder: order,
      read: isRead,
      lastPageRead: lastPage,
      pagesLeft: pagesLeft,
    );
  }

  /// The placeholder source id for a Paperback source: the same on every device and every restore
  /// (`SourceID.generate(name: "paperback:<source>", lang: "paperback")`).
  static int placeholderId(String paperbackSource) => md5SourceId('paperback:${paperbackSource.toLowerCase()}/paperback/1');

  /// Case- and space-insensitive form of a source name.
  static String normalized(String name) => name.toLowerCase().replaceAll(RegExp(r'\s'), '');

  // JSON helpers.

  /// The entries of a part: a dictionary of objects keyed by UUID, or a plain array of objects.
  static List<_Record> _recordsIn(Uint8List data) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(data, allowMalformed: true));
    } catch (_) {
      return const [];
    }
    if (json is Map<String, Object?>) {
      final keys = json.keys.toList()..sort();
      return [
        for (final k in keys)
          if (json[k] is Map<String, Object?>) (key: k, value: json[k]! as Map<String, Object?>),
      ];
    }
    if (json is List) {
      return [
        for (var i = 0; i < json.length; i++)
          if (json[i] is Map<String, Object?>)
            (key: _string((json[i] as Map<String, Object?>)['id']) ?? '#$i', value: json[i] as Map<String, Object?>),
      ];
    }
    return const [];
  }

  static String _id(_Record record) => _string(record.value['id']) ?? record.key;

  static String? _string(Object? value) => switch (value) {
    final String text => text,
    final num number => number is int ? '$number' : (number == number.roundToDouble() ? '${number.toInt()}' : '$number'),
    _ => null,
  };

  static double? _double(Object? value) => switch (value) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text.trim()),
    _ => null,
  };

  /// A non-negative whole number, clamped so odd values cannot overflow.
  static int _count(Object? value) => (_double(value) ?? 0).clamp(0, 1e9).toInt();

  static bool _bool(Object? value) => switch (value) {
    final bool flag => flag,
    final num number => number != 0,
    final String text => const ['true', '1', 'yes'].contains(text.toLowerCase()),
    _ => false,
  };

  /// Seconds since 2001-01-01 as milliseconds since 1970; null when absent or not a date.
  static int? _milliseconds(Object? value) {
    final seconds = _double(value);
    if (seconds == null || !seconds.isFinite || seconds <= 0 || seconds >= 1e10) return null;
    return ((seconds + referenceOffset) * 1000).toInt();
  }

  static int _status(Object? value) {
    if (value is num) {
      final n = value.toInt();
      return n >= 0 && n <= 6 ? n : 0;
    }
    return switch (_string(value)?.toLowerCase().trim()) {
      'ongoing' || 'publishing' => 1,
      'completed' || 'complete' || 'finished' => 2,
      'licensed' => 3,
      'cancelled' || 'canceled' || 'dropped' => 5,
      'hiatus' || 'on hiatus' || 'on_hiatus' => 6,
      _ => 0,
    };
  }

  /// Every tag label of every tag group.
  static List<String> _labels(Object? value) {
    final labels = <String>[];
    for (final group in value as List<Object?>? ?? const []) {
      if (group is! Map<String, Object?>) continue;
      for (final tag in group['tags'] as List<Object?>? ?? const []) {
        if (tag is! Map<String, Object?>) continue;
        final label = _string(tag['label']);
        if (label != null && label.isNotEmpty && !labels.contains(label)) labels.add(label);
      }
    }
    return labels;
  }

  static String _chapterName(Map<String, Object?> row, double number) {
    final name = _string(row['name'])?.trim();
    if (name != null && name.isNotEmpty) return name;
    final text = number == number.roundToDouble() && number.abs() < 1e9 ? '${number.toInt()}' : '$number';
    final volume = _double(row['volume']);
    if (volume != null && volume > 0) return 'Vol. ${volume.toInt()} Chapter $text';
    return 'Chapter $text';
  }
}
