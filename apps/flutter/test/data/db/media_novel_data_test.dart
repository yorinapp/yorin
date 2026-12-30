import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/novels/novel_ids.dart';

/// The media and novel tables against the shipped migrations: ports of iOS `MediaDatabaseTests`, `MediaMoveTests`
/// and `NovelSchemaTests`.
void main() {
  late YorinDatabase db;
  late MediaRepository media;
  late NovelRepository novels;

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    media = MediaRepository(db);
    novels = NovelRepository(db);
  });
  tearDown(() => db.close());

  List<MediaEpisodeRecord> episodes(int mediaId, List<double> numbers, {String prefix = '/e'}) => [
        for (final n in numbers) MediaEpisodeRecord(mediaId: mediaId, url: '$prefix/$n', name: 'Episode $n', episodeNumber: n),
      ];

  group('media', () {
    test('networkToLocal inserts once and fills a missing backdrop', () {
      final first = media.networkToLocal(const MediaRecord(sourceId: 5, url: '/a', title: 'Frieren'));
      final again = media.networkToLocal(
        const MediaRecord(sourceId: 5, url: '/a', title: 'Other', thumbnailUrl: 't', backgroundUrl: 'b'),
      );
      expect(again.id, first.id);
      expect(again.title, 'Frieren');
      expect(again.backgroundUrl, 'b');
    });

    test('first sync is never new; later episodes are; dropped episodes with state stay', () {
      final m = media.networkToLocal(const MediaRecord(sourceId: 5, url: '/a', title: 'Frieren'));
      media.setFavorite(m.id!, true, now: 100);
      expect(media.syncEpisodes(episodes(m.id!, [1, 2]), m.id!, now: 200), 0);
      expect(media.episodesOf(m.id!).map((e) => e.dateFetch), [0, 0]);
      final one = media.episodesOf(m.id!).first;
      media.saveProgress(one.id!, const MediaProgress(positionMs: 5000, durationMs: 60000, watchedMs: 5000), at: 300);

      expect(media.syncEpisodes(episodes(m.id!, [2, 3]), m.id!, now: 400), 1);
      final stored = media.episodesOf(m.id!);
      // Episode 1 was dropped by the source but has a position, so it stays.
      expect(stored.map((e) => e.url).toSet(), {'/e/1.0', '/e/2.0', '/e/3.0'});
      final lib = media.library().single;
      expect(lib.totalEpisodes, 3);
      expect(lib.lastSeen, 300);
      expect(lib.newEpisodes, 1);
      expect(media.episodeUpdates(since: 0).single.episode.url, '/e/3.0');
      expect(media.continueWatching().single.episode.id, one.id);
      expect(media.recentHistory().single.remainingMs, 55000);
    });

    test('a repeated link keeps the first and no longer fails the sync (iOS syncEpisodesKeepsTheFirstOfARepeatedLink)', () {
      final m = media.networkToLocal(const MediaRecord(sourceId: 5, url: '/dup', title: 'Movie'));
      // A source listing the same video twice used to fail the whole sync on the unique (media, url) index.
      final list = [
        MediaEpisodeRecord(mediaId: m.id!, url: '/movie', name: 'Movie'),
        MediaEpisodeRecord(mediaId: m.id!, url: '/movie', name: 'Movie (again)'),
        MediaEpisodeRecord(mediaId: m.id!, url: '/extra', name: 'Extra'),
      ];
      media.syncEpisodes(list, m.id!, now: 100);
      media.syncEpisodes(list, m.id!, now: 200);
      final stored = media.episodesOf(m.id!);
      expect(stored.map((e) => e.url).toList()..sort(), ['/extra', '/movie']);
      expect(stored.firstWhere((e) => e.url == '/movie').name, 'Movie');
    });

    test('progress marks seen without clearing it; unseen resets position', () {
      final m = media.networkToLocal(const MediaRecord(sourceId: 5, url: '/b', title: 'B'));
      media.syncEpisodes(episodes(m.id!, [1]), m.id!);
      final id = media.episodesOf(m.id!).single.id!;
      media.saveProgress(id, const MediaProgress(positionMs: 59000, durationMs: 60000, watchedMs: 10, markSeen: true));
      media.saveProgress(id, const MediaProgress(positionMs: 100, durationMs: 0, watchedMs: 5));
      var e = media.episode(id)!;
      expect(e.seen, isTrue);
      expect(e.durationMs, 60000);
      media.setSeen([id], false);
      e = media.episode(id)!;
      expect(e.seen, isFalse);
      expect(e.positionMs, 0);
      expect(media.lastSeen([id]).keys, [id]);
      media.removeHistoryOf(m.id!);
      expect(media.lastSeen([id]), isEmpty);
    });

    test('kinds filter the library', () {
      final anime = media.networkToLocal(const MediaRecord(sourceId: 1, url: '/x', title: 'X'));
      final movie = media.networkToLocal(const MediaRecord(sourceId: 1, url: '/y', title: 'Y', kind: MediaKind.movie));
      media.setFavorite(anime.id!, true);
      media.setFavorite(movie.id!, true);
      expect(media.library(kinds: {MediaKind.movie}).map((l) => l.media.title), ['Y']);
      expect(media.library().map((l) => l.media.title), ['X', 'Y']);
    });

    test('categories, tracks, external ids, mappings', () {
      final m = media.networkToLocal(const MediaRecord(sourceId: 1, url: '/x', title: 'X'));
      final a = media.createCategory('Watching');
      final b = media.createCategory('Done');
      expect(a.syncUuid, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      media.reorderCategories([b.id!, a.id!]);
      expect(media.categories().map((c) => c.name), ['Done', 'Watching']);
      media.setFavorite(m.id!, true, categories: [a.id!, a.id!]);
      expect(media.categoryIdsOf(m.id!), [a.id]);

      media.saveTrack(MediaTrackRecord(mediaId: m.id!, trackerId: 2, remoteId: 1));
      media.saveTrack(MediaTrackRecord(mediaId: m.id!, trackerId: 2, remoteId: 9, lastEpisodeSeen: 3));
      expect(media.tracksOf(m.id!).single.remoteId, 9);
      expect(media.tracksOn(2), hasLength(1));

      media.setExternalIds(m.id!, {'anilist': '21', 'mal': '1'});
      media.setExternalIds(m.id!, {'anilist': '22'});
      expect(media.externalIds(m.id!), {'anilist': '22', 'mal': '1'});
      expect(media.byExternalId('mal', '1').single.id, m.id);

      media.saveMapping(const MediaMappingRecord(catalogProvider: 'anilist', catalogId: '21', sourceId: 1, url: '/u', manual: true));
      media.saveMapping(const MediaMappingRecord(catalogProvider: 'anilist', catalogId: '21', sourceId: 1, url: '/auto'));
      expect(media.mappings('anilist', '21').single.url, '/u');
    });

    test('moving keeps progress by episode number', () {
      final m = media.networkToLocal(const MediaRecord(sourceId: 1, url: '/old', title: 'Show'));
      media.syncEpisodes(episodes(m.id!, [1, 2, 3]), m.id!);
      final two = media.episodesOf(m.id!)[1];
      media.setSeen([two.id!], true);
      final moved = media.moveMedia(m.id!, sourceId: 2, url: '/new', incoming: episodes(m.id!, [1, 2], prefix: '/n'))!;
      expect(moved.sourceId, 2);
      final stored = media.episodesOf(m.id!);
      expect(stored.map((e) => e.url), ['/n/1.0', '/n/2.0']);
      expect(stored[1].seen, isTrue);
      expect(stored[1].id, two.id);
    });

    test('remap pairs by order when numbers hardly overlap', () {
      final stored = [
        for (var i = 1; i <= 3; i++)
          MediaEpisodeRecord(id: i, mediaId: 1, url: '/s/$i', name: '$i', episodeNumber: i.toDouble(), seen: i == 1),
      ];
      final incoming = [
        for (var i = 13; i <= 15; i++) MediaEpisodeRecord(mediaId: 1, url: '/i/$i', name: '$i', episodeNumber: i.toDouble()),
      ];
      final plan = MediaEpisodeRemap.plan(stored, incoming);
      expect(plan.updates.map((e) => e.id), [1, 2, 3]);
      expect(plan.updates.first.url, '/i/13');
      expect(plan.updates.first.seen, isTrue);
      expect(plan.inserts, isEmpty);
      expect(plan.deletes, isEmpty);
    });
  });

  group('novels', () {
    List<NovelChapterRecord> chapterList(int novelId, List<int> numbers) => [
          for (final n in numbers) NovelChapterRecord(novelId: novelId, url: '/c/$n', name: 'Chapter $n', number: n.toDouble()),
        ];

    test('sync, progress, library counts and recents', () {
      final n = novels.networkToLocal(const NovelRecord(sourceId: 9, url: '/n', title: 'Mushoku'));
      novels.setFavorite(n.id!, true, now: 100);
      expect(novels.syncChapters(chapterList(n.id!, [1, 2, 3]), n.id!, now: 50), 0);
      final cs = novels.chaptersOf(n.id!);
      novels.saveProgress(cs[0].id!, const NovelProgress(locator: '{"p":1}', progress: 1, markRead: true, readMs: 9), at: 200);
      novels.saveProgress(cs[1].id!, const NovelProgress(locator: '{"p":0.5}', progress: 0.5, readMs: 3), at: 300);
      expect(novels.syncChapters(chapterList(n.id!, [1, 2, 3, 4]), n.id!, now: 400), 1);

      final lib = novels.library().single;
      expect(lib.totalChapters, 4);
      expect(lib.readCount, 1);
      expect(lib.unread, 3);
      expect(lib.progress, closeTo(1.5 / 4, 1e-9));
      expect(lib.lastRead, 300);
      expect(lib.newChapters, 1);
      expect(novels.recents().single.chapterId, cs[1].id);
      expect(novels.updates().single.chapterName, 'Chapter 4');

      novels.setRead([cs[1].id!], false);
      final reset = novels.chapter(cs[1].id!)!;
      expect(reset.locator, isNull);
      expect(reset.progress, 0);

      novels.setDownloaded([cs[2].id!], true);
      expect(novels.idsWithDownloads(), {n.id});
      novels.removeHistory(n.id!);
      expect(novels.recents(), isEmpty);
    });

    test('details, categories, tracks, repos', () {
      final n = novels.networkToLocal(const NovelRecord(sourceId: 9, url: '/n', title: 'T'));
      final updated = novels.updateDetails(n.id!, const NovelDetails(author: 'A', genres: ['x', 'y']), now: 5)!;
      expect(updated.author, 'A');
      expect(updated.genre, 'x, y');
      expect(updated.initialized, isTrue);
      expect(updated.title, 'T');

      final c = novels.createCategory('Reading');
      novels.setCategories(n.id!, [c.id!]);
      expect(novels.categoryIdsOf(n.id!), [c.id]);
      novels.deleteCategory(c.id!);
      expect(novels.categoryIdsOf(n.id!), isEmpty);

      novels.saveTrack(NovelTrackRecord(novelId: n.id!, trackerId: 2, remoteId: 1));
      novels.saveTrack(NovelTrackRecord(novelId: n.id!, trackerId: 2, remoteId: 2));
      expect(novels.tracksOf(n.id!).single.remoteId, 2);

      final r1 = novels.saveSourceRepo(const NovelSourceRepoRecord(url: 'https://a'));
      final r2 = novels.saveSourceRepo(const NovelSourceRepoRecord(url: 'https://b'));
      expect([r1.position, r2.position], [0, 1]);
      final renamed = novels.saveSourceRepo(const NovelSourceRepoRecord(url: 'https://a', name: 'A'));
      expect(renamed.position, 0);
      novels.reorderSourceRepos(['https://b', 'https://a']);
      expect(novels.sourceRepos().map((r) => r.url), ['https://b', 'https://a']);
    });

    test('library filter keeps books as downloaded and sorts', () {
      LibraryNovel item(int id, String title, {int unread = 0, int source = 9, NovelKind kind = NovelKind.web}) =>
          LibraryNovel(
            novel: NovelRecord(id: id, sourceId: source, url: '/$id', title: title, kind: kind),
            unread: unread,
            readCount: 0,
            totalChapters: unread,
            lastRead: 0,
            latestFetch: 0,
            categoryIds: const [],
            newChapters: 0,
            progress: 0,
          );
      final items = [
        item(1, 'beta', unread: 2),
        item(2, 'Alpha', unread: 5),
        item(3, 'Book', source: NovelIds.localSourceId, kind: NovelKind.book),
      ];
      expect(
        const NovelLibraryFilter(downloadedOnly: true).apply(items, downloaded: {1}).map((i) => i.id),
        [1, 3],
      );
      expect(
        const NovelLibraryFilter(sort: NovelLibrarySort.unread).apply(items, downloaded: {}).map((i) => i.id),
        [2, 1, 3],
      );
      expect(const NovelLibraryFilter(kinds: {NovelKind.book}).apply(items, downloaded: {}).single.id, 3);
      expect(const NovelLibraryFilter(query: 'ALP').apply(items, downloaded: {}).single.id, 2);
    });
  });
}
