// Demo data for the Library parity captures, close to the iOS seeds behind `design-reference/ios/library-*.png`:
// the libnav seed (generated gradient covers with the title, The Potion Contest from the details fixtures) and the
// media seed (Frieren, Orb, The Apothecary Diaries...).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_library/media_library_state.dart' show mediaContinueWatchingProvider, mediaKindsOf;

import '../v-details/details_fixtures.dart' show fixtureCover;

final _covers = Directory.systemTemp.createTempSync('yorin_libnav_covers');

/// iOS `LibraryTrackingDebugSeed.coverFile`: a 200x300 gradient of [hue] with the title in heavy white type. Call
/// from `setUpAll` (it renders with dart:ui) and use the returned `file://` URL as the cover.
Future<String> generatedCover(String title, double hue) async {
  final file = File('${_covers.path}/${title.replaceAll(RegExp('[^A-Za-z0-9]'), '-')}.png');
  if (file.existsSync()) return 'file://${file.path}';
  const size = Size(200, 300);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final top = HSVColor.fromAHSV(1, hue * 360, 0.55, 0.8).toColor();
  final bottom = HSVColor.fromAHSV(1, hue * 360, 0.8, 0.3).toColor();
  canvas.drawRect(
    Offset.zero & size,
    Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [top, bottom]),
  );
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: 'CupertinoSystemDisplay', fontSize: 22, fontWeight: FontWeight.w800))
    ..pushStyle(ui.TextStyle(color: const Color(0xFFFFFFFF)))
    ..addText(title);
  final paragraph = builder.build()..layout(const ui.ParagraphConstraints(width: 176));
  canvas.drawParagraph(paragraph, Offset(16, (size.height - paragraph.height) / 2));
  final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  return 'file://${file.path}';
}

LibraryManga libraryManga(int id, String title, {String? cover, int unread = 0, int read = 0, int total = 0, int lastRead = 0, List<int> categories = const []}) =>
    LibraryManga(
      manga: MangaRecord(id: id, source: 7770003, url: '/$id', title: title, thumbnailUrl: cover, favorite: true),
      unread: unread,
      read: read,
      bookmarks: 0,
      totalChapters: total,
      lastRead: lastRead,
      latestFetch: 0,
      categoryIds: categories,
    );

/// The libnav seed: The Potion Contest in Default (1 unread, being read), Reading 1-14 in Reading (the first ones
/// being read). Covers are generated in [loadLibnavCovers].
List<LibraryManga> libnavLibrary = const [];

Future<void> loadLibnavCovers() async {
  final reading = <LibraryManga>[];
  for (var i = 1; i <= 14; i++) {
    reading.add(libraryManga(
      10 + i,
      'Reading $i',
      cover: await generatedCover('Reading $i', (i % 12) / 12),
      unread: 2,
      read: 1,
      total: 3,
      lastRead: i <= 5 ? 90 - i : 0,
      categories: [1],
    ));
  }
  libnavLibrary = [
    libraryManga(1, 'The Potion Contest', cover: fixtureCover('potion'), unread: 1, total: 1, lastRead: 100),
    ...reading,
  ];
}

List<Override> libnavOverrides() => [
      libraryProvider.overrideWith((ref) => Stream.value(libnavLibrary)),
      categoriesProvider.overrideWith((ref) => Stream.value(const [CategoryRecord(id: 1, name: 'Reading', order: 0)])),
    ];

/// The mode store fixed on [mode], with Anime, Movies & TV and Books switched on.
class FixedMode extends ModeNotifier {
  FixedMode(this.mode);
  final LibraryMode mode;

  @override
  ModeState build() => ModeState(flags: const ModeFlags(media: true, novels: true), stored: mode);
}

Override fixedMode(LibraryMode mode) => modeProvider.overrideWith(() => FixedMode(mode));

// MARK: Media

MediaRecord _media(int id, String title, {MediaKind kind = MediaKind.anime}) =>
    MediaRecord(id: id, kind: kind, sourceId: 1, url: '/m/$id', title: title, favorite: true);

LibraryMedia _entry(MediaRecord media, {int seen = 0, int total = 0, int newEpisodes = 0, int lastSeen = 0, List<int> categories = const []}) => LibraryMedia(
      media: media,
      unseen: total - seen,
      seen: seen,
      totalEpisodes: total,
      lastSeen: lastSeen,
      latestFetch: 0,
      categoryIds: categories,
      newEpisodes: newEpisodes,
    );

/// The five status categories, as a first visit creates them.
const mediaStatusCategories = [
  MediaCategoryRecord(id: 1, name: 'Watching', order: 0, syncUuid: 'w'),
  MediaCategoryRecord(id: 2, name: 'Plan to watch', order: 1, syncUuid: 'p'),
  MediaCategoryRecord(id: 3, name: 'Completed', order: 2, syncUuid: 'c'),
  MediaCategoryRecord(id: 4, name: 'On hold', order: 3, syncUuid: 'h'),
  MediaCategoryRecord(id: 5, name: 'Dropped', order: 4, syncUuid: 'd'),
];

final _frieren = _media(1, "Frieren: Beyond Journey's End");
final _apothecary = _media(2, 'The Apothecary Diaries');
final _orb = _media(3, 'Orb: On the Movements of the Earth');
final _dungeon = _media(4, 'Delicious in Dungeon');
final _mushishi = _media(5, 'Mushishi');

/// The iOS media seed's anime: three watching, one planned, one completed; Frieren and Orb part-way through.
final animeLibrary = [
  _entry(_frieren, seen: 4, total: 28, newEpisodes: 2, lastSeen: 100, categories: [1]),
  _entry(_apothecary, seen: 3, total: 24, lastSeen: 90, categories: [1]),
  _entry(_orb, seen: 2, total: 25, lastSeen: 80, categories: [1]),
  _entry(_dungeon, total: 24, categories: [2]),
  _entry(_mushishi, seen: 26, total: 26, categories: [3]),
];

MediaHistoryItem _history(MediaRecord media, int id, {required int episode, required int positionMs, required int durationMs, required int lastSeen}) =>
    MediaHistoryItem(
      media: media,
      episode: MediaEpisodeRecord(
        id: id,
        mediaId: media.id!,
        url: '${media.url}/$episode',
        name: 'Episode $episode',
        episodeNumber: episode.toDouble(),
        positionMs: positionMs,
        durationMs: durationMs,
      ),
      history: MediaHistoryRecord(id: id, episodeId: id, lastSeen: lastSeen),
    );

/// Frieren E5 with 17 minutes left, Orb E3 with 9 minutes left.
final animeHistory = [
  _history(_frieren, 1, episode: 5, positionMs: 7 * 60000, durationMs: 24 * 60000, lastSeen: 100),
  // Seeded like the app: an E1 history row with no position; it stays out of Continue watching.
  _history(_apothecary, 3, episode: 1, positionMs: 0, durationMs: 24 * 60000, lastSeen: 95),
  _history(_orb, 2, episode: 3, positionMs: 15 * 60000, durationMs: 24 * 60000, lastSeen: 90),
];

List<Override> mediaOverrides({List<LibraryMedia> library = const [], List<MediaHistoryItem> history = const []}) => [
      mediaLibraryProvider.overrideWith((ref) => Stream.value(library)),
      mediaCategoriesProvider.overrideWith((ref) => Stream.value(mediaStatusCategories)),
      recentMediaHistoryProvider.overrideWith((ref) => Stream.value(history)),
      // The database's Continue watching rule: the latest episode started and not seen.
      mediaContinueWatchingProvider.overrideWith(
        (ref, mode) => Stream.value([
          for (final h in history)
            if (mediaKindsOf(mode).contains(h.media.kind) && !h.episode.seen && h.episode.positionMs > 0) h,
        ]),
      ),
    ];
