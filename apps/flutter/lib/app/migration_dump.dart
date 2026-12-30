/// Debug-only evidence for the in-place update test (docs/flutter-rewrite.md section 8): what this Flutter build sees
/// after it was installed over a native Yorin install. Never in release builds ([debugSeedsEnabled]).
///
/// Asked for by an empty file `yorin-migration-dump.request` in `<Documents>` (Android: `<files>`), or by the
/// environment variable `YORIN_MIGRATION_DUMP=1` where the app can see one (not from `simctl launch`), it writes
/// `yorin-migration-dump.json` next to it after
/// start-up: table row counts and library facts through the app's own repositories, every `yorin.` setting, the
/// secure-storage keys (value lengths only), the chapter downloads the downloads screen would list, and the folders
/// of Application Support.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db/repositories/manga_repository.dart';
import '../data/db/yorin_database.dart';
import '../data/downloads/download_paths.dart';
import '../data/downloads/downloaded_library.dart';
import 'debug_seeds.dart' show debugSeedsEnabled;

Future<void> writeMigrationDumpIfRequested(YorinDatabase db) async {
  if (!debugSeedsEnabled) return;
  try {
    final support = await getApplicationSupportDirectory();
    final outDir = Platform.isAndroid ? support.path : (await getApplicationDocumentsDirectory()).path;
    final request = File(p.join(outDir, 'yorin-migration-dump.request'));
    if (Platform.environment['YORIN_MIGRATION_DUMP'] != '1' && !request.existsSync()) return;
    final dump = await migrationDump(db, support);
    final file = File(p.join(outDir, 'yorin-migration-dump.json'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(dump));
    debugPrint('migration dump written: ${file.path}');
  } catch (error) {
    debugPrint('migration dump failed: $error');
  }
}

Future<Map<String, Object?>> migrationDump(YorinDatabase db, Directory support) async {
  final tables = db.read(
    (raw) => [
      for (final row in raw.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"))
        row['name'] as String,
    ],
  );
  final counts = <String, int>{
    for (final t in tables) t: db.read((raw) => raw.select('SELECT COUNT(*) AS c FROM "$t"').first['c'] as int),
  };
  int scalar(String sql) => db.read((raw) => (raw.select(sql).first.values.first as int?) ?? 0);
  final library = MangaRepository(db).library();
  final categories = db.read(
    (raw) => [for (final r in raw.select('SELECT name FROM categories ORDER BY sort')) r['name'] as String],
  );

  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final settings = <String, Object?>{
    for (final key in (prefs.getKeys().toList()..sort())) key: prefs.get(key),
  };

  final secure = <String, int>{};
  try {
    final all = await const FlutterSecureStorage().readAll();
    for (final e in all.entries) {
      secure[e.key] = e.value.length;
    }
  } catch (error) {
    secure['<error: $error>'] = -1;
  }

  final downloads = await DownloadedLibrary.scan(DownloadPaths.rootIn(support));

  final files = <String>[];
  if (support.existsSync()) {
    for (final e in support.listSync(recursive: true, followLinks: false)) {
      final rel = p.relative(e.path, from: support.path);
      if (p.split(rel).length <= 3) files.add(e is Directory ? '$rel/' : rel);
    }
    files.sort();
  }

  return {
    'platform': Platform.operatingSystem,
    'migrations': db.applied(),
    'tables': counts,
    'library': {
      'favorites': scalar('SELECT COUNT(*) FROM mangas WHERE favorite = 1'),
      'libraryRows': library.length,
      'pins': scalar(
        'SELECT (SELECT COUNT(*) FROM mangas WHERE pinned_at > 0) + (SELECT COUNT(*) FROM media WHERE pinned_at > 0) '
        '+ (SELECT COUNT(*) FROM novel WHERE pinned_at > 0)',
      ),
      'titles': [for (final m in library) m.manga.title],
      'categories': categories,
      'mangaCategoryLinks': counts['mangas_categories'] ?? 0,
      'chaptersRead': scalar('SELECT COUNT(*) FROM chapters WHERE read = 1'),
      'history': counts['history'] ?? 0,
      'tracks': counts['manga_sync'] ?? 0,
    },
    'settings': settings,
    'secureStorage': secure,
    'downloads': [
      for (final m in downloads)
        {
          'source': m.sourceFolder,
          'manga': m.mangaFolder,
          'chapters': [for (final c in m.chapters) {'name': c.folderName, 'pages': c.pageCount}],
        },
    ],
    'supportFiles': files,
  };
}
