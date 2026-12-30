import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/features/recents/updates_widget_sync.dart';

UpdateEntry entry(int manga, int chapter) => UpdateEntry(
  chapter: ChapterRecord(id: chapter, mangaId: manga, url: '/c/$chapter', name: 'c$chapter', sourceOrder: chapter),
  manga: MangaRecord(id: manga, source: 1, url: '/m/$manga', title: 'm$manga'),
);

void main() {
  test('one cover per series, newest first, at the limit', () {
    final json = jsonDecode(
      updatesWidgetJson(
        [entry(1, 10), entry(1, 9), entry(2, 8), entry(3, 7)],
        covers: {1: '/c/1', 2: '/c/2'},
        scheme: 'yorin',
        locked: false,
        emptyText: 'none',
        lockedText: 'locked',
        limit: 2,
      ),
    ) as Map;
    expect((json['items'] as List).map((i) => (i as Map)['id']), [1, 2]);
    expect(((json['items'] as List).first as Map)['cover'], '/c/1');
    expect(json['scheme'], 'yorin');
  });

  test('app lock marks the widget locked', () {
    final json = jsonDecode(updatesWidgetJson(const [], covers: const {}, scheme: 'yorin', locked: true, emptyText: 'a', lockedText: 'b')) as Map;
    expect(json['locked'], true);
    expect(json['items'], isEmpty);
  });
}
