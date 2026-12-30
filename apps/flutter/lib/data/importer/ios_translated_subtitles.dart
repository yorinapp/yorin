/// The native iPhone app's saved subtitle translations (`PlayerModel+Translation.swift`):
/// `Application Support/TranslatedSubtitles/<24 hex>.<language>.<format>`, kept there when "Keep translated subtitles with
/// downloads" is on. The name is a hash of the episode (`TranslationCache.key` of `media-<media id>|<episode id>` for the
/// "sub" engine, cut to 24 characters), so it is found again by hashing every episode of the library.
///
/// Flutter lists a downloaded video's translations from files beside it (`<video>.<language>.translated.<format>`,
/// `loadTranslatedSidecars`), so each translation of a downloaded episode is copied there. A translation of an episode
/// with no download has nowhere to go; it is named in an issue, and the old file stays.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../l10n/l10n.dart';
import '../downloads/media_download_models.dart';
import 'migration_issue.dart';

/// `String(TranslationCache.key(text: "media-<mediaId>|<episodeId>", source: "", target: "", engine: "sub", model: "").prefix(24))`:
/// the SHA-256 of the text and four empty-or-fixed fields joined with U+001F.
String iosTranslatedSubtitleHash(int mediaId, int episodeId) {
  final joined = ['media-$mediaId|$episodeId', '', '', 'sub', ''].join('\u001F');
  return sha256.convert(utf8.encode(joined)).toString().substring(0, 24);
}

/// Copies each saved translation beside its downloaded episode and returns the issues for the ones that have none.
List<MigrationIssue> importIosTranslatedSubtitles(String supportDir) {
  final folder = Directory(p.join(supportDir, 'TranslatedSubtitles'));
  if (!folder.existsSync()) return const [];
  // hash -> [(language, format, file)]
  final saved = <String, List<({String language, String format, File file})>>{};
  for (final file in folder.listSync().whereType<File>()) {
    final parts = p.basename(file.path).split('.');
    if (parts.length != 3 || parts[0].length != 24 || !const ['srt', 'vtt', 'ass'].contains(parts[2].toLowerCase())) continue;
    saved.putIfAbsent(parts[0], () => []).add((language: parts[1], format: parts[2].toLowerCase(), file: file));
  }
  if (saved.isEmpty) return const [];

  final placed = <String>{};
  final index = File(p.join(supportDir, 'MediaDownloads', 'index.json'));
  if (index.existsSync()) {
    try {
      final queue = MediaDownloadQueue.fromJson((jsonDecode(index.readAsStringSync()) as Map).cast<String, Object?>());
      for (final item in queue.items) {
        final entry = item.entryPath;
        final files = saved[iosTranslatedSubtitleHash(item.mediaId, item.episodeId)];
        if (entry == null || files == null || item.phase != MediaDownloadPhase.downloaded) continue;
        final base = p.join(supportDir, 'MediaDownloads', item.id, p.withoutExtension(entry));
        var all = true;
        for (final t in files) {
          final target = File('$base.${t.language}.translated.${t.format}');
          if (target.existsSync()) continue;
          try {
            target.parent.createSync(recursive: true);
            t.file.copySync(target.path);
          } on FileSystemException {
            all = false;
          }
        }
        if (all) placed.add(iosTranslatedSubtitleHash(item.mediaId, item.episodeId));
      }
    } on Object {
      // An unreadable index places nothing; everything is named below.
    }
  }

  final leftover = {for (final hash in saved.keys) if (!placed.contains(hash)) hash};
  if (leftover.isEmpty) return const [];
  final names = _episodeNames(p.join(supportDir, 'tachiyomi.sqlite'), leftover);
  if (names.isEmpty) return const [];
  return [MigrationIssue(currentL10n().coreImportSubtitleTranslationsLost, area: MigrationArea.translation, items: names)];
}

/// "Title · E5 · Name" of every library episode whose hash is in [wanted].
List<String> _episodeNames(String databasePath, Set<String> wanted) {
  if (!File(databasePath).existsSync()) return const [];
  final db = sqlite3.open(databasePath, mode: OpenMode.readOnly);
  try {
    final names = <String>[];
    for (final r in db.select('SELECT e._id, e.media_id, e.name, e.episode_number, m.title FROM media_episode e JOIN media m ON m._id = e.media_id')) {
      if (!wanted.contains(iosTranslatedSubtitleHash(r['media_id'] as int, r['_id'] as int))) continue;
      final number = (r['episode_number'] as num).toDouble();
      final n = number == number.roundToDouble() ? '${number.toInt()}' : '$number';
      final name = '${r['name']}';
      names.add('${r['title']} · E$n${name.isEmpty ? '' : ' · $name'}');
    }
    return names;
  } on SqliteException {
    return const [];
  } finally {
    db.close();
  }
}
