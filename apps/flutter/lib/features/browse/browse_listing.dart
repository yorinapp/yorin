/// A source's listing (iOS `BrowseSourceModel`): popular, latest or search results, loaded a page at a time as the
/// grid scrolls.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import '../sources/source_health.dart';
import '../../l10n/l10n.dart';

enum ListingKind {
  popular,
  latest,
  search,

  /// One of an Aidoku source's own listings (iOS `BrowseSourceModel.Listing.listing(id)`).
  listing,
}

class Listing {
  const Listing.popular() : kind = ListingKind.popular, query = '', filters = null, listingId = null, listingName = null;
  const Listing.latest() : kind = ListingKind.latest, query = '', filters = null, listingId = null, listingName = null;
  const Listing.search(this.query, {this.filters}) : kind = ListingKind.search, listingId = null, listingName = null;

  /// The source's own listing [listingId], shown as [listingName] in the title.
  const Listing.source(String this.listingId, String this.listingName)
      : kind = ListingKind.listing,
        query = '',
        filters = null;

  /// From the route's `listing` and `q` query parameters.
  factory Listing.fromQuery(Map<String, String> params) {
    final query = params['q'] ?? '';
    if (query.isNotEmpty) return Listing.search(query);
    return params['listing'] == 'latest' ? const Listing.latest() : const Listing.popular();
  }

  final ListingKind kind;
  final String query;

  /// The edited filters of a filtered search (the source's own JSON); null for a plain one.
  final List<Object?>? filters;

  /// The source's own listing ([ListingKind.listing]) and its name.
  final String? listingId;
  final String? listingName;

  String get title => switch (kind) {
        ListingKind.popular => currentL10n().browseListingPopular,
        ListingKind.latest => currentL10n().browseLatest,
        ListingKind.search => query.isEmpty ? currentL10n().browseListingFiltered : query,
        ListingKind.listing => listingName ?? '',
      };

  @override
  bool operator ==(Object other) => other is Listing &&
      other.kind == kind &&
      other.query == query &&
      other.listingId == listingId &&
      identical(other.filters, filters);

  @override
  int get hashCode => Object.hash(kind, query, listingId, filters == null ? 0 : identityHashCode(filters));
}

class BrowseListingState {
  const BrowseListingState({
    this.listing = const Listing.popular(),
    this.items = const [],
    this.nextPage = 1,
    this.hasNextPage = true,
    this.loading = false,
    this.error,
  });

  final Listing listing;
  final List<SourceManga> items;
  final int nextPage;
  final bool hasNextPage;
  final bool loading;
  final Object? error;

  /// Nothing more to load and nothing found.
  bool get isEmptyResult => items.isEmpty && !hasNextPage && !loading && error == null;

  BrowseListingState copyWith({
    List<SourceManga>? items,
    int? nextPage,
    bool? hasNextPage,
    bool? loading,
    Object? error,
    bool clearError = false,
  }) =>
      BrowseListingState(
        listing: listing,
        items: items ?? this.items,
        nextPage: nextPage ?? this.nextPage,
        hasNextPage: hasNextPage ?? this.hasNextPage,
        loading: loading ?? this.loading,
        error: clearError ? null : error ?? this.error,
      );
}

class BrowseListingNotifier extends Notifier<BrowseListingState> {
  BrowseListingNotifier(this.sourceId);

  final int sourceId;

  /// Bumped by every [show], so a page that arrives for an older listing is dropped.
  int _generation = 0;

  @override
  BrowseListingState build() => const BrowseListingState();

  MangaSource? get _source => ref.read(sourceByIdProvider(sourceId));

  /// Switches to [listing] and loads its first page.
  Future<void> show(Listing listing) {
    _generation++;
    state = BrowseListingState(listing: listing);
    return loadNextPage();
  }

  Future<void> reload() => show(state.listing);

  /// Loads the next page unless one is loading, the end was reached, or the last one failed (Retry calls [reload]).
  Future<void> loadNextPage() async {
    final source = _source;
    if (state.loading || !state.hasNextPage || state.error != null) return;
    if (source == null) {
      state = state.copyWith(hasNextPage: false, error: StateError("This source's extension is not installed."));
      return;
    }
    final generation = _generation;
    final listing = state.listing;
    final page = state.nextPage;
    state = state.copyWith(loading: true);
    try {
      final result = await switch (listing.kind) {
        ListingKind.popular => source.popular(page),
        ListingKind.latest => source.latest(page),
        ListingKind.search => switch (source) {
            final FilterableSource filterable when listing.filters != null =>
              filterable.searchWithFilters(listing.query, page, listing.filters!),
            _ => source.search(listing.query, page),
          },
        ListingKind.listing => switch (source) {
            final ListingsSource listings => listings.listing(listing.listingId!, page),
            _ => throw UnsupportedError('Listings'),
          },
      };
      if (!ref.mounted || generation != _generation) return;
      ref.read(sourceHealthProvider.notifier).record(source.id, SourceOperation.browse);
      // Sources repeat titles across pages now and then; the grid shows each once.
      final seen = {for (final manga in state.items) manga.url};
      state = state.copyWith(
        items: [...state.items, ...result.mangas.where((m) => seen.add(m.url))],
        nextPage: page + 1,
        hasNextPage: result.hasNextPage && result.mangas.isNotEmpty,
        loading: false,
      );
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      ref.read(sourceHealthProvider.notifier).record(source.id, SourceOperation.browse, error: error);
      state = state.copyWith(loading: false, error: error);
    }
  }
}

final browseListingProvider =
    NotifierProvider.autoDispose.family<BrowseListingNotifier, BrowseListingState, int>(BrowseListingNotifier.new);
