/// The hits Search's media rows show (the `UnifiedSearchHit` initialisers of iOS): a library title, an add-on
/// catalog card, an AniList title, an anime source's result and a catalogue book.
library;

import '../../../data/db/media_records.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../domain/media/media_search_merge.dart';
import '../../../domain/novels/book_catalogs.dart';
import '../../../sources/media/media_models.dart';
import '../../media_show/catalog/catalog_models.dart';
import '../../media_show/discover/discover_screen.dart' show MediaItemCaption;
import '../../media_show/library/media_library_slivers.dart' show mediaTargetOf;
import '../../media_show/media_show_paths.dart';
import '../../media_show/detail/anilist_title.dart' show AniListTitle;
import '../../media_show/media_target.dart';
import '../../novels/books/book_sheet.dart';
import '../../stremio/core/stremio_models.dart';
import '../../stremio/data/stremio_entry_store.dart';
import '../../stremio/ui/tv_discover_model.dart' show TvDiscoverText;
import '../search_hit.dart';
import '../search_logic.dart';
import '../../../l10n/l10n.dart';

abstract final class MediaSearchHits {
  /// A title of the media library.
  static SearchHit libraryMedia(LibraryMedia entry) {
    final media = entry.media;
    final kind = switch (media.kind) {
      MediaKind.anime => SearchSection.anime,
      MediaKind.movie => SearchSection.movies,
      MediaKind.tv => SearchSection.shows,
      MediaKind.other => null,
    };
    return SearchHit(
      id: 'lib-media-${media.id ?? 0}',
      title: media.title,
      cover: media.thumbnailUrl,
      subtitle: switch (media.kind) {
        MediaKind.anime => currentL10n().browseScopeAnime,
        MediaKind.movie => currentL10n().browseKindMovie,
        MediaKind.tv => currentL10n().browseKindTVShow,
        MediaKind.other => null,
      },
      kind: kind,
      location: MediaShowPaths.detail,
      extra: mediaTargetOf(media),
      inLibrary: true,
      key: '${media.kind == MediaKind.anime ? 'anime' : 'video'}|${media.title}',
    );
  }

  /// An add-on catalog card; [anime] when its type says so or the detector knows it. [posterCaption] captions it as
  /// the popular rows' `TVPosterRow` does (iOS `TVDiscoverModel.caption`: "Anime" only when the detector knows it,
  /// the year or else the release info, the rating); otherwise as a search result.
  static SearchHit stremio(StremioMetaPreview item, {required bool anime, bool? detectedAnime, bool posterCaption = false}) {
    final labelled = anime && item.type != 'anime';
    return SearchHit(
      id: 'stremio-${item.type}-${item.id}',
      title: item.name,
      cover: item.poster,
      subtitle: posterCaption
          ? TvDiscoverText.caption(item, isAnime: detectedAnime ?? labelled)
          : MediaSearchMerge.catalogCaption(anime: anime, labelAnime: labelled, year: item.year, rating: item.imdbRating),
      location: MediaShowPaths.detail,
      extra: StremioEntryStore.targetOf(item),
      key: '${anime ? 'anime' : 'video'}|${item.name}',
      kind: anime ? SearchSection.anime : _catalogKind(item.type),
    );
  }

  static SearchSection? _catalogKind(String type) => SearchSection.forCatalogType(type);

  /// An AniList title; opens its AniList-backed page. Search results caption it with the facts
  /// line ("TV · 2023 · 12 eps · ★ 80%"); the popular row with the poster caption ("TV · ★ 73%", iOS `CatalogPoster`).
  /// [romajiTitle] shows the poster under `media.title` whatever the English titles setting (iOS `CatalogPoster` in
  /// the popular row); the page it opens still uses the English name.
  static SearchHit anilist(CatalogMedia media, {required bool english, bool posterCaption = false, bool romajiTitle = false}) {
    final name = english && (media.english ?? '').isNotEmpty ? media.english! : media.title;
    return SearchHit(
      id: 'anilist-${media.id}',
      title: romajiTitle ? media.title : name,
      cover: media.cover,
      subtitle: posterCaption ? media.posterCaption : media.factsLine(withSeason: false),
      // iOS `AniListTitle.route`: the AniList-backed title page, which finds the title on every source itself.
      location: MediaShowPaths.detail,
      extra: AniListTitle.target(media, english: english),
      key: 'anime|$name',
      kind: SearchSection.anime,
    );
  }

  /// An anime source's result: "2023 · on AllAnime". Always the source's own title (iOS `init(source:)`): only
  /// AniList hits follow the English titles setting.
  static SearchHit source(MediaItem item, {required int sourceId, required String sourceName}) {
    final name = item.title;
    return SearchHit(
      id: 'source-$sourceId-${item.id}',
      title: name,
      cover: item.cover,
      subtitle: [?MediaItemCaption.text(item), currentL10n().browseOnSource(sourceName)].join(' · '),
      location: MediaShowPaths.detail,
      extra: MediaTarget(sourceId: sourceId, url: item.url, title: name, coverUrl: item.cover, kind: MediaKind.anime),
      key: 'anime|$name',
      kind: SearchSection.anime,
    );
  }

  /// A catalogue book: it opens its sheet (Find a copy), never a page.
  static SearchHit book(CatalogBook book) => SearchHit(
        id: 'book-${book.id}',
        title: book.title,
        cover: book.coverUrl,
        subtitle: [?book.authors.firstOrNull, ?book.year?.toString()].join(' · '),
        key: 'book|${book.title}',
        kind: SearchSection.books,
        open: (context) => showCatalogBookSheet(context, book),
      );
}
