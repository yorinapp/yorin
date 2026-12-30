/// Files the native Android app kept next to its databases that the Flutter app reads from its own places
/// (docs/flutter-rewrite.md section 8, "Files"):
///
/// | Native (Android)                                                         | Flutter                                       |
/// | ------------------------------------------------------------------------ | --------------------------------------------- |
/// | `<external files>/covers/custom/<md5 of manga id>` (`CoverCache.kt`)     | `custom_covers/<new manga id>.jpg`            |
/// | `files/novel-custom-font/font.<ext>` (`NovelCustomFont.kt`)              | `novel-reader-font.json` (`{family, dataUrl}`) |
/// | `files/nuvio-plugins/{state.json, scripts/}` (`NuvioPlugins.kt`)         | `Plugins/{plugins.json, scripts/}`            |
/// | `files/anime-season-sources.json` (`AnimeSeasonSourceMap`)               | setting `anime.seasons.sourceMap`             |
///
/// Never overwrites what the Flutter app already holds. The old files stay. A custom cover is found by hashing every
/// old manga id, so the covers of titles that are no longer in the old database are left behind: nothing names them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../features/media_show/detail/anime_season_row.dart' show AnimeSeasonHit, AnimeSeasonSourceMap;
import '../../l10n/l10n.dart';
import '../settings/settings_store.dart';
import 'android_importer.dart';
import 'legacy_settings.dart' show LegacyPreferences;
import 'migration_issue.dart';

class LegacyFileStoresImport implements LegacyImportExtension {
  /// [externalFilesDir] is `getExternalFilesDir(null)` (`Android/data/<package>/files`), where native kept its covers.
  LegacyFileStoresImport({required this.settings, this.externalFilesDir});

  final SettingsStore settings;
  final String? externalFilesDir;

  @override
  String get name => currentL10n().coreImportFileStoresName;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final issues = <MigrationIssue>[];
    Future<void> step(String label, FutureOr<MigrationIssue?> Function() body) async {
      try {
        if (await body() case final issue?) issues.add(issue);
      } on Object catch (error) {
        issues.add(MigrationIssue(currentL10n().coreImportPartFailed(label), area: MigrationArea.settings, detail: '$error'));
      }
    }

    await step(currentL10n().coreImportCustomCoversName, () => customCovers(paths));
    await step(currentL10n().coreImportReaderFontName, () => novelFont(paths));
    await step(currentL10n().coreImportPluginsName, () => nuvioPlugins(paths));
    await step(currentL10n().coreImportSeasonMapName, () => seasonMap(paths));
    return issues;
  }

  // MARK: Custom covers

  /// The folders native may have put custom covers in: the external files dir (`getExternalFilesDir("covers/custom")`),
  /// else the internal one when the card was missing.
  List<Directory> coverFolders(AndroidImportPaths paths) => [
    if (externalFilesDir != null) Directory(p.join(externalFilesDir!, 'covers', 'custom')),
    Directory(p.join(paths.supportDir, 'covers', 'custom')),
  ];

  /// `DiskUtil.hashKeyForDisk(mangaId.toString())`: the lowercase MD5 hex of the id's decimal text.
  static String coverFileName(int mangaId) => md5.convert(utf8.encode('$mangaId')).toString();

  /// Copies each custom cover to `custom_covers/<new id>.jpg`. Returns an issue naming the titles whose cover could
  /// not be copied.
  MigrationIssue? customCovers(AndroidImportPaths paths) {
    final files = <String, File>{};
    for (final folder in coverFolders(paths)) {
      if (!folder.existsSync()) continue;
      for (final file in folder.listSync().whereType<File>()) {
        files.putIfAbsent(p.basename(file.path), () => file);
      }
    }
    if (files.isEmpty) return null;
    final old = _legacyManga(paths);
    final current = _currentManga(paths);
    if (old.isEmpty || current.isEmpty) return null;
    final target = Directory(p.join(paths.supportDir, 'custom_covers'));
    final failed = <String>[];
    for (final manga in old) {
      final file = files[coverFileName(manga.id)];
      final newId = current[(manga.source, manga.url)];
      if (file == null || newId == null) continue;
      final to = File(p.join(target.path, '$newId.jpg'));
      if (to.existsSync()) continue;
      try {
        target.createSync(recursive: true);
        final temporary = File('${to.path}.tmp');
        file.copySync(temporary.path);
        if (temporary.lengthSync() != file.lengthSync()) {
          temporary.deleteSync();
          throw const FileSystemException('The copy is not whole');
        }
        temporary.renameSync(to.path);
      } on FileSystemException {
        failed.add(manga.title);
      }
    }
    return failed.isEmpty ? null : MigrationIssue(currentL10n().coreImportCoversFailed, area: MigrationArea.settings, items: failed);
  }

  List<({int id, int source, String url, String title})> _legacyManga(AndroidImportPaths paths) {
    final file = File(paths.legacyDb(AndroidImportPaths.mangaDb));
    if (!file.existsSync()) return const [];
    return _read(file.path, (db) => [
      for (final r in db.select('SELECT id, source_id, remote_url, remote_title FROM manga'))
        (id: r['id'] as int, source: r['source_id'] as int, url: '${r['remote_url']}', title: '${r['remote_title']}'),
    ]);
  }

  Map<(int, String), int> _currentManga(AndroidImportPaths paths) {
    if (!File(paths.target).existsSync()) return const {};
    return _read(paths.target, (db) => {
      for (final r in db.select('SELECT _id, source, url FROM mangas')) (r['source'] as int, '${r['url']}'): r['_id'] as int,
    });
  }

  // MARK: Reader font

  /// `font.<ext>` into `novel-reader-font.json`, under the family name the old reader settings hold.
  MigrationIssue? novelFont(AndroidImportPaths paths) {
    final target = File(p.join(paths.supportDir, 'novel-reader-font.json'));
    final folder = Directory(p.join(paths.supportDir, 'novel-custom-font'));
    if (target.existsSync() || !folder.existsSync()) return null;
    final fonts = folder.listSync().whereType<File>().where((f) => fontMime(f.path) != null).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (fonts.isEmpty) return null;
    final font = fonts.first;
    final dataUrl = 'data:${fontMime(font.path)};base64,${base64Encode(font.readAsBytesSync())}';
    _writeAtomic(target, jsonEncode({'family': _fontFamily(paths) ?? 'Custom font', 'dataUrl': dataUrl}));
    return null;
  }

  static String? fontMime(String path) => switch (p.extension(path).toLowerCase()) {
    '.ttf' || '.ttc' => 'font/ttf',
    '.otf' => 'font/otf',
    '.woff' => 'font/woff',
    '.woff2' => 'font/woff2',
    _ => null,
  };

  /// `customFontName` of the reader settings JSON (`pref_novels_reader_settings_v2`).
  String? _fontFamily(AndroidImportPaths paths) {
    final main = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName).main;
    for (final key in const ['pref_novels_reader_settings_v2', '__APP_STATE_pref_novels_reader_settings_v2', '__PRIVATE_pref_novels_reader_settings_v2']) {
      final text = main.string(key);
      if (text == null || text.isEmpty) continue;
      try {
        final name = (jsonDecode(text) as Map)['customFontName'];
        if (name is String && name.trim().isNotEmpty) return name.trim();
      } on Object {
        // Not the JSON this reads: the next key.
      }
    }
    return null;
  }

  // MARK: Nuvio plugins

  /// The repositories and their downloaded scripts. Native keys a script by `sha256("<url>#<id>")` cut to 32 characters,
  /// Flutter by the whole `sha256("plugin:<url>#<id>")`; a script whose hash no longer matches is left out, so the
  /// plugin asks for an update instead of running something that changed.
  MigrationIssue? nuvioPlugins(AndroidImportPaths paths) {
    final source = File(p.join(paths.supportDir, 'nuvio-plugins', 'state.json'));
    if (!source.existsSync()) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(source.readAsStringSync());
    } on FormatException {
      return MigrationIssue(currentL10n().coreImportPluginsFailed, area: MigrationArea.sources);
    }
    if (decoded is! Map) return null;
    final repos = [for (final r in decoded['repos'] as List? ?? const []) if (r is Map) r.cast<String, Object?>()];
    final providers = [for (final r in decoded['providers'] as List? ?? const []) if (r is Map) r.cast<String, Object?>()];
    repos.sort((a, b) => ((a['position'] as num?) ?? 0).compareTo((b['position'] as num?) ?? 0));

    final folder = p.join(paths.supportDir, 'Plugins');
    final stateFile = File(p.join(folder, 'plugins.json'));
    var known = <String, Map<String, Object?>>{};
    var order = <String>[];
    if (stateFile.existsSync()) {
      try {
        for (final r in jsonDecode(stateFile.readAsStringSync()) as List) {
          if (r is Map && r['url'] is String) {
            known[r['url'] as String] = r.cast<String, Object?>();
            order.add(r['url'] as String);
          }
        }
      } on Object {
        known = {};
        order = [];
      }
    }

    final failed = <String>[];
    var changed = false;
    for (final repo in repos) {
      final url = repo['url'];
      if (url is! String || url.isEmpty || known.containsKey(url)) continue;
      final mine = [for (final r in providers) if (r['repoUrl'] == url) r];
      final states = <Map<String, Object?>>[];
      for (final provider in mine) {
        final id = provider['id'];
        if (id is! String) continue;
        var hash = provider['sha256'] as String?;
        if (hash != null && !_copyPluginScript(paths, url, id, hash)) hash = null;
        states.add({
          'id': id,
          'enabled': provider['enabled'] as bool? ?? true,
          'sha256': ?hash,
          if (provider['version'] is String) 'version': provider['version'],
          if (hash == null && provider['error'] is String) 'error': provider['error'],
        });
      }
      known[url] = {
        'url': url,
        'manifestJSON': repo['manifestJson'] as String? ?? '{}',
        'addedAt': _iso(repo['addedAt']),
        'updatedAt': _iso(repo['updatedAt']),
        'providers': states,
      };
      order.add(url);
      changed = true;
    }
    if (changed) {
      try {
        _writeAtomic(stateFile, jsonEncode([for (final url in order) known[url]]));
      } on FileSystemException {
        failed.addAll([for (final r in repos) '${r['url']}']);
      }
    }
    return failed.isEmpty ? null : MigrationIssue(currentL10n().coreImportPluginsFailed, area: MigrationArea.sources, items: failed);
  }

  /// Copies one script to where Flutter looks for it when its bytes still hash to [expected].
  bool _copyPluginScript(AndroidImportPaths paths, String repoUrl, String id, String expected) {
    try {
      final from = File(p.join(paths.supportDir, 'nuvio-plugins', 'scripts', '${nativePluginScriptName(repoUrl, id)}.js'));
      if (!from.existsSync()) return false;
      final bytes = from.readAsBytesSync();
      if (sha256.convert(bytes).toString() != expected) return false;
      _writeAtomicBytes(File(p.join(paths.supportDir, 'Plugins', 'scripts', '${flutterPluginScriptName(repoUrl, id)}.js')), bytes);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// `NuvioPlugins.scriptFile`: the first 32 hex characters of the SHA-256 of `<manifest URL>#<id>`.
  static String nativePluginScriptName(String repoUrl, String id) => sha256.convert(utf8.encode('$repoUrl#$id')).toString().substring(0, 32);

  /// `NuvioPlugins._scriptFile`: the SHA-256 of `plugin:<manifest URL>#<id>`.
  static String flutterPluginScriptName(String repoUrl, String id) => sha256.convert(utf8.encode('plugin:$repoUrl#$id')).toString();

  static String _iso(Object? millis) =>
      DateTime.fromMillisecondsSinceEpoch(millis is num ? millis.toInt() : 0, isUtc: true).toIso8601String();

  // MARK: Season map

  /// `anime-season-sources.json` (`{hits, misses}`) into the season map setting: the remembered entries, not the
  /// day-long misses, and never over an entry found here since.
  Future<MigrationIssue?> seasonMap(AndroidImportPaths paths) async {
    final file = File(p.join(paths.supportDir, 'anime-season-sources.json'));
    if (!file.existsSync()) return null;
    final old = AnimeSeasonSourceMap.decodeHits(file.readAsStringSync());
    if (old.isEmpty) return null;
    final text = settings.get(AnimeSeasonSourceMap.storageKey);
    final merged = {...old, ...text.isEmpty ? const <String, AnimeSeasonHit>{} : AnimeSeasonSourceMap.decodeHits(text)};
    await settings.set(AnimeSeasonSourceMap.storageKey, AnimeSeasonSourceMap.encodeHits(merged));
    return null;
  }
}

T _read<T>(String path, T Function(Database db) body) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return body(db);
  } finally {
    db.close();
  }
}

void _writeAtomic(File file, String text) => _writeAtomicBytes(file, utf8.encode(text));

void _writeAtomicBytes(File file, List<int> bytes) {
  file.parent.createSync(recursive: true);
  final temporary = File('${file.path}.tmp')..writeAsBytesSync(bytes, flush: true);
  temporary.renameSync(file.path);
}
