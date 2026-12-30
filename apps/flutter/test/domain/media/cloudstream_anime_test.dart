// The contract fixtures `cloudstream-anime` (modes, matches, moves) and `episode-seasons`, the same cases iOS,
// Android and desktop run.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/media/media.dart';

import 'fixtures.dart';

void main() {
  final anime = fixtureJson('cloudstream-anime/cases.json');

  test('extension modes from tvTypes', () {
    for (final c in jObjects(anime['modes'])) {
      final types = c['types'] == null ? null : [for (final t in jArray(c['types'])) t as String];
      final serves = CloudStreamModes.serves(types);
      expect(serves.anime, jBool(c['anime']), reason: '${c['name']} anime');
      expect(serves.moviesTV, jBool(c['moviesTV']), reason: '${c['name']} moviesTV');
    }
  });

  test('Browse lists a CloudStream extension by its types, any other add-on in Movies & TV', () {
    bool listed(bool a, {List<String>? t, bool anime = false}) =>
        CloudStreamModes.addonListed(anime: a, servesAnime: anime, types: t);
    expect([listed(true, t: ['Anime']), listed(false, t: ['Anime'])], [true, false]);
    expect([listed(true, t: ['Anime', 'Movie']), listed(false, t: ['Anime', 'Movie'])], [true, true]);
    expect([listed(true, t: ['Movie']), listed(false, t: ['Movie'])], [false, true]);
    expect([listed(true, t: const []), listed(false, t: const [])], [false, true]);
    expect([listed(true), listed(false)], [false, true]);
    expect([listed(true, anime: true), listed(false, anime: true)], [true, true]);
  });

  test('strict Watching from match', () {
    for (final c in jObjects(anime['matches'])) {
      final best = CloudStreamAnimeMatch.best(
        titles: [for (final t in jArray(c['titles'])) t as String],
        year: jInt(c['year']),
        candidates: [
          for (final k in jObjects(c['candidates']))
            CloudStreamCandidate(
              id: jString(k['id'])!,
              type: jString(k['type']) ?? '',
              name: jString(k['name']) ?? '',
              year: jInt(k['year']),
            ),
        ],
      );
      expect(best?.id, jString(c['expect']), reason: '${c['name']}');
    }
  });

  test('the chosen extension is asked first', () {
    expect(CloudStreamChoice.ordered(['a', 'b', 'c'], chosen: 'c'), ['c', 'a', 'b']);
    expect(CloudStreamChoice.ordered(['a', 'b'], chosen: 'z'), ['z', 'a', 'b']);
    expect(CloudStreamChoice.ordered(['a', 'b']), ['a', 'b']);
  });

  test('switching a source moves in one transaction without url collisions', () {
    for (final c in jObjects(anime['moves'])) {
      final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      final media = MediaRepository(db);
      final m = media.networkToLocal(const MediaRecord(sourceId: 1, url: '/old', title: 'Show'));
      final stored = [
        for (final (i, url) in jArray(c['stored']).indexed)
          MediaEpisodeRecord(mediaId: m.id!, url: url as String, name: 'E${i + 1}', episodeNumber: i + 1.0),
      ];
      media.syncEpisodes(stored, m.id!);
      final oldRows = {for (final e in media.episodesOf(m.id!)) e.url: e.id};
      final incoming = [
        for (final e in jObjects(c['incoming']))
          MediaEpisodeRecord(
            mediaId: m.id!,
            url: jString(e['url'])!,
            name: 'E${e['number']}',
            episodeNumber: jDouble(e['number'])!,
          ),
      ];
      media.moveMedia(m.id!, sourceId: 2, url: '/new', incoming: incoming);
      final after = media.episodesOf(m.id!)..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder));
      expect(after.map((e) => e.url).toList(), [for (final u in jArray(c['expect'])) u as String], reason: '${c['name']}');
      final kept = (c['kept'] as Map).cast<String, String>();
      for (final entry in kept.entries) {
        expect(after.firstWhere((e) => e.url == entry.value).id, oldRows[entry.key], reason: '${c['name']} ${entry.key}');
      }
      db.close();
    }
  });

  group('episode seasons', () {
    final fixture = fixtureJson('episode-seasons/cases.json');
    test('cases', () {
      for (final c in jObjects(fixture['cases'])) {
        final entries = [
          for (final e in jObjects(c['episodes']))
            SeasonEntry(title: jString(e['title']), number: jDouble(e['number'])!, season: jDouble(e['season'])),
        ];
        final expected = [for (final v in jArray(c['expect'])) (v as num).toDouble()];
        expect(EpisodeSeasonInference.seasons(entries), expected, reason: '${c['name']}');
      }
    });

    test('season named in one title', () {
      for (final pair in jArray(fixture['seasonNamed'])) {
        final p = pair as List;
        expect(EpisodeSeasonInference.seasonNamed(p[0] as String), (p[1] as num?)?.toDouble(), reason: '${p[0]}');
      }
    });
  });
}
