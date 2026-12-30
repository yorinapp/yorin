// Demo data for the details parity captures: the titles `design-reference/ios/manga-details*.png` and
// `anime-details-*.png` show, with their covers cropped from those shots (no network in a test).
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/details/suggestions/suggestions_providers.dart';
import '../../features/details/suggestions/no_suggestions.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart' show databaseProvider;
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/details_database.dart';
import 'package:yorin/sources/manga_source.dart';

String fixtureCover(String name) => 'file://${File('test/parity/v-details/assets/$name.png').absolute.path}';

/// A source that answers with fixed details and chapters at once.
class FixtureSource implements MangaSource {
  FixtureSource({required this.id, required this.name, required this.details_, required this.chapters_, this.lang = 'fr'});

  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  final SourceManga details_;
  final List<SourceChapter> chapters_;

  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> popular(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> latest(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> search(String query, int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<SourceManga> details(SourceManga manga) async => details_;
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) async => chapters_;
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async => const [];
  @override
  Future<String> imageUrl(ReaderPage page) async => '';
}

/// The Potion Contest of the Pepper&Carrot source, as the iOS seed has it.
final potion = SourceManga(
  url: 'https://www.peppercarrot.com/en/webcomic/ep06_The-Potion-of-Flight.html',
  title: 'The Potion Contest',
  thumbnailUrl: fixtureCover('potion'),
  author: 'Episode 6',
  artist: 'David Revoy',
  description: 'Pepper&Carrot by David Revoy, CC BY 4.0 (peppercarrot.com).',
  genres: const ['Fantasy', 'Comedy'],
  status: MangaStatus.completed,
  initialized: true,
);

final potionSource = FixtureSource(
  id: 4242,
  name: 'Pepper&Carrot (FR)',
  details_: potion,
  chapters_: const [SourceChapter(url: '/potion/6', name: 'Episode 6', chapterNumber: 6)],
);

/// The local Strip Test (no cover, unknown status, three dated chapters).
const strip = SourceManga(url: 'strip-test', title: 'Strip Test', initialized: true);

final stripSource = FixtureSource(
  id: 0,
  name: 'Local source',
  details_: strip,
  chapters_: [
    for (var i = 3; i >= 1; i--)
      SourceChapter(
        url: 'strip-test/$i',
        name: 'Chapter 0$i',
        chapterNumber: i.toDouble(),
        dateUpload: DateTime(2026, 12, 15, 9).millisecondsSinceEpoch,
      ),
  ],
);

List<Override> detailsOverrides(List<MangaSource> sources) {
  final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
  return [
    appDatabaseProvider.overrideWith((ref) async => db),
    // Bootstrap's synchronous handle (the title aliases read it).
    databaseProvider.overrideWithValue(db),
    sourcesProvider.overrideWith((ref) => sources),
    // What the iPhone build wires: tracking, the web view, downloads; AniList knows nothing like it.
    detailsTrackingProvider.overrideWithValue(DetailsTracking(open: (_, _) async {})),
    detailsPlatformProvider.overrideWithValue(const _WebPlatform()),
    downloadsGatewayProvider.overrideWithValue(const _Downloads()),
    suggestionsServiceProvider.overrideWithValue(NoSuggestions()),
  ];
}

class _WebPlatform extends DefaultDetailsPlatform {
  const _WebPlatform();
  @override
  bool get canOpenWebView => true;
  @override
  Future<void> openWebView(BuildContext context, Uri url, {String? title}) async {}
}

class _Downloads extends NoDownloads {
  const _Downloads();
  @override
  bool get available => true;
  @override
  Stream<Map<int, ChapterDownloadStatus>> watch(int mangaId) => Stream.value(const {});
  @override
  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) {}
}

/// Decodes every image on screen for real (a widget test's fake clock never finishes a decode), then redraws.
Future<void> precacheParityImages(WidgetTester tester) async {
  for (var round = 0; round < 2; round++) {
    final elements = find.byType(Image).evaluate().toList();
    for (final element in elements) {
      final image = element.widget as Image;
      await tester.runAsync(() => precacheImage(image.image, element).timeout(const Duration(seconds: 2), onTimeout: () {}));
    }
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }
}
