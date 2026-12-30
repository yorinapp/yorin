/// Debug-only demo data for side-by-side screenshots with the native iPhone app, whose debug builds seed the same
/// data from `-uitest-*` launch arguments (apps/ios `LibraryNavDebugSeed`, `MediaDebugSeed`). Never in release
/// builds ([debugSeedsEnabled] is false with `dart.vm.product`).
///
/// Flutter does not see iOS launch arguments, so the seeds are chosen by a `shared_preferences` value written into
/// the app container's preferences before launch (`flutter.yorin_debug_seed` = `library,media`, comma-separated), or
/// by `--dart-define=YORIN_DEBUG_SEED=library,media` at build time ([debugSeedDefine], which wins).
/// Any seed marks onboarding done (iOS `-onboarding_completed YES`) and What's new seen (`whatsnew` keeps it);
/// - `library`: four categories of generated covers, five series being read (`-uitest-libnav-seed`);
/// - `welcome`: the full-screen "Welcome to the new Yorin" page after the import, with sample numbers;
/// - `media`: the Anime mode with five titles, progress and history (`-uitest-media`, without its demo source).
library;

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db/media_records.dart';
import '../data/db/records.dart';
import '../data/db/repositories/category_repository.dart';
import '../data/db/repositories/chapter_repository.dart';
import '../data/db/repositories/history_repository.dart';
import '../data/db/repositories/manga_repository.dart';
import '../data/db/repositories/media_repository.dart';
import '../data/db/yorin_database.dart';
import '../data/settings/settings_store.dart';
import '../domain/manga.dart';
import '../features/media_show/discover/discover_layout.dart' show DiscoverKeys;
import '../features/library/library_modes.dart' show ModeSettingKeys;
import '../features/onboarding/whats_new/release_notes.dart' show ReleaseNotes;
import '../features/settings/settings_keys.dart' show AppSettingKeys;
import '../sources/demo/demo_images.dart';

const debugSeedsEnabled = !bool.fromEnvironment('dart.vm.product');

/// Set when this launch ran a seed: the Flutter side of iOS `Onboarding.Launch.isTesting` (a `-uitest-*` launch),
/// which also skips the launch update check, so Settings › About shows no "Up to date" before a check is asked for.
bool debugSeedLaunch = false;

/// Set by the `welcome` seed: bootstrap then shows the "Welcome to the new Yorin" page with sample numbers.
bool debugWelcomePreview = false;

Future<void> runDebugSeeds(SettingsStore settings, YorinDatabase db) async {
  if (!debugSeedsEnabled) return;
  try {
    final raw = await _seedSelection();
    if (raw == null || raw.isEmpty) return;
    final seeds = raw.split(',').map((s) => s.trim()).toSet();
    debugSeedLaunch = true;
    debugWelcomePreview = seeds.contains('welcome');
    // Every seed starts onboarded, as the native shots pass `-onboarding_completed YES`.
    await settings.set(AppSettingKeys.onboardingCompleted, true);
    // Nor do they show What's new (iOS `-uitest-reset`), unless `whatsnew` asks for it (`-uitest-whatsnew`).
    // Native UI tests never show the media onboarding sheet or the mode chip's coach mark (`isTesting`).
    await settings.set(DiscoverKeys.onboarded, true);
    await settings.set(DiscoverKeys.chipCoachShown, true);
    if (!seeds.contains('whatsnew')) await settings.set(AppSettingKeys.whatsNewLastSeen, ReleaseNotes.latest.id);
    if (seeds.contains('library')) await _seedLibrary(db);
    if (seeds.contains('media')) {
      await settings.set(ModeSettingKeys.mediaEnabled, true);
      await settings.set(ModeSettingKeys.mode, 'anime');
      _seedMedia(db);
    }
  } catch (error) {
    debugPrint('debug seeds failed: $error');
  }
}

/// `--dart-define=YORIN_DEBUG_SEED=library,media` (the Flutter side of the `-uitest-*` launch arguments that
/// XCUITest passes) wins over the preference, so a harness need not write into the app container before launch.
const debugSeedDefine = String.fromEnvironment('YORIN_DEBUG_SEED');

/// The seeds to run: the dart-define when set, else the `flutter.yorin_debug_seed` preference.
Future<String?> _seedSelection() async {
  if (debugSeedDefine.isNotEmpty) return debugSeedDefine;
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.get('yorin_debug_seed');
  return raw is String ? raw : null;
}

/// iOS `LibraryNavDebugSeed.sourceID`: a source nothing has, so the series never fetch.
const _libnavSource = 7770003;

Future<void> _seedLibrary(YorinDatabase db) async {
  final categories = CategoryRepository(db);
  if (categories.all().any((c) => c.id != CategoryRecord.defaultId)) return;
  final mangas = MangaRepository(db);
  final chapters = ChapterRepository(db);
  final history = HistoryRepository(db);
  final shelves = <(String, List<String>)>[
    ('Reading', [for (var i = 1; i <= 14; i++) 'Reading $i']),
    ('Plan to read', [for (var i = 1; i <= 9; i++) 'Planned $i']),
    ('Completed', [for (var i = 1; i <= 6; i++) 'Done $i']),
    ('Webtoons', [for (var i = 1; i <= 5; i++) 'Webtoon $i']),
  ];
  var index = 0;
  for (final (name, titles) in shelves) {
    final category = categories.create(name);
    for (final title in titles) {
      index++;
      final manga = mangas.networkToLocal(
        SourceManga(
          url: 'libnav-seed/$index',
          title: title,
          // iOS `LibraryTrackingDebugSeed.coverFile(title, hue: index % 12 / 12)`: the cover shows its own title.
          thumbnailUrl: await seedTitleCover(title, hue: (index % 12) / 12),
          initialized: true,
        ),
        _libnavSource,
      );
      final id = manga.id!;
      if (name == 'Reading' && index <= 5) {
        chapters.syncChapters(
          [for (var c = 1; c <= 3; c++) SourceChapter(url: 'libnav-seed/$index/$c', name: 'Chapter $c')],
          manga,
        );
        final stored = chapters.chaptersOf(id);
        if (stored.isNotEmpty) {
          final first = stored.reduce((a, b) => a.sourceOrder > b.sourceOrder ? a : b);
          chapters.setRead([first.id!], true);
          history.recordRead(first.id!, at: nowMillis() - index * 60000);
        }
      }
      mangas.setFavorite(id, true, categories: [category.id!]);
    }
  }
}

/// iOS `MediaDebugSeed.seedLibrary`'s titles, under its demo source id range.
const _mediaSource = 7770200;

void _seedMedia(YorinDatabase db) {
  final media = MediaRepository(db);
  if (media.bySource(_mediaSource, '/watch/frieren') != null) return;
  const titles = [
    ('/watch/frieren', "Frieren: Beyond Journey's End", 10, 4, 420000),
    ('/watch/apothecary', 'The Apothecary Diaries', 24, 9, 0),
    ('/watch/dandadan', 'Dandadan', 11, 0, 0),
    ('/watch/mushishi', 'Mushishi', 26, 26, 0),
    ('/watch/orb', 'Orb: On the Movements of the Earth', 25, 2, 900000),
  ];
  for (var i = 0; i < titles.length; i++) {
    final (url, name, count, seen, at) = titles[i];
    final record = media.networkToLocal(MediaRecord(
      sourceId: _mediaSource,
      url: url,
      title: name,
      description: 'A demo title from the bundled Shiori Demo source.',
      genre: 'Adventure, Drama, Fantasy',
    ));
    final id = record.id!;
    media.syncEpisodes([
      for (var n = 1; n <= count; n++)
        MediaEpisodeRecord(mediaId: id, url: '$url/$n', name: 'Episode $n', episodeNumber: n.toDouble(), sourceOrder: n - 1),
    ], id);
    final stored = media.episodesOf(id)..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder));
    final now = nowMillis() - i * 26 * 3600000;
    for (final episode in stored.take(seen)) {
      media.saveProgress(
        episode.id!,
        const MediaProgress(positionMs: 1400000, durationMs: 1440000, watchedMs: 60000, markSeen: true),
        at: now - 60000,
      );
    }
    if (at > 0 && stored.length > seen) {
      media.saveProgress(stored[seen].id!, MediaProgress(positionMs: at, durationMs: 1440000, watchedMs: 60000), at: now);
    }
    media.setFavorite(id, true);
    // The native seed is two episodes behind its demo source for Frieren and one for Dandadan, so its launch refresh
    // finds new episodes (the poster's unread badge, "4/12 watched"); without the source here, add them as that
    // refresh would.
    final latest = const {'/watch/frieren': 12, '/watch/dandadan': 12}[url];
    if (latest != null) {
      media.syncEpisodes([
        for (var n = 1; n <= latest; n++)
          MediaEpisodeRecord(mediaId: id, url: '$url/$n', name: 'Episode $n', episodeNumber: n.toDouble(), sourceOrder: n - 1),
      ], id, now: nowMillis() + 1000);
    }
  }
}

/// iOS `LibraryTrackingDebugSeed.coverFile`: a 200 x 300 cover, a diagonal gradient from the hue at 55% saturation
/// and 85% brightness to 80% and 35%, the title in white 24-point heavy text at (14, 170), as a PNG data URI.
Future<String> seedTitleCover(String title, {required double hue}) async {
  const size = ui.Size(200, 300);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  ui.Color hsv(double s, double v) {
    final rgb = hueColor(hue * 360, saturation: s, value: v);
    return ui.Color(0xFF000000 | rgb);
  }

  canvas.drawRect(
    ui.Offset.zero & size,
    ui.Paint()..shader = ui.Gradient.linear(ui.Offset.zero, ui.Offset(size.width, size.height), [hsv(0.55, 0.85), hsv(0.8, 0.35)]),
  );
  final paragraph = (ui.ParagraphBuilder(ui.ParagraphStyle(maxLines: 4))
        ..pushStyle(ui.TextStyle(color: const ui.Color(0xFFFFFFFF), fontSize: 24, fontWeight: ui.FontWeight.w900))
        ..addText(title))
      .build()
    ..layout(const ui.ParagraphConstraints(width: 172));
  canvas.drawParagraph(paragraph, const ui.Offset(14, 170));
  final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return 'data:image/png;base64,${base64Encode(png!.buffer.asUint8List())}';
}
