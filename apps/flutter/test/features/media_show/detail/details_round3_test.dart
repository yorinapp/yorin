// Details round 3: the anime season row's AniList walk and disk cache (iOS `AnimeSeasonsStore`), a chapter row's
// VoiceOver text (iOS `AccessibilityText.chapter`) and the release rhythm's SF Symbols.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/features/details/chapter_row.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/details/details_rows.dart';
import 'package:yorin/features/library/upcoming/release_rhythm.dart';
import 'package:yorin/features/media_show/detail/anime_season_row.dart';

import '../../../domain/media/fixtures.dart';

void main() {
  group('AnimeSeasonsStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('seasons'));
    tearDown(() => dir.deleteSync(recursive: true));

    final jjk = fixtureJson('anilist-seasons/jjk.json');
    final current = jInt(jjk['current'])!;
    final responses = [for (final r in jArray(jjk['responses'])) jsonEncode(r)];

    AnimeSeasonsStore store(Future<String> Function(int round) answer, {DateTime Function()? now}) {
      var round = 0;
      return AnimeSeasonsStore(
        (_) => answer(round++),
        file: () async => File('${dir.path}/anime-seasons.json'),
        now: now,
      );
    }

    test('a complete walk is the row, cached on disk under every member', () async {
      final list = await store((round) async => responses[round]).seasons(current);
      expect(list, isNotNull);
      expect(list!.headerText(current), 'Season 1 of 3');
      // A new store (the next launch) answers from the file without asking AniList.
      final again = store((_) async => throw StateError('offline'));
      await again.ready();
      expect(again.cached(list.seasons.last.id)?.headerText(current), 'Season 1 of 3');
      expect(await again.seasons(current), list);
    });

    test('a failed round still builds the row from the graph so far', () async {
      final list = await store((round) async {
        if (round == 0) return responses[0];
        throw Exception('rate limited');
      }).seasons(current);
      expect(list, isNotNull);
      expect(list!.season(current), isNotNull);
    });

    test('nothing reachable and nothing cached is null; a stale row is served when AniList fails', () async {
      expect(await store((_) async => throw Exception('down')).seasons(current), isNull);
      final first = await store((round) async => responses[round]).seasons(current);
      final later = store((_) async => throw Exception('down'), now: () => DateTime.now().add(const Duration(days: 8)));
      expect(await later.seasons(current), first);
    });
  });

  group('Chapter row VoiceOver', () {
    const chapter = ChapterRecord(id: 1, mangaId: 1, url: 'a', name: 'Chapter 12', sourceOrder: 0, bookmark: true);
    test('read state is said, then the details and the download state', () {
      expect(
        spokenLabel(
          title: 'Chapter 12',
          chapter: chapter,
          details: ['3 pages left', '12 Mar 2024'],
          download: const ChapterDownloadStatus(DownloadState.downloaded),
        ),
        'Chapter 12, unread, bookmarked, 3 pages left, 12 Mar 2024, downloaded',
      );
      expect(spokenLabel(title: 'Ch 1', chapter: chapter.copyWith(read: true, bookmark: false)), 'Ch 1, read');
      expect(spokenDownload(const ChapterDownloadStatus(DownloadState.downloading, progress: 0.426)),
          'downloading, 43 percent');
      expect(spokenDownload(const ChapterDownloadStatus(DownloadState.queued)), 'download queued');
      expect(spokenDownload(ChapterDownloadStatus.none), isNull);
    });

    test('the download action follows the state', () {
      expect(downloadActionTitle(ChapterDownloadStatus.none), 'Download');
      expect(downloadActionTitle(const ChapterDownloadStatus(DownloadState.failed)), 'Download');
      expect(downloadActionTitle(const ChapterDownloadStatus(DownloadState.queued)), 'Cancel download');
      expect(downloadActionTitle(const ChapterDownloadStatus(DownloadState.downloaded)), 'Delete download');
    });
  });

  test('release rhythm symbols are the native ones', () {
    expect(ReleaseRhythmRow.symbol(const IrregularRhythm(9)), 'waveform.path.ecg');
    expect(FootnoteRows.inset, 20);
  });
}
