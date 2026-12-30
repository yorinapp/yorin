/// The localized names of Search's scopes and result rows. `SearchScope.title` and `SearchSection.title`
/// (search_logic.dart, which has no Flutter imports) stay the English names; widgets show these.
library;

import '../../l10n/l10n.dart';
import 'search_logic.dart';

extension SearchScopeLabel on SearchScope {
  /// The scope capsule's text (iOS `SearchScope.title`).
  String label(L10n l10n) => switch (this) {
        SearchScope.all => l10n.browseScopeAll,
        SearchScope.manga => l10n.browseScopeManga,
        SearchScope.anime => l10n.browseScopeAnime,
        SearchScope.moviesTV => l10n.browseScopeMoviesTV,
        SearchScope.novels => l10n.browseScopeBooks,
      };
}

extension SearchSectionLabel on SearchSection {
  /// The result row's header (iOS `UnifiedSearch.Section.title`).
  String label(L10n l10n) => switch (this) {
        SearchSection.library => l10n.browseInYourLibrary,
        SearchSection.movies => l10n.browseSectionMovies,
        SearchSection.shows => l10n.browseSectionTVShows,
        SearchSection.anime => l10n.browseScopeAnime,
        SearchSection.manga => l10n.browseScopeManga,
        SearchSection.books => l10n.browseBooks,
      };
}
