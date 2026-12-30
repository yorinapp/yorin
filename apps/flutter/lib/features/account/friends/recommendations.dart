/// The "For you" list (iOS `RecommendationList.swift`) and the bridge to the rest of the app for opening and adding
/// a recommended title (`RecommendedTitleOpener`, `RecommendationLibrary`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/account_models.dart';
import '../../../l10n/l10n.dart';
import '../../search/global_search_screen.dart' show openGlobalSearch;

/// The type filters of Settings › Friends › For you.
enum RecommendationFilter {
  all,
  anime,
  manga,
  moviesTV,
  books;

  String get title => switch (this) {
        all => currentL10n().accountFilterAll,
        anime => currentL10n().accountFilterAnime,
        manga => currentL10n().accountFilterManga,
        moviesTV => currentL10n().accountFilterMoviesTv,
        books => currentL10n().accountFilterBooks,
      };

  /// The type a recommendation falls under (never [all]).
  static RecommendationFilter typeOf(AccountRecommendation recommendation) => switch (recommendation.kind) {
    'anime' => anime,
    'movie' || 'tv' => moviesTV,
    'book' || 'novel' => books,
    _ => manga,
  };
}

/// The "For you" list as the screen shows it: counts per filter, then "New" (unseen) and "Earlier", each newest
/// first. Pure, so grouping, sorting, filtering and counts are tested without a screen.
class RecommendationList {
  factory RecommendationList(
    List<AccountRecommendation> inbox, {
    RecommendationFilter filter = RecommendationFilter.all,
    Set<String> dismissed = const {},
  }) {
    final kept = inbox.where((r) => !dismissed.contains(r.id)).toList();
    final counts = <RecommendationFilter, int>{RecommendationFilter.all: kept.length};
    for (final r in kept) {
      final type = RecommendationFilter.typeOf(r);
      counts[type] = (counts[type] ?? 0) + 1;
    }
    final shown = kept
        .where((r) => filter == RecommendationFilter.all || RecommendationFilter.typeOf(r) == filter)
        .toList()
      ..sort(_newer);
    return RecommendationList._(
      counts,
      shown.where((r) => !r.seen).toList(),
      shown.where((r) => r.seen).toList(),
    );
  }

  RecommendationList._(this.counts, this.fresh, this.earlier);

  final Map<RecommendationFilter, int> counts;

  /// Unseen ("New").
  final List<AccountRecommendation> fresh;
  final List<AccountRecommendation> earlier;

  /// The chips to show: "All", then every type that has something.
  List<RecommendationFilter> get filters =>
      RecommendationFilter.values.where((f) => f == RecommendationFilter.all || (counts[f] ?? 0) > 0).toList();

  bool get isEmpty => fresh.isEmpty && earlier.isEmpty;

  /// Newest first; the id breaks ties so the order is stable.
  static int _newer(AccountRecommendation a, AccountRecommendation b) {
    final x = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final y = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return x == y ? a.id.compareTo(b.id) : y.compareTo(x);
  }
}

/// Where a recommendation stands against the library.
enum RecommendationStatus {
  inLibrary,

  /// Resolves to a title in an installed source: Add puts it in the library.
  addable,

  /// No source match: Add opens the title, as a tap does.
  needsOpen,
}

/// Opening and adding a recommended title, by the contract's open rule (`contracts/fixtures/sync/README.md`,
/// "Opening a recommended title"): its own source when that is installed, else by external id or title (AniList for
/// anime, Cinemeta for movies and TV, the search screen for manga). The pages it opens belong to other features, so
/// the integrator overrides [recommendationBridgeProvider] with one that pushes them.
abstract interface class RecommendationBridge {
  /// Opens the title's page.
  Future<void> open(BuildContext context, SharedTitle item, {String? kind});

  /// In library, addable, or needs opening; null while unknown.
  Future<RecommendationStatus?> status(SharedTitle item, {String? kind});

  /// Adds the title to the default category without opening it; true when it is in the library afterwards.
  Future<bool> add(SharedTitle item, {String? kind});
}

/// Default: a global search for the title, pushed in this tab (iOS `RecommendedTitleOpener`'s last fallback,
/// `.globalSearch(query: item.title)`), and no library marks.
class SearchRecommendationBridge implements RecommendationBridge {
  const SearchRecommendationBridge();

  @override
  Future<void> open(BuildContext context, SharedTitle item, {String? kind}) async => openGlobalSearch(context, item.title);

  @override
  Future<RecommendationStatus?> status(SharedTitle item, {String? kind}) async => null;

  @override
  Future<bool> add(SharedTitle item, {String? kind}) async => false;
}

final recommendationBridgeProvider = Provider<RecommendationBridge>((ref) => const SearchRecommendationBridge());
