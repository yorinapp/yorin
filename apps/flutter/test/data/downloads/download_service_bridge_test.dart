import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/downloads/chapter_download_manager.dart';
import 'package:yorin/data/downloads/download_service_bridge.dart';
import 'package:yorin/features/notifications/notification_payload.dart';
import 'package:yorin/l10n/l10n.dart';

ChapterDownloadItem item(int id, ChapterDownloadPhase phase, {int done = 0, int total = 0}) => ChapterDownloadItem(
  manga: MangaRecord(id: 1, source: 1, url: '/m', title: 'A very long manga title indeed'),
  chapter: ChapterRecord(id: id, mangaId: 1, url: '/c/$id', name: 'Chapter $id', sourceOrder: id),
  sourceName: 'S',
  phase: phase,
  done: done,
  total: total,
);

void main() {
  final l10n = lookupL10n(const Locale('en'));

  test('no queue, no service', () {
    expect(downloadServiceStateFor(const ChapterDownloadSnapshot(), const [], l10n: l10n), isNull);
  });

  test('a running chapter shows its pages and a progress bar', () {
    final state = downloadServiceStateFor(
      ChapterDownloadSnapshot(queue: [item(1, ChapterDownloadPhase.downloading, done: 3, total: 10)]),
      const [],
      l10n: l10n,
    )!;
    expect(state.text, 'Downloading 3/10');
    expect([state.progress, state.max, state.paused], [3, 10, false]);
    expect(state.title, contains('Chapter 1'));
  });

  test('hidden content shows no titles', () {
    final state = downloadServiceStateFor(
      ChapterDownloadSnapshot(queue: [item(1, ChapterDownloadPhase.downloading, done: 1, total: 2)]),
      const [],
      hideContent: true,
      l10n: l10n,
    )!;
    expect(state.title, isNot(contains('manga')));
    expect(state.text, isNull);
  });

  test('a paused queue offers Resume', () {
    final state = downloadServiceStateFor(ChapterDownloadSnapshot(queue: [item(1, ChapterDownloadPhase.paused)]), const [], l10n: l10n)!;
    expect(state.paused, isTrue);
  });

  test('only failed items stop the service', () {
    expect(downloadServiceStateFor(ChapterDownloadSnapshot(queue: [item(1, ChapterDownloadPhase.failed)]), const [], l10n: l10n), isNull);
  });

  test('payload carries the button data next to the link', () {
    final payload = NotificationPayload.encode(null, data: {'manga': 4, 'chapters': [1, 2]});
    expect(NotificationPayload.dataOf(payload)['chapters'], [1, 2]);
    expect(NotificationPayload.linkText(payload), isNull);
  });
}
