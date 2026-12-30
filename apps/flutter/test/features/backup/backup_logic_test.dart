import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/backup/automatic_backups.dart';
import 'package:yorin/features/backup/paperback_backup.dart';

Uint8List _json(Object o) => Uint8List.fromList(utf8.encode(jsonEncode(o)));

void main() {
  test('isBackupDue', () {
    final now = DateTime(2026, 12, 15, 12);
    expect(isBackupDue(interval: 0, last: null, now: now), isFalse);
    expect(isBackupDue(interval: 12, last: null, now: now), isTrue);
    expect(isBackupDue(interval: 12, last: now.subtract(const Duration(hours: 11)), now: now), isFalse);
    expect(isBackupDue(interval: 12, last: now.subtract(const Duration(hours: 12)), now: now), isTrue);
  });

  test('backupsToPrune keeps the newest and ignores other files', () {
    final names = [
      'tachiyomi_2026-12-01_10-00.tachibk',
      'tachiyomi_2026-12-03_10-00.tachibk',
      'tachiyomi_2026-12-02_10-00.tachibk',
      'mine.tachibk',
      'old.proto.gz',
    ];
    expect(backupsToPrune(names, keep: 2), ['tachiyomi_2026-12-01_10-00.tachibk']);
    expect(backupsToPrune(names, keep: 5), isEmpty);
  });

  test('Paperback parts map to a backup', () {
    final import = PaperbackBackup.map({
      '__LIBRARY_MANGA_V4': [
        _json({
          'L1': {
            'id': 'L1',
            'primarySource': {'id': 'SM1'},
            'dateBookmarked': 700000000,
            'libraryTabs': ['T1'],
          },
        }),
      ],
      '__SOURCE_MANGA_V4': [
        _json({
          'SM1': {'id': 'SM1', 'sourceId': 'MangaDex', 'mangaId': 'abc', 'mangaInfo': {'id': 'MI1'}},
        }),
      ],
      '__MANGA_INFO_V4': [
        _json({
          'MI1': {'id': 'MI1', 'titles': ['One Piece'], 'author': 'Oda', 'status': 'Ongoing'},
        }),
      ],
      '__LIBRARY_TAB_V4': [
        _json({
          'T1': {'id': 'T1', 'name': 'Reading', 'sortOrder': 1},
        }),
      ],
      '__CHAPTER_V4': [
        _json({
          'C1': {'id': 'C1', 'chapterId': 'c1', 'chapNum': 1, 'sortingIndex': 0, 'sourceManga': {'id': 'SM1'}},
          'C2': {'id': 'C2', 'chapterId': 'c2', 'chapNum': 2, 'sortingIndex': 1, 'sourceManga': {'id': 'SM1'}},
        }),
      ],
      '__CHAPTER_PROGRESS_MARKER_V4': [
        _json({
          'P1': {'chapter': {'id': 'C1'}, 'completed': true, 'lastPage': 10, 'totalPages': 10, 'time': 700000100},
        }),
      ],
    }, installed: [(id: 42, name: 'mangadex')]);
    expect(import.titles, 1);
    expect(import.categories, 1);
    expect(import.chapters, 2);
    expect(import.read, 1);
    expect(import.sources.single.installedId, 42);
    expect(import.backup.manga.single.title, 'One Piece');
    expect(import.backup.manga.single.categories, [0]);
    expect(import.sources.single.id, PaperbackBackup.placeholderId('MangaDex'));
  });
}
