// An anime source's flat episode list becomes season rows for the shared title page (iOS `AnimeSourceSeasonsTests`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/features/media_show/catalog/media_store.dart';
import 'package:yorin/sources/media/media_models.dart';

MediaEpisode _episode(int number, {double? season}) => MediaEpisode.fromJson({
      'url': 'ep/$number-${season ?? 0}',
      'number': number,
      'season': ?season,
    });

void main() {
  test('source seasons become rows', () {
    final rows = MediaStore.records([_episode(1, season: 1), _episode(2, season: 1), _episode(1, season: 2)], 1);
    expect(rows.map((r) => r.seasonNumber), [1, 1, 2]);
    expect(rows.map((r) => r.url), ['ep/1-1.0', 'ep/2-1.0', 'ep/1-2.0']);
  });

  test('a single season stays unnumbered', () {
    final rows = MediaStore.records([for (var i = 1; i <= 5; i++) _episode(i)], 1);
    expect({for (final r in rows) r.seasonNumber}, {-1});
  });

  test('restarting numbers split into seasons', () {
    final rows = MediaStore.records([for (final i in [1, 2, 3, 4, 1, 2, 3, 4]) _episode(i)], 1);
    expect(rows.map((r) => r.seasonNumber), [1, 1, 1, 1, 2, 2, 2, 2]);
  });

  test('other kinds are untouched', () {
    final rows = MediaStore.records([_episode(1, season: 1), _episode(1, season: 2)], 1, kind: MediaKind.tv);
    expect({for (final r in rows) r.seasonNumber}, {-1});
  });
}
