/// What makes the first launch after the in-place update safe, on both platforms (docs/flutter-rewrite.md section 8):
///
/// 1. [PreFlutterBackup]: before any import, the native app's own files (databases, preference files, a dump of the
///    defaults) are copied into `<support>/pre-flutter-migration/<timestamp>/`. Written under a `.partial` name and
///    renamed once complete, so a folder with its final name is a whole backup; an interrupted run is redone, a
///    complete one is never overwritten (the first copy holds the data as the native app left it).
/// 2. [countFlutterSchema] / [countAndroidLegacy]: the same counts, taken from the native source and from the
///    imported data. [MigrationReport] compares them. Nothing may be lost: the imported side has to be at least the
///    source (a merge into an existing library may add more).
///
/// The importers never delete or change the native files: iOS copies its folders, Android reads copies.
/// No Flutter imports.
library;

import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../l10n/l10n.dart';
import 'migration_issue.dart';

/// The backup folder and its manifest.
abstract final class PreFlutterBackup {
  static const folderName = 'pre-flutter-migration';
  static const manifestName = 'manifest.json';
  static const reportName = 'verification.json';

  /// `<support>/pre-flutter-migration`.
  static String rootIn(String supportDir) => p.join(supportDir, folderName);

  /// The newest complete backup under [supportDir], or null when none.
  static Directory? find(String supportDir) {
    final root = Directory(rootIn(supportDir));
    if (!root.existsSync()) return null;
    final complete = [
      for (final e in root.listSync(followLinks: false))
        if (e is Directory && !e.path.endsWith('.partial') && File(p.join(e.path, manifestName)).existsSync()) e,
    ]..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    return complete.isEmpty ? null : complete.first;
  }

  /// Copies [files] (name inside the backup to source path; a directory is copied whole, a SQLite database with its
  /// `-wal`, `-shm` and `-journal` files) and writes [extra] text files and the manifest. Returns the existing complete
  /// backup when there is one. Sources that do not exist are skipped.
  static Directory create({
    required String supportDir,
    required Map<String, String> files,
    Map<String, String> extra = const {},
    Map<String, Object?> info = const {},
    DateTime? now,
  }) {
    final existing = find(supportDir);
    if (existing != null) return existing;
    final at = (now ?? DateTime.now()).toUtc();
    final stamp = at.toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    final root = Directory(rootIn(supportDir))..createSync(recursive: true);
    final target = Directory(p.join(root.path, stamp));
    final partial = Directory('${target.path}.partial');
    if (partial.existsSync()) partial.deleteSync(recursive: true);
    partial.createSync(recursive: true);
    final written = <String, int>{};
    for (final MapEntry(key: name, value: source) in files.entries) {
      final type = FileSystemEntity.typeSync(source);
      if (type == FileSystemEntityType.directory) {
        _copyDirectory(Directory(source), Directory(p.join(partial.path, name)), written, name);
      } else if (type == FileSystemEntityType.file) {
        for (final suffix in ['', '-wal', '-shm', '-journal']) {
          final file = File('$source$suffix');
          if (!file.existsSync()) continue;
          final to = File(p.join(partial.path, '$name$suffix'));
          to.parent.createSync(recursive: true);
          file.copySync(to.path);
          written['$name$suffix'] = to.lengthSync();
        }
      }
    }
    for (final MapEntry(key: name, value: text) in extra.entries) {
      final file = File(p.join(partial.path, name))..parent.createSync(recursive: true);
      file.writeAsStringSync(text);
      written[name] = file.lengthSync();
    }
    File(p.join(partial.path, manifestName)).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'createdAt': at.toIso8601String(),
        'files': written,
        ...info,
      }),
    );
    partial.renameSync(target.path);
    return target;
  }

  static void _copyDirectory(Directory from, Directory to, Map<String, int> written, String name) {
    to.createSync(recursive: true);
    for (final entry in from.listSync(followLinks: false)) {
      final base = p.basename(entry.path);
      if (entry is File) {
        entry.copySync(p.join(to.path, base));
        written[p.join(name, base)] = entry.lengthSync();
      } else if (entry is Directory) {
        _copyDirectory(entry, Directory(p.join(to.path, base)), written, p.join(name, base));
      }
    }
  }
}

/// One compared number.
class MigrationCount {
  const MigrationCount(this.name, this.source, this.imported, {this.informational = false});

  final String name;
  final int source;
  final int imported;

  /// Shown but never blocks (counts with no one-to-one match, such as settings with no equivalent).
  final bool informational;

  bool get ok => informational || imported >= source;

  Map<String, Object?> toJson() => {'name': name, 'source': source, 'imported': imported, 'informational': informational, 'ok': ok};
}

/// The comparison of the native source and the imported data.
class MigrationReport {
  MigrationReport(this.counts, {required this.backupPath, this.notes = const []});

  /// Compares the keys of [source]; a key missing from [imported] counts as 0. [informational] names are shown only.
  factory MigrationReport.compare(
    Map<String, int> source,
    Map<String, int> imported, {
    required String backupPath,
    Set<String> informational = const {},
    List<String> notes = const [],
  }) {
    final names = [...source.keys, ...imported.keys.where((k) => !source.containsKey(k))];
    return MigrationReport(
      [
        for (final name in names)
          MigrationCount(name, source[name] ?? 0, imported[name] ?? 0, informational: informational.contains(name)),
      ],
      backupPath: backupPath,
      notes: notes,
    );
  }

  final List<MigrationCount> counts;
  final String backupPath;
  final List<String> notes;

  List<MigrationCount> get mismatches => [for (final c in counts) if (!c.ok) c];
  bool get ok => mismatches.isEmpty;

  /// "name: source -> imported" lines, mismatches marked.
  String describe({bool onlyMismatches = false}) => [
    for (final c in onlyMismatches ? mismatches : counts)
      '${c.ok ? '' : '! '}${c.name}: ${c.source} -> ${c.imported}',
  ].join('\n');

  Map<String, Object?> toJson() => {
    'ok': ok,
    'backup': backupPath,
    'counts': [for (final c in counts) c.toJson()],
    'notes': notes,
  };

  /// Logs the comparison and saves it next to the backup (`verification.json`).
  void record({void Function(String message)? log}) {
    final text = 'migration check ${ok ? 'ok' : 'MISMATCH'} (backup $backupPath)\n${describe()}';
    (log ?? (m) => developer.log(m, name: 'yorin.migration'))(text);
    try {
      final dir = Directory(backupPath);
      if (dir.existsSync()) {
        File(p.join(backupPath, PreFlutterBackup.reportName))
            .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(toJson()));
      }
    } on FileSystemException {
      // The log line stands.
    }
  }

  /// Reads a `verification.json` back (null when absent or damaged).
  static MigrationReport? read(String backupPath) {
    try {
      final json = jsonDecode(File(p.join(backupPath, PreFlutterBackup.reportName)).readAsStringSync());
      if (json is! Map) return null;
      return MigrationReport(
        [
          for (final c in (json['counts'] as List).cast<Map>())
            MigrationCount(c['name'] as String, c['source'] as int, c['imported'] as int, informational: c['informational'] == true),
        ],
        backupPath: backupPath,
        notes: [for (final n in (json['notes'] as List? ?? const [])) '$n'],
      );
    } catch (_) {
      return null;
    }
  }
}

int _n(Database db, String sql) {
  try {
    final rows = db.select(sql);
    final v = rows.isEmpty ? 0 : rows.first.values.first;
    return v is int ? v : (v as num?)?.toInt() ?? 0;
  } on SqliteException {
    return 0; // The table does not exist in this schema.
  }
}

void _add(Map<String, int> into, String key, int by) {
  if (by != 0) into[key] = (into[key] ?? 0) + by;
}

const _defaultCategory = 'Default';

/// The user's data in the Flutter schema (which is the native iOS schema): the same numbers before the update (on the
/// copy in the backup) and after.
Map<String, int> countFlutterSchema(Database db) {
  final out = <String, int>{};
  void library(String items, String favorite, String link, String itemColumn, String categories) {
    for (final r in _rows(
      db,
      'SELECT C.name AS n, COUNT(DISTINCT I._id) AS c FROM $items I JOIN $link L ON L.$itemColumn = I._id '
      'JOIN $categories C ON C._id = L.category_id WHERE $favorite GROUP BY C.name',
    )) {
      _add(out, 'library: ${r['n']}', r['c'] as int);
    }
    _add(
      out,
      'library: $_defaultCategory',
      _n(db, 'SELECT COUNT(*) FROM $items I WHERE $favorite AND NOT EXISTS (SELECT 1 FROM $link L WHERE L.$itemColumn = I._id)'),
    );
  }

  library('mangas', 'I.favorite = 1', 'mangas_categories', 'manga_id', 'categories');
  library('media', 'I.favorite = 1', 'media_categories', 'media_id', 'media_category');
  library('novel', 'I.favorite = 1', 'novel_categories', 'novel_id', 'novel_category');
  out['library series'] = _n(db, 'SELECT COUNT(*) FROM mangas WHERE favorite = 1') +
      _n(db, 'SELECT COUNT(*) FROM media WHERE favorite = 1') +
      _n(db, 'SELECT COUNT(*) FROM novel WHERE favorite = 1');
  out['chapters read'] = _n(db, 'SELECT COUNT(*) FROM chapters WHERE read = 1') +
      _n(db, 'SELECT COUNT(*) FROM media_episode WHERE seen = 1') +
      _n(db, 'SELECT COUNT(*) FROM novel_chapter WHERE read = 1');
  out['history entries'] = _n(db, 'SELECT COUNT(*) FROM history') +
      _n(db, 'SELECT COUNT(*) FROM media_history') +
      _n(db, 'SELECT COUNT(*) FROM novel_history');
  out['categories'] = _n(db, 'SELECT COUNT(*) FROM categories WHERE _id > 0') +
      _n(db, 'SELECT COUNT(*) FROM media_category') +
      _n(db, 'SELECT COUNT(*) FROM novel_category');
  out['tracker links'] = _n(db, 'SELECT COUNT(*) FROM manga_sync') +
      _n(db, 'SELECT COUNT(*) FROM media_track') +
      _n(db, 'SELECT COUNT(*) FROM novel_track');
  out['extension repos'] = _n(db, 'SELECT COUNT(*) FROM media_source_repo') +
      _n(db, 'SELECT COUNT(*) FROM novel_source_repo');
  out['sources'] = _n(db, 'SELECT COUNT(*) FROM sources');
  return out;
}

List<Row> _rows(Database db, String sql) {
  try {
    return db.select(sql).toList();
  } on SqliteException {
    return const [];
  }
}

/// The same numbers from the native Android databases (`tachiyomi.db`, `media.db`, `novel.db`; any may be missing).
/// Opens each read-only, so pass the importer's copies.
Map<String, int> countAndroidLegacy({String? mangaDb, String? mediaDb, String? novelDb}) {
  final out = <String, int>{};
  Database? open(String? path) =>
      path == null || !File(path).existsSync() ? null : sqlite3.open(path, mode: OpenMode.readOnly);

  final manga = open(mangaDb);
  if (manga != null) {
    try {
      for (final r in _rows(
        manga,
        'SELECT C.name AS n, COUNT(DISTINCT M.id) AS c FROM manga M JOIN manga_category MC ON MC.manga_id = M.id '
        'JOIN category C ON C.id = MC.category_id WHERE M.user_favorite_at IS NOT NULL AND C.id != 0 GROUP BY C.name',
      )) {
        _add(out, 'library: ${r['n']}', r['c'] as int);
      }
      _add(
        out,
        'library: $_defaultCategory',
        _n(
          manga,
          'SELECT COUNT(*) FROM manga M WHERE M.user_favorite_at IS NOT NULL AND NOT EXISTS '
          '(SELECT 1 FROM manga_category MC JOIN category C ON C.id = MC.category_id WHERE MC.manga_id = M.id AND C.id != 0)',
        ),
      );
      _add(out, 'library series', _n(manga, 'SELECT COUNT(*) FROM manga WHERE user_favorite_at IS NOT NULL'));
      _add(out, 'chapters read', _n(manga, 'SELECT COUNT(*) FROM chapter WHERE user_read = 1'));
      _add(out, 'history entries', _n(manga, 'SELECT COUNT(*) FROM history'));
      _add(out, 'categories', _n(manga, 'SELECT COUNT(*) FROM category WHERE id != 0'));
      _add(out, 'tracker links', _n(manga, 'SELECT COUNT(*) FROM manga_track'));
      _add(out, 'extension repos', _n(manga, 'SELECT COUNT(*) FROM extension_store'));
      _add(out, 'sources', _n(manga, 'SELECT COUNT(*) FROM source'));
    } finally {
      manga.close();
    }
  }

  final media = open(mediaDb);
  if (media != null) {
    try {
      for (final r in _rows(
        media,
        'SELECT C.name AS n, COUNT(DISTINCT M.id) AS c FROM media M JOIN media_categories MC ON MC.media_id = M.id '
        'JOIN media_category C ON C.id = MC.category_id WHERE M.favorite = 1 GROUP BY C.name',
      )) {
        _add(out, 'library: ${r['n']}', r['c'] as int);
      }
      _add(
        out,
        'library: $_defaultCategory',
        _n(media, 'SELECT COUNT(*) FROM media M WHERE M.favorite = 1 AND NOT EXISTS (SELECT 1 FROM media_categories MC WHERE MC.media_id = M.id)'),
      );
      _add(out, 'library series', _n(media, 'SELECT COUNT(*) FROM media WHERE favorite = 1'));
      _add(out, 'chapters read', _n(media, 'SELECT COUNT(*) FROM media_episode WHERE seen = 1'));
      _add(out, 'history entries', _n(media, 'SELECT COUNT(*) FROM media_history'));
      _add(out, 'categories', _n(media, 'SELECT COUNT(*) FROM media_category'));
      _add(out, 'tracker links', _n(media, 'SELECT COUNT(*) FROM media_track'));
      _add(out, 'extension repos', _n(media, 'SELECT COUNT(*) FROM media_source_repo'));
    } finally {
      media.close();
    }
  }

  final novel = open(novelDb);
  if (novel != null) {
    try {
      for (final r in _rows(
        novel,
        'SELECT C.name AS n, COUNT(DISTINCT N._id) AS c FROM novel N JOIN novel_categories NC ON NC.novel_id = N._id '
        'JOIN novel_category C ON C._id = NC.category_id WHERE N.favorite = 1 GROUP BY C.name',
      )) {
        _add(out, 'library: ${r['n']}', r['c'] as int);
      }
      _add(
        out,
        'library: $_defaultCategory',
        _n(novel, 'SELECT COUNT(*) FROM novel N WHERE N.favorite = 1 AND NOT EXISTS (SELECT 1 FROM novel_categories NC WHERE NC.novel_id = N._id)'),
      );
      _add(out, 'library series', _n(novel, 'SELECT COUNT(*) FROM novel WHERE favorite = 1'));
      _add(out, 'chapters read', _n(novel, 'SELECT COUNT(*) FROM novel_chapter WHERE read = 1'));
      _add(out, 'history entries', _n(novel, 'SELECT COUNT(*) FROM novel_history'));
      _add(out, 'categories', _n(novel, 'SELECT COUNT(*) FROM novel_category'));
      _add(out, 'tracker links', _n(novel, 'SELECT COUNT(*) FROM novel_track'));
      _add(out, 'extension repos', _n(novel, 'SELECT COUNT(*) FROM novel_source_repo'));
    } finally {
      novel.close();
    }
  }
  return out;
}

/// Files under [directory], recursively (0 when it is missing).
int countFiles(String directory) {
  final dir = Directory(directory);
  if (!dir.existsSync()) return 0;
  try {
    return dir.listSync(recursive: true, followLinks: false).whereType<File>().length;
  } on FileSystemException {
    return 0;
  }
}

/// Entries directly under [directory] (0 when it is missing).
int countEntries(String directory) {
  final dir = Directory(directory);
  if (!dir.existsSync()) return 0;
  try {
    return dir.listSync(followLinks: false).length;
  } on FileSystemException {
    return 0;
  }
}

/// The library titles of the native Android databases that are not in the library [db] now, by name.
List<String> missingAndroidTitles(Database db, {String? mangaDb, String? mediaDb, String? novelDb}) => [
  ..._missing(db, mangaDb, 'SELECT source_id AS s, remote_url AS u, remote_title AS t FROM manga WHERE user_favorite_at IS NOT NULL', _mangaKeys),
  ..._missing(db, mediaDb, 'SELECT source_id AS s, url AS u, title AS t FROM media WHERE favorite = 1', _mediaKeys),
  ..._missing(db, novelDb, 'SELECT source_id AS s, url AS u, title AS t FROM novel WHERE favorite = 1', _novelKeys),
];

/// The same for two databases of the Flutter (native iOS) schema: [before] is the file in the backup.
List<String> missingTitles(Database db, String before) => [
  for (final sql in [_mangaKeys, _mediaKeys, _novelKeys]) ..._missing(db, before, sql, sql),
];

const _mangaKeys = 'SELECT source AS s, url AS u, title AS t FROM mangas WHERE favorite = 1';
const _mediaKeys = 'SELECT source_id AS s, url AS u, title AS t FROM media WHERE favorite = 1';
const _novelKeys = 'SELECT source_id AS s, url AS u, title AS t FROM novel WHERE favorite = 1';

List<String> _missing(Database db, String? before, String beforeSql, String nowSql) {
  if (before == null || !File(before).existsSync()) return const [];
  final old = sqlite3.open(before, mode: OpenMode.readOnly);
  try {
    final now = {for (final r in _rows(db, nowSql)) (r['s'], r['u'])};
    return [
      for (final r in _rows(old, beforeSql))
        if (!now.contains((r['s'], r['u']))) '${r['t']}',
    ];
  } finally {
    old.close();
  }
}

/// What [report] says is missing, one line per count ("History: 90 of 100"); null when everything is there. Missing
/// library titles are named separately ([missingTitles]), so their own counts are left out here.
MigrationIssue? mismatchIssue(MigrationReport report) {
  final lines = [
    for (final c in report.mismatches)
      if (c.name != 'library series' && !c.name.startsWith('library: '))
        currentL10n().coreImportCountOf(_countLabel(c.name), c.imported, c.source),
  ];
  // A category that lost titles while the library kept them all: they moved to another category.
  if (!report.mismatches.any((c) => c.name == 'library series')) {
    for (final c in report.mismatches) {
      if (!c.name.startsWith('library: ')) continue;
      final category = c.name.substring('library: '.length);
      lines.add(currentL10n().coreImportCountOf(currentL10n().coreImportLabelCategory(category), c.imported, c.source));
    }
  }
  if (lines.isEmpty) return null;
  return MigrationIssue(currentL10n().coreImportCountsLower, area: MigrationArea.settings, items: lines, detail: report.describe(onlyMismatches: true));
}

String _countLabel(String name) {
  final l10n = currentL10n();
  return switch (name) {
    'chapters read' => l10n.coreImportLabelRead,
    'history entries' => l10n.coreImportLabelHistory,
    'categories' => l10n.coreImportLabelCategories,
    'tracker links' => l10n.coreImportLabelTracking,
    'extension repos' => l10n.coreImportLabelRepos,
    'saved novel chapters' => l10n.coreImportLabelSavedChapters,
    'trusted extensions' => l10n.coreImportLabelTrusted,
    'installed extensions' => l10n.coreImportLabelExtensions,
    'downloaded files' => l10n.coreImportLabelFiles,
    'settings' => l10n.coreImportLabelSettings,
    _ => name,
  };
}
