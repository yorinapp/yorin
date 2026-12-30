import 'dart:typed_data';

import 'models/anime.dart';
import 'models/extras.dart';
import 'models/manga.dart';
import 'models/novel.dart';
import 'models/source_preferences.dart';
import 'models/sources.dart';
import 'models/yorin.dart';
import 'value.dart';
import 'wire.dart';

export 'models/anime.dart';
export 'models/extras.dart';
export 'models/manga.dart';
export 'models/media_refs.dart';
export 'models/novel.dart';
export 'models/source_preferences.dart';
export 'models/sources.dart';
export 'models/yorin.dart';
export 'wire.dart' show BackupFormatException;

/// Top-level field numbers (docs/media-backup-format.md, "Top level").
abstract final class BackupField {
  static const manga = 1;
  static const categories = 2;

  /// Aniyomi's old layout: anime, anime categories, anime sources. Read, never written.
  static const legacyAnime = 3;
  static const legacyAnimeCategories = 4;
  static const legacyAnimeSources = 103;

  /// The old source list (name in field 0, id in field 1). Read, never written.
  static const brokenSources = 100;
  static const sources = 101;

  /// Mihon's per-source preferences (`BackupSourcePreferences`).
  static const sourcePreferences = 105;

  /// Mihon's APK extension repos; Android writes them, iOS and desktop skip them.
  static const extensionRepos = 106;
  static const isLegacy = 500;
  static const anime = 501;
  static const animeCategories = 502;
  static const animeSources = 503;
  static const shioriExtras = 7700;
  static const novels = 7701;
  static const novelCategories = 7702;
  static const novelSources = 7703;
  static const queue = 7704;

  /// Android only; iOS and desktop skip them.
  static const cloudStreamRepos = 7705;
}

/// A `.tachibk`'s content: Tachiyomi's manga fields, Aniyomi's anime fields (500–503, or 3/4/103
/// in its old layout) and Yorin's (7700–7705). Unknown fields are skipped on read, as iOS does.
class Backup with BackupValue {
  Backup({
    this.manga = const [],
    this.categories = const [],
    this.sources = const [],
    this.sourcePreferences = const [],
    this.extensionRepos = const [],
    this.anime = const [],
    this.animeCategories = const [],
    this.animeSources = const [],
    this.extras,
    this.novels = const [],
    this.novelCategories = const [],
    this.novelSources = const [],
    this.queue = const [],
    this.cloudStreamRepos = const [],
  });

  final List<BackupManga> manga;
  final List<BackupCategory> categories;
  final List<BackupSource> sources;
  /// The preferences of each extension source (105), written by Android only.
  final List<BackupSourcePreferences> sourcePreferences;
  final List<BackupExtensionRepo> extensionRepos;

  /// Aniyomi's anime (501, or 3 in its old layout).
  final List<BackupAnime> anime;

  /// Anime categories (502, or 4); `BackupAnime.categories` holds their `order`.
  final List<BackupCategory> animeCategories;

  /// Anime source names (503, or 103).
  final List<BackupSource> animeSources;

  /// Yorin's extras (7700); written only when not empty.
  final ShioriExtras? extras;
  final List<BackupNovel> novels;
  final List<BackupCategory> novelCategories;
  final List<BackupSource> novelSources;

  /// The Binge queue (7704), in queue order.
  final List<BackupQueueEntry> queue;
  final List<BackupCloudStreamRepo> cloudStreamRepos;

  /// Whether Aniyomi's media fields (500–503) get written.
  bool get hasMedia =>
      anime.isNotEmpty || animeCategories.isNotEmpty || animeSources.isNotEmpty;

  /// Decodes an uncompressed backup. Throws [BackupFormatException] when it isn't one.
  factory Backup.decode(List<int> protobuf) {
    final manga = <BackupManga>[];
    final categories = <BackupCategory>[];
    final sources = <BackupSource>[];
    final extensionRepos = <BackupExtensionRepo>[];
    final sourcePreferences = <BackupSourcePreferences>[];
    final anime = <BackupAnime>[];
    final animeCategories = <BackupCategory>[];
    final animeSources = <BackupSource>[];
    final legacyAnime = <BackupAnime>[];
    final legacyCategories = <BackupCategory>[];
    final legacySources = <BackupSource>[];
    final novels = <BackupNovel>[];
    final novelCategories = <BackupCategory>[];
    final novelSources = <BackupSource>[];
    final queue = <BackupQueueEntry>[];
    final cloudStream = <BackupCloudStreamRepo>[];
    ShioriExtras? extras;
    var isLegacy = true;
    final r = ProtoReader(protobuf);
    while (r.next()) {
      switch (r.field) {
        case BackupField.manga:
          manga.add(BackupManga.decode(r.readBytes()));
        case BackupField.categories:
          categories.add(BackupCategory.decode(r.readBytes()));
        case BackupField.brokenSources:
          sources.add(BackupSource.decode(r.readBytes(), broken: true));
        case BackupField.sources:
          sources.add(BackupSource.decode(r.readBytes()));
        case BackupField.sourcePreferences:
          sourcePreferences.add(BackupSourcePreferences.decode(r.readBytes()));
        case BackupField.extensionRepos:
          extensionRepos.add(BackupExtensionRepo.decode(r.readBytes()));
        case BackupField.isLegacy:
          isLegacy = r.readBool();
        case BackupField.anime:
          anime.add(BackupAnime.decode(r.readBytes()));
        case BackupField.animeCategories:
          animeCategories.add(BackupCategory.decode(r.readBytes()));
        case BackupField.animeSources:
          animeSources.add(BackupSource.decode(r.readBytes()));
        case BackupField.legacyAnime:
          legacyAnime.add(BackupAnime.decode(r.readBytes()));
        case BackupField.legacyAnimeCategories:
          legacyCategories.add(BackupCategory.decode(r.readBytes()));
        case BackupField.legacyAnimeSources:
          legacySources.add(BackupSource.decode(r.readBytes()));
        case BackupField.shioriExtras:
          extras = ShioriExtras.decode(r.readBytes());
        case BackupField.novels:
          novels.add(BackupNovel.decode(r.readBytes()));
        case BackupField.novelCategories:
          novelCategories.add(BackupCategory.decode(r.readBytes()));
        case BackupField.novelSources:
          novelSources.add(BackupSource.decode(r.readBytes()));
        case BackupField.queue:
          queue.add(BackupQueueEntry.decode(r.readBytes()));
        case BackupField.cloudStreamRepos:
          cloudStream.add(BackupCloudStreamRepo.decode(r.readBytes()));
        default:
          r.skip();
      }
    }
    // Aniyomi's rule: a backup that doesn't say `isLegacy = false` may carry the old layout,
    // which goes in front of anything at 501–503.
    return Backup(
      manga: manga,
      categories: categories,
      sources: sources,
      sourcePreferences: sourcePreferences,
      extensionRepos: extensionRepos,
      anime: isLegacy ? [...legacyAnime, ...anime] : anime,
      animeCategories: isLegacy
          ? [...legacyCategories, ...animeCategories]
          : animeCategories,
      animeSources: isLegacy
          ? [...legacySources, ...animeSources]
          : animeSources,
      extras: extras,
      novels: novels,
      novelCategories: novelCategories,
      novelSources: novelSources,
      queue: queue,
      cloudStreamRepos: cloudStream,
    );
  }

  /// The uncompressed backup, top-level fields in kotlinx's declaration order (Android's
  /// `Backup.kt`, which desktop follows): 1, 2, 101, 106, 500–503, 7700–7705. The manga fields come
  /// first, byte for byte as before media existed; 500 = false only when there is media; 7700
  /// only when the extras have content. iOS writes 7701–7704 before 7700 (`Backup.swift`), so an
  /// iOS backup with both novels or a queue and extras re-encodes in a different order; readers
  /// don't depend on it.
  Uint8List encode() {
    final w = ProtoWriter();
    _writeManga(w);
    for (final prefs in sourcePreferences) {
      w.writeBytes(BackupField.sourcePreferences, prefs.encode());
    }
    for (final repo in extensionRepos) {
      w.writeBytes(BackupField.extensionRepos, repo.encode());
    }
    if (hasMedia) w.writeBool(BackupField.isLegacy, false, always: true);
    for (final entry in anime) {
      w.writeBytes(BackupField.anime, entry.encode());
    }
    for (final category in animeCategories) {
      w.writeBytes(
        BackupField.animeCategories,
        category.encode(includeId: true, includeSection: true),
      );
    }
    for (final source in animeSources) {
      w.writeBytes(BackupField.animeSources, source.encode(alwaysId: true));
    }
    final extras = this.extras;
    if (extras != null && !extras.isEmpty) {
      w.writeBytes(BackupField.shioriExtras, extras.encode());
    }
    for (final novel in novels) {
      w.writeBytes(BackupField.novels, novel.encode());
    }
    for (final category in novelCategories) {
      w.writeBytes(
        BackupField.novelCategories,
        category.encode(includeId: true),
      );
    }
    for (final source in novelSources) {
      w.writeBytes(BackupField.novelSources, source.encode(alwaysId: true));
    }
    for (final entry in queue) {
      w.writeBytes(BackupField.queue, entry.encode());
    }
    for (final repo in cloudStreamRepos) {
      w.writeBytes(BackupField.cloudStreamRepos, repo.encode());
    }
    return w.toBytes();
  }

  /// Fields 1, 2 and 101 alone: what stock Mihon reads (the fixtures' `mangaOnlySha256`).
  Uint8List encodeMangaOnly() {
    final w = ProtoWriter();
    _writeManga(w);
    return w.toBytes();
  }

  void _writeManga(ProtoWriter w) {
    for (final entry in manga) {
      w.writeBytes(BackupField.manga, entry.encode());
    }
    for (final category in categories) {
      w.writeBytes(BackupField.categories, category.encode());
    }
    for (final source in sources) {
      w.writeBytes(BackupField.sources, source.encode());
    }
  }

  @override
  List<Object?> get props => [
    manga,
    categories,
    sources,
    sourcePreferences,
    extensionRepos,
    anime,
    animeCategories,
    animeSources,
    extras,
    novels,
    novelCategories,
    novelSources,
    queue,
    cloudStreamRepos,
  ];
}
