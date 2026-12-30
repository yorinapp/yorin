// Every contracts/fixtures/backup/*.tachibk: decoded and compared with its expected JSON as the
// iOS, Android and desktop fixture tests do, re-encoded byte for byte, and round-tripped.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';

import 'fixture_support.dart';

void main() {
  test('every fixture in the folder is covered here', () {
    final names = fixtureDir
        .listSync()
        .map((e) => e.uri.pathSegments.last)
        .where((n) => n.endsWith('.tachibk'))
        .toSet();
    expect(names, {
      'media_compat_small.tachibk',
      'media_compat_large.tachibk',
      'manga_repos_small.tachibk',
      'cloudstream_small.tachibk',
      'novels_small.tachibk',
      'library_pins_small.tachibk',
    });
  });

  /// Decode, re-encode to the same bytes, and decode -> encode -> decode equal.
  Backup roundTrip(String name) {
    final raw = rawFixture(name);
    final decoded = Backup.decode(raw);
    expect(decoded.encode(), raw, reason: '$name re-encodes byte for byte');
    expect(Backup.decode(decoded.encode()), decoded);
    expect(decoded.encodeMangaOnly(), rawMangaOnly(raw));
    // Through the codec too: gzip out and back.
    const codec = BackupCodec(appId: ShioriExtras.androidAppId);
    expect(codec.decode(codec.encode(decoded)), decoded);
    expect(codec.decode(fixtureFile('$name.tachibk')), decoded);
    return decoded;
  }

  group('media_compat (made by iOS)', () {
    for (final (name, detailed) in [
      ('media_compat_small', true),
      ('media_compat_large', false),
    ]) {
      test('$name matches media_compat_expected.json and round-trips', () {
        final decoded = roundTrip(name);
        final expected = expectedJson('media_compat_expected.json', name);
        expect(
          mediaSummary(decoded, rawFixture(name), detailed: detailed),
          expected,
        );
      });
    }

    test('the small fixture carries what Aniyomi needs', () {
      final backup = Backup.decode(rawFixture('media_compat_small'));
      expect(backup.extras!.appId, ShioriExtras.iosAppId);
      expect(backup.anime[1].parentId, backup.anime[0].id);
      expect(backup.anime[1].seasonNumber, 2);
      expect(
        backup.anime[3].stremioRef,
        BackupStremioRef(type: 'movie', id: 'tt0000099'),
      );
      expect(backup.animeCategories.map((c) => c.id), everyElement(isNonZero));
      expect(backup.manga.single.title, 'Synthetic Manga');
    });
  });

  group('manga_repos_small (made by iOS)', () {
    test('matches manga_repos_expected.json and round-trips', () {
      final raw = rawFixture('manga_repos_small');
      final decoded = roundTrip('manga_repos_small');
      final expected = expectedJson(
        'manga_repos_expected.json',
        'manga_repos_small',
      );
      final extras = decoded.extras!;
      expect({
        'protobufSha256': sha256Hex(raw),
        'mangaOnlySha256': sha256Hex(rawMangaOnly(raw)),
        'mangaTitles': decoded.manga.map((m) => m.title).toList(),
        'topLevelFields': topLevelFields(raw),
        'extras': {
          'formatVersion': extras.formatVersion,
          'appId': extras.appId,
          'mangaRepos': [
            for (final r in extras.mangaRepos)
              {'url': r.url, 'name': r.name, 'kind': r.kind},
          ],
        },
      }, expected);
    });

    test('field 7 leaves the manga bytes as they were', () {
      final decoded = Backup.decode(rawFixture('manga_repos_small'));
      final plain = Backup(
        manga: decoded.manga,
        categories: decoded.categories,
        sources: decoded.sources,
      );
      expect(plain.encode(), decoded.encodeMangaOnly());
      expect(
        sha256Hex(decoded.encodeMangaOnly()),
        expectedJson(
          'media_compat_expected.json',
          'media_compat_small',
        )['mangaOnlySha256'],
      );
    });
  });

  group('cloudstream_small (made by Android)', () {
    test('matches cloudstream_expected.json and round-trips', () {
      final raw = rawFixture('cloudstream_small');
      final decoded = roundTrip('cloudstream_small');
      final expected = expectedJson(
        'cloudstream_expected.json',
        'cloudstream_small',
      );
      expect(sha256Hex(raw), expected['protobufSha256']);
      expect(sha256Hex(rawMangaOnly(raw)), expected['mangaOnlySha256']);
      expect(
        decoded.manga.map((m) => m.title).toList(),
        expected['mangaTitles'],
      );
      expect(topLevelFields(raw), expected['topLevelFields']);
      expect(decoded.extras, isNull);
      expect([
        for (final r in decoded.cloudStreamRepos)
          {
            'url': r.url,
            'name': r.name,
            'extensions': [
              for (final e in r.extensions)
                {'internalName': e.internalName, 'name': e.name},
            ],
          },
      ], expected['cloudStreamRepos']);
    });

    test('without 7705 the manga fields are what manga_repos_small has', () {
      final cloud = Backup.decode(rawFixture('cloudstream_small'));
      final repos = Backup.decode(rawFixture('manga_repos_small'));
      expect(cloud.manga, repos.manga);
      expect(cloud.encodeMangaOnly(), repos.encodeMangaOnly());
    });
  });

  group('novels_small (made by desktop)', () {
    test('matches novels_expected.json and round-trips', () {
      final decoded = roundTrip('novels_small');
      final expected = expectedJson('novels_expected.json', 'novels_small');
      expect(novelsSummary(decoded), expected);
      expect(topLevelFields(rawFixture('novels_small')), [
        1,
        101,
        7700,
        7701,
        7702,
        7703,
      ]);
    });

    test('stock Mihon still reads the manga', () {
      final decoded = Backup.decode(rawFixture('novels_small'));
      final mihon = Backup.decode(decoded.encodeMangaOnly());
      expect(mihon.manga.single.title, 'Synthetic Manga');
      expect(mihon.manga.single.chapters, hasLength(1));
      expect(mihon.sources, [
        BackupSource(name: 'Synthetic Manga', sourceId: 5001),
      ]);
      expect(mihon.novels, isEmpty);
      expect(mihon.anime, isEmpty);
    });

    test('the light novel track keeps every field', () {
      final track = Backup.decode(rawFixture('novels_small'))
          .novels[1]
          .tracks
          .single;
      expect(
        (
          track.syncId,
          track.libraryId,
          track.remoteId,
          track.score,
          track.totalChapters,
        ),
        (1, 7, 20001, 8.0, 5),
      );
      expect(track.startedReadingDate, 1700000000000);
    });
  });
}
