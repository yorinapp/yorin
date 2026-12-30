import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/downloads/media_download_models.dart';
import 'package:yorin/data/importer/ios_translated_subtitles.dart';

void main() {
  late Directory support;

  setUp(() => support = Directory.systemTemp.createTempSync('ios_translated_subtitles'));
  tearDown(() => support.deleteSync(recursive: true));

  void saved(String name, String text) {
    final file = File(p.join(support.path, 'TranslatedSubtitles', name))..parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  test('the file name hash is the one the iPhone app computes (SHA-256 of the key joined with U+001F, 24 characters)', () {
    expect(iosTranslatedSubtitleHash(5, 10), 'edcd629ee6fb1b68041b60bc');
    expect(iosTranslatedSubtitleHash(5, 11), '6ba9a2a74c3fb99f23efdfc6');
  });

  test('a translation of a downloaded episode goes beside its video; one without a download is named; the old files stay', () {
    saved('${iosTranslatedSubtitleHash(5, 10)}.fr.srt', 'bonjour');
    saved('${iosTranslatedSubtitleHash(5, 10)}.de.vtt', 'hallo');
    saved('${iosTranslatedSubtitleHash(5, 11)}.fr.srt', 'salut');
    saved('${iosTranslatedSubtitleHash(5, 99)}.fr.srt', 'unknown episode');
    saved('notes.txt', 'not a translation');
    final item = MediaDownloadItem(
      episodeId: 10,
      mediaId: 5,
      sourceId: 1,
      mediaTitle: 'The Show',
      mediaKind: 1,
      episodeTitle: 'E1',
      episodeNumber: 1,
      episodeUrl: '/e/1',
      queuedAt: 1,
      phase: MediaDownloadPhase.downloaded,
      entryPath: 'index.m3u8',
    );
    final downloads = Directory(p.join(support.path, 'MediaDownloads'))..createSync();
    File(p.join(downloads.path, 'index.json')).writeAsStringSync(jsonEncode(MediaDownloadQueue(items: [item]).toJson()));
    Directory(p.join(downloads.path, item.id)).createSync();
    final db = sqlite3.open(p.join(support.path, 'tachiyomi.sqlite'));
    db.execute('CREATE TABLE media(_id INTEGER PRIMARY KEY, title TEXT)');
    db.execute('CREATE TABLE media_episode(_id INTEGER PRIMARY KEY, media_id INTEGER, name TEXT, episode_number REAL)');
    db.execute("INSERT INTO media VALUES (5, 'The Show')");
    db.execute("INSERT INTO media_episode VALUES (10, 5, 'One', 1), (11, 5, 'Two', 2)");
    db.close();

    final issues = importIosTranslatedSubtitles(support.path);

    String sidecar(String name) => File(p.join(downloads.path, item.id, name)).readAsStringSync();
    expect(sidecar('index.fr.translated.srt'), 'bonjour');
    expect(sidecar('index.de.translated.vtt'), 'hallo');
    expect(issues, hasLength(1));
    expect(issues.single.items, ['The Show · E2 · Two'], reason: 'an episode the library no longer has cannot be named');
    expect(Directory(p.join(support.path, 'TranslatedSubtitles')).listSync(), hasLength(5));
  });

  test('nothing saved is no issue, and a second run adds nothing', () {
    expect(importIosTranslatedSubtitles(support.path), isEmpty);
    saved('${iosTranslatedSubtitleHash(5, 10)}.fr.srt', 'x');
    expect(importIosTranslatedSubtitles(support.path), isEmpty, reason: 'no database: nothing to name');
    expect(importIosTranslatedSubtitles(support.path), isEmpty);
  });
}
