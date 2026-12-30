import 'package:flutter/widgets.dart';

import '../../data/db/records.dart';
import '../../domain/manga.dart';
import 'global_search_model.dart';
import 'search_logic.dart';
import '../../l10n/l10n.dart';

/// One result anywhere in Search (iOS `UnifiedSearchHit`).
class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.key,
    this.cover,
    this.subtitle,
    this.kind,
    this.mangaSourceId,
    this.manga,
    this.location,
    this.extra,
    this.open,
    this.inLibrary = false,
  });

  /// A title of the library.
  factory SearchHit.libraryManga(MangaRecord record) => SearchHit(
        id: 'lib-manga-${record.id ?? 0}',
        title: record.title,
        cover: record.thumbnailUrl,
        subtitle: currentL10n().browseScopeManga,
        mangaSourceId: record.source,
        manga: record.sourceManga,
        inLibrary: true,
        key: 'manga|${record.title}',
        kind: SearchSection.manga,
      );

  /// A manga a source returned.
  factory SearchHit.manga(SearchMangaItem item, int sourceId) => SearchHit(
        id: 'manga-${item.id}',
        title: item.manga.title,
        cover: item.manga.thumbnailUrl ?? item.record.thumbnailUrl,
        mangaSourceId: sourceId,
        manga: item.manga,
        inLibrary: item.favorite,
        key: 'manga|${item.manga.title}',
        kind: SearchSection.manga,
      );

  final String id;
  final String title;
  final String? cover;
  final String? subtitle;

  /// Kind and title, so the same title from two catalogs shows once.
  final String key;

  /// The title's own type, which decides whether a library hit shows in a scoped search.
  final SearchSection? kind;

  /// Set for a manga: it opens the manga details of that source.
  final int? mangaSourceId;
  final SourceManga? manga;

  /// Set for a media title: a go_router location and the `extra` to push it with.
  final String? location;
  final Object? extra;

  /// Set for a hit that opens something else (a book's sheet).
  final void Function(BuildContext context)? open;
  final bool inLibrary;
}

/// A titled row of poster hits before a search ("Popular movies").
class PopularRow {
  const PopularRow({required this.title, required this.hits, this.showAllLocation, this.showAllExtra, this.showAll});
  final String title;
  final List<SearchHit> hits;

  /// Where "Show all" goes; no link without it (or [showAll]).
  final String? showAllLocation;
  final Object? showAllExtra;

  /// "Show all" as a page to push (the add-on catalog's paged grid, iOS `.tvCatalog`); used before [showAllLocation].
  final void Function(BuildContext context)? showAll;

  bool get hasShowAll => showAll != null || showAllLocation != null;
}
