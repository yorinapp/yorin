/// What the other features put in the Browse tab for their mode. Manga's Browse is this folder's; Anime, Movies & TV
/// and Books register a [BrowseModeContent] in [browseModeContentProvider] with their Discover page and their source
/// list, and Browse lays the Discover | Sources control and the options around them (iOS `BrowseScreen`).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/library_modes.dart';
import '../settings/browse_layout.dart' show BrowseSectionEntry;
import 'modern_shelves.dart' show ModernHeroFeed;

class BrowseModeContent {
  const BrowseModeContent({
    this.discover,
    this.sources,
    this.modernSection,
    this.openSource,
    this.modernHero,
    this.modernRefresh,
    this.modernWrap,
  });

  /// Modern Browse's featured carousel (iOS `ModernMediaPage.heroState`): trending anime, top rated movies, popular
  /// novels. [context] sits inside [modernWrap], so the entries' actions can read what it provides.
  final ModernHeroFeed Function(BuildContext context, WidgetRef ref)? modernHero;

  /// Pull to refresh on Modern Browse: reloads the mode's sections (iOS `ModernMediaPage.refresh`).
  final Future<void> Function(WidgetRef ref)? modernRefresh;

  /// Wraps the Modern page (Anime: the catalog opener its titles use).
  final Widget Function(Widget child)? modernWrap;

  /// The mode's Discover page (anime catalog, Movies & TV, Books). Null when it has none.
  final WidgetBuilder? discover;

  /// The mode's installed sources, servers and add-ons list.
  final WidgetBuilder? sources;

  /// Modern Browse: the body of a section of this mode (`trending`, `season`, a Stremio add-on catalog's id, ...), or
  /// null when it has none. [entry] is the section's entry in Customize when it is one the mode listed (add-on
  /// catalogs). A mode without this shows Discover | Sources under the pinned strip instead.
  final Widget? Function(BuildContext context, String id, BrowseSectionEntry? entry)? modernSection;

  /// Opens a source or add-on of the pinned strip and the all-sources grid by its id; anime's default opens the
  /// media source's page.
  final void Function(BuildContext context, String id)? openSource;

  /// This content with its Sources list replaced by [sources]; everything else (Discover, Modern's sections, hero,
  /// pull to refresh and wrapper) is kept, as iOS `ModernTVBrowseView` still hands them to `ModernMediaPage`.
  BrowseModeContent withSources(WidgetBuilder sources) => BrowseModeContent(
    discover: discover,
    sources: sources,
    modernSection: modernSection,
    openSource: openSource,
    modernHero: modernHero,
    modernRefresh: modernRefresh,
    modernWrap: modernWrap,
  );
}

final browseModeContentProvider = Provider<Map<LibraryMode, BrowseModeContent>>((ref) => const {});

/// What the search field over a mode's sources holds (iOS `BrowseSourcesView.query`). The mode's source sections
/// list only the sources and add-ons whose name contains it (case-insensitive; [browseSourcesMatch]).
class BrowseSourcesQuery extends Notifier<String> {
  @override
  String build() => '';

  void set(String value) => state = value;
}

final browseSourcesQueryProvider = NotifierProvider<BrowseSourcesQuery, String>(BrowseSourcesQuery.new);

/// iOS `BrowseSourcesView.matches`: an empty query matches everything.
bool browseSourcesMatch(String query, String name) {
  final text = query.trim().toLowerCase();
  return text.isEmpty || name.toLowerCase().contains(text);
}
