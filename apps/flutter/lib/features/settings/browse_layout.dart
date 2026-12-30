/// Modern Browse's layout per mode (iOS `BrowseLayout.swift`): section order and visibility, cover size, card style, the
/// hero and pinned media sources. Stored as JSON under `pref_browse_layout_<mode>`; unknown keys and values fall back
/// to the defaults so older and newer builds can read each other's layouts. Ids line up with Android's
/// (`docs/browse-modern.md`). Settings > Browse > Customize Browse edits it; Modern Browse reads
/// [browseLayoutProvider].
library;

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show IconData, CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../sources/media/media_providers.dart';
import '../browse/browse_prefs.dart';
import '../browse/media_browse_sources.dart' show mediaSourceServes, onDeviceAnimeSourcesProvider;
import '../browse/source_sections.dart' show languageName;
import '../sources/source_widgets.dart' show SourceIconData, sourceIconsProvider;
import '../library/library_modes.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import '../../domain/sources/source_rows.dart';
import '../sources/source_group_rows.dart';
import '../../l10n/l10n.dart';

/// Which Browse the user picked: Traditional is the source list (manga) and the Discover | Sources segment (media),
/// Modern the editorial page of shelves.
enum BrowseStyle {
  traditional,
  modern;

  String titleIn(L10n l10n) => switch (this) {
    traditional => l10n.settingsBrowseTraditional,
    modern => l10n.settingsBrowseModern,
  };

  String summaryIn(L10n l10n) => switch (this) {
    traditional => l10n.settingsBrowseTraditionalSummary,
    modern => l10n.settingsBrowseModernSummary,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// [summaryIn] in the device's language.
  String get summary => summaryIn(currentL10n());

  static BrowseStyle fromRaw(String? raw) => values.firstWhere((s) => s.name == raw, orElse: () => traditional);
}

/// How big the covers on Modern's shelves are.
enum BrowseCoverSize {
  compact(96, 220),
  regular(118, 264),
  large(148, 312);

  const BrowseCoverSize(this.posterWidth, this.wideWidth);

  String titleIn(L10n l10n) => switch (this) {
    compact => l10n.settingsBrowseCoverCompact,
    regular => l10n.settingsBrowseCoverRegular,
    large => l10n.settingsBrowseCoverLarge,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// Width of a 2:3 cover on a shelf.
  final double posterWidth;

  /// Width of a wide (16:10) card.
  final double wideWidth;

  static BrowseCoverSize? byName(Object? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

/// What a shelf item looks like: the cover alone, with its title under it, or a wide card.
enum BrowseCardStyle {
  cover('cover'),
  coverTitle('cover_title'),
  wide('wide');

  const BrowseCardStyle(this.rawValue);
  final String rawValue;

  String titleIn(L10n l10n) => switch (this) {
    cover => l10n.settingsBrowseCardCover,
    coverTitle => l10n.settingsBrowseCardCoverTitle,
    wide => l10n.settingsBrowseCardWide,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  static BrowseCardStyle? byRaw(Object? raw) {
    for (final s in values) {
      if (s.rawValue == raw) return s;
    }
    return null;
  }
}

/// Section ids of Modern Browse. Fixed sections are listed here; every mode adds its own shelves (a source's
/// `source:<id>`, an add-on catalog's id) at the [shelves] slot.
abstract final class BrowseSection {
  /// The search field: always first, not a section the user moves or hides.
  static const search = 'search';
  static const schedule = 'schedule';
  static const continueReading = 'continue';
  static const pinnedSources = 'pinned_sources';

  /// Where the mode's dynamic shelves go when the user has not placed them.
  static const shelves = '*shelves*';
  static const allSources = 'all_sources';
  static const sourcePrefix = 'source:';

  static String sourceShelf(int sourceId) => '$sourcePrefix$sourceId';

  static int? sourceId(String id) => id.startsWith(sourcePrefix) ? int.tryParse(id.substring(sourcePrefix.length)) : null;

  /// The mode's sections under the search field and the hero, top to bottom by default.
  static List<String> defaultOrder(LibraryMode mode) => switch (mode) {
    LibraryMode.manga => [continueReading, pinnedSources, shelves, allSources],
    LibraryMode.anime => [
      continueReading, pinnedSources, 'trending', schedule, 'season', 'because', 'popular', 'top_rated', //
      'genres', shelves, allSources,
    ],
    LibraryMode.moviesTV => [continueReading, pinnedSources, 'recommended', shelves, 'genres', allSources],
    // iOS: Books has no shelves slot; its catalog holds only the fixed sections.
    LibraryMode.novels => [continueReading, pinnedSources, allSources],
  };

  /// Ids older layouts stored that mean something else now.
  static const renamed = {'airing_today': schedule};

  /// The fixed section ids of a mode (no placeholder).
  static List<String> fixed(LibraryMode mode) => [for (final id in defaultOrder(mode)) if (id != shelves) id];

  /// The glyph drawn where the SF Symbol in [symbols] can't be (Android, tests).
  static const icons = <String, IconData>{
    schedule: CupertinoIcons.calendar,
    continueReading: CupertinoIcons.arrow_counterclockwise_circle,
    pinnedSources: CupertinoIcons.pin,
    allSources: CupertinoIcons.square_grid_2x2,
    'trending': CupertinoIcons.flame,
    'season': CupertinoIcons.leaf_arrow_circlepath,
    'because': CupertinoIcons.sparkles,
    'popular': CupertinoIcons.star,
    'top_rated': CupertinoIcons.rosette,
    'genres': CupertinoIcons.tag,
    'recommended': CupertinoIcons.hand_thumbsup,
  };

  static IconData icon(String id) => icons[id] ?? CupertinoIcons.rectangle_stack;

  /// iOS `CustomizeBrowseSheet.systemImages`.
  static const symbols = <String, String>{
    schedule: 'calendar',
    continueReading: 'clock.arrow.circlepath',
    pinnedSources: 'pin',
    allSources: 'square.grid.2x2',
    'trending': 'flame',
    'season': 'leaf',
    'because': 'sparkles',
    'popular': 'star',
    'top_rated': 'trophy',
    'genres': 'tag',
    'recommended': 'hand.thumbsup',
  };

  static String symbol(String id) => symbols[id] ?? 'rectangle.stack';

  /// A fixed section's title in [l10n]'s language ([currentL10n] by default); other ids as they are.
  static String title(String id, LibraryMode mode, [L10n? l10n]) {
    final s = l10n ?? currentL10n();
    return switch (id) {
      // iOS: "Continue watching" in every mode but manga, Books included.
      continueReading => mode == LibraryMode.manga ? s.settingsBrowseShelfContinueReading : s.settingsBrowseShelfContinueWatching,
      pinnedSources => mode == LibraryMode.moviesTV ? s.settingsBrowseShelfYourAddons : s.settingsBrowseShelfPinnedSources,
      allSources => mode == LibraryMode.moviesTV ? s.settingsBrowseShelfAllAddons : s.settingsBrowseShelfAllSources,
      schedule => s.settingsBrowseShelfSchedule,
      'trending' => s.settingsBrowseShelfTrending,
      'season' => s.settingsBrowseShelfThisSeason,
      'because' => s.settingsBrowseShelfBecauseYouWatched,
      'popular' => s.settingsBrowseShelfPopular,
      'top_rated' => s.settingsBrowseShelfTopRated,
      'genres' => s.settingsBrowseShelfGenres,
      // iOS TVDiscoverModel.fixedTitles.
      'recommended' => s.settingsBrowseShelfRecommended,
      _ => id,
    };
  }
}

/// One mode's Modern Browse settings.
class BrowseLayout {
  const BrowseLayout({
    this.order = const [],
    this.visibility = const {},
    this.coverSize = BrowseCoverSize.regular,
    this.cardStyle = BrowseCardStyle.coverTitle,
    this.showsHero = true,
    this.latestShelves = const {},
    this.pinned = const [],
  });

  /// Section ids in the user's order; empty means the default order. Ids that no longer exist are ignored.
  final List<String> order;

  /// Sections the user switched on or off; a section without an entry uses its default.
  final Map<String, bool> visibility;
  final BrowseCoverSize coverSize;
  final BrowseCardStyle cardStyle;

  /// The featured carousel at the top.
  final bool showsHero;

  /// Source shelves that show Latest instead of Popular (manga).
  final Set<String> latestShelves;

  /// Pinned sources of a media mode, as ids, in pin order (manga keeps using Browse's own pins).
  final List<String> pinned;

  static const defaultLayout = BrowseLayout();

  BrowseLayout copyWith({
    List<String>? order,
    Map<String, bool>? visibility,
    BrowseCoverSize? coverSize,
    BrowseCardStyle? cardStyle,
    bool? showsHero,
    Set<String>? latestShelves,
    List<String>? pinned,
  }) => BrowseLayout(
    order: order ?? this.order,
    visibility: visibility ?? this.visibility,
    coverSize: coverSize ?? this.coverSize,
    cardStyle: cardStyle ?? this.cardStyle,
    showsHero: showsHero ?? this.showsHero,
    latestShelves: latestShelves ?? this.latestShelves,
    pinned: pinned ?? this.pinned,
  );

  Map<String, Object?> toJson() => {
    'order': order,
    'visibility': visibility,
    'cover_size': coverSize.name,
    'card_style': cardStyle.rawValue,
    'hero': showsHero,
    'latest_shelves': latestShelves.toList()..sort(),
    'pinned': pinned,
  };

  factory BrowseLayout.fromJson(Map<String, Object?> json) {
    List<String> strings(Object? v) => v is List ? [for (final e in v) if (e is String) e] : const [];
    final vis = json['visibility'];
    return BrowseLayout(
      order: strings(json['order']),
      visibility: vis is Map ? {for (final e in vis.entries) if (e.key is String && e.value is bool) e.key as String: e.value as bool} : const {},
      coverSize: BrowseCoverSize.byName(json['cover_size']) ?? BrowseCoverSize.regular,
      cardStyle: BrowseCardStyle.byRaw(json['card_style']) ?? BrowseCardStyle.coverTitle,
      showsHero: json['hero'] is bool ? json['hero']! as bool : true,
      latestShelves: strings(json['latest_shelves']).toSet(),
      pinned: strings(json['pinned']),
    );
  }

  static bool _eq<T>(Iterable<T> a, Iterable<T> b) {
    final x = a.toList();
    final y = b.toList();
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is BrowseLayout &&
      _eq(other.order, order) &&
      _eq(other.pinned, pinned) &&
      other.coverSize == coverSize &&
      other.cardStyle == cardStyle &&
      other.showsHero == showsHero &&
      other.latestShelves.length == latestShelves.length &&
      other.latestShelves.containsAll(latestShelves) &&
      other.visibility.length == visibility.length &&
      visibility.entries.every((e) => other.visibility[e.key] == e.value);

  @override
  int get hashCode => Object.hash(Object.hashAll(order), Object.hashAll(pinned), coverSize, cardStyle, showsHero);
}

/// The pure rules behind Modern Browse's sections.
abstract final class BrowseLayoutLogic {
  /// Every available section in the user's order. Sections the user never placed (a new source, a section added in an
  /// update) go right after their closest predecessor in the default order: dynamic shelves at the `shelves` slot, in
  /// the order given. Stored ids that aren't available drop out.
  static List<String> ordered({required List<String> stored, required List<String> available, required List<String> defaults}) {
    final result = <String>[];
    for (final id in stored) {
      if (available.contains(id) && !result.contains(id)) result.add(id);
    }
    final slot = (defaults.contains(BrowseSection.shelves) ? defaults.indexOf(BrowseSection.shelves) : defaults.length).toDouble();
    double rank(String id) {
      final index = defaults.indexOf(id);
      if (index >= 0) return index.toDouble();
      // Dynamic ids sit at the shelves slot, after each other in [available] order.
      final position = available.indexOf(id).clamp(0, available.length).toDouble();
      return slot + position / (available.isEmpty ? 2 : available.length + 1);
    }

    for (final id in available) {
      if (result.contains(id)) continue;
      final own = rank(id);
      // Right after its closest predecessor in the default order, wherever the user moved that one.
      int? previous;
      for (var i = 0; i < result.length; i++) {
        if (rank(result[i]) < own && (previous == null || rank(result[previous]) < rank(result[i]))) previous = i;
      }
      result.insert(previous == null ? 0 : previous + 1, id);
    }
    return result;
  }

  /// Whether a section shows: the user's choice, else its default.
  static bool isVisible(String id, BrowseLayout layout, bool Function(String) defaultVisible) =>
      layout.visibility[id] ?? defaultVisible(id);

  /// What the page shows, top to bottom.
  static List<String> visible({
    required BrowseLayout layout,
    required List<String> available,
    required List<String> defaults,
    required bool Function(String) defaultVisible,
  }) => [
    for (final id in ordered(stored: layout.order, available: available, defaults: defaults))
      if (isVisible(id, layout, defaultVisible)) id,
  ];

  /// Manga sources that get a shelf until the user picks: pinned ones, then the last used, at most three; with
  /// neither, the first two.
  static List<int> defaultMangaShelves({required List<int> sources, required Set<String> pinned, required int lastUsed}) {
    final picked = [for (final s in sources) if (pinned.contains('$s')) s];
    if (sources.contains(lastUsed) && !picked.contains(lastUsed)) picked.add(lastUsed);
    if (picked.isEmpty) picked.addAll(sources.take(2));
    return picked.take(3).toList();
  }

  /// The order after a drag in Customize: [ids] is the list as shown, which becomes the stored order.
  ///
  /// As iOS `move(fromOffsets:toOffset:)`: [to] counts before the removal, so moving the first of three to 2 puts
  /// it second. Callers of `ReorderableList.onReorderItem` (whose index counts after the removal) pass
  /// `to > from ? to + 1 : to`.
  static List<String> move(List<String> ids, int from, int to) {
    final result = [...ids];
    final item = result.removeAt(from);
    result.insert(to > from ? to - 1 : to, item);
    return result;
  }

  /// Drops ids that no longer exist from a stored layout, so the stored JSON doesn't grow forever.
  static BrowseLayout pruned(BrowseLayout layout, Set<String> known) => layout.copyWith(
    order: [for (final id in layout.order) if (known.contains(id)) id],
    visibility: {for (final e in layout.visibility.entries) if (known.contains(e.key)) e.key: e.value},
    latestShelves: layout.latestShelves.where(known.contains).toSet(),
    pinned: [for (final id in layout.pinned) if (known.contains(id)) id],
  );

  /// A stored layout in today's terms: the search field is no longer a section, and renamed ids take their new names.
  static BrowseLayout migrated(BrowseLayout layout) {
    String rename(String id) => BrowseSection.renamed[id] ?? id;
    final order = <String>[];
    for (final id in layout.order.map(rename)) {
      if (id != BrowseSection.search && !order.contains(id)) order.add(id);
    }
    return layout.copyWith(
      order: order,
      visibility: {for (final e in layout.visibility.entries) if (e.key != BrowseSection.search) rename(e.key): e.value},
    );
  }

  /// Pins or unpins a media source, keeping pin order.
  static List<String> togglePin(String id, List<String> pinned) =>
      pinned.contains(id) ? [for (final p in pinned) if (p != id) p] : [...pinned, id];
}

abstract final class BrowseLayoutKeys {
  static final _keys = {
    for (final m in LibraryMode.values) m: StringKey('pref_browse_layout_${m.rawValue}', SettingKind.string, '', synced: false),
  };

  static StringKey layout(LibraryMode mode) => _keys[mode]!;
}

BrowseLayout decodeBrowseLayout(String json) {
  if (json.isEmpty) return BrowseLayout.defaultLayout;
  try {
    final value = jsonDecode(json);
    if (value is Map) return BrowseLayoutLogic.migrated(BrowseLayout.fromJson(value.cast<String, Object?>()));
  } on FormatException {
    // Falls back to the default layout.
  }
  return BrowseLayout.defaultLayout;
}

/// The layout of [mode]; follows the settings store.
final browseLayoutProvider = Provider.family<BrowseLayout, LibraryMode>(
  (ref, mode) => decodeBrowseLayout(ref.watch(stringSettingProvider(BrowseLayoutKeys.layout(mode)))),
);

/// Writes to the layouts and the style.
class BrowseLayoutActions {
  BrowseLayoutActions(this.ref);
  final Ref ref;

  Future<void> update(LibraryMode mode, BrowseLayout Function(BrowseLayout) change) {
    final current = ref.read(browseLayoutProvider(mode));
    final next = change(current);
    if (next == current) return Future.value();
    return ref.read(stringSettingProvider(BrowseLayoutKeys.layout(mode)).notifier).set(jsonEncode(next.toJson()));
  }

  /// Back to the default sections and look for one mode.
  Future<void> reset(LibraryMode mode) =>
      ref.read(stringSettingProvider(BrowseLayoutKeys.layout(mode)).notifier).set('');

  /// iOS `BrowseStyleStore.style.didSet`: picking Modern, from anywhere, answers the "Try the new Browse" hint for good.
  Future<void> setStyle(BrowseStyle style) async {
    await ref.read(stringSettingProvider(AppSettingKeys.browseStyle).notifier).set(style.name);
    if (style == BrowseStyle.modern) await ref.read(boolPrefProvider(BrowseHintKeys.dismissed).notifier).set(true);
  }
}

final browseLayoutActionsProvider = Provider((ref) => BrowseLayoutActions(ref));

/// The Browse style the user picked.
final browseStyleProvider = Provider<BrowseStyle>(
  (ref) => BrowseStyle.fromRaw(ref.watch(stringSettingProvider(AppSettingKeys.browseStyle))),
);

// MARK: Catalog

/// A source that can be a shelf or pinned.
class BrowseSourceInfo {
  const BrowseSourceInfo({required this.id, required this.name, this.iconUrl, this.subtitle, this.lang});
  final String id;
  final String name;
  final String? iconUrl;

  /// The line under the name on Modern's tiles (iOS `ModernMediaSources.tile`): "English · External" for an anime
  /// source, what an add-on serves, "Off" or "Needs setting up again".
  final String? subtitle;

  /// The language code, for the all-sources grid's language chips; null for add-ons.
  final String? lang;
}

/// What Customize lists for a mode: every section id with its title and icon, and which ones are on until the user
/// decides.
class BrowseSectionEntry {
  const BrowseSectionEntry({
    required this.id,
    required this.title,
    required this.icon,
    this.symbol,
    this.iconUrl,
    this.iconData,
    this.isShelf = false,
  });
  final String id;
  final String title;
  final IconData icon;

  /// A manga shelf's source icon (iOS `iconURL`), a JS extension's icon file included.
  final SourceIconData? iconData;

  /// The SF Symbol iOS draws for the section; [icon] where it can't be drawn.
  final String? symbol;
  final String? iconUrl;
  final bool isShelf;
}

class BrowseSectionCatalog {
  const BrowseSectionCatalog({required this.mode, required this.entries, required this.defaultVisible});
  final LibraryMode mode;
  final List<BrowseSectionEntry> entries;
  final bool Function(String id) defaultVisible;

  List<String> get available => [for (final e in entries) e.id];

  BrowseSectionEntry? entry(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }
}

/// Extra sections a mode contributes besides the fixed ones and its sources: Movies & TV lists the add-on catalogs
/// here (the Stremio feature overrides it). Books has none (iOS: its fixed sections only).
final browseExtraEntriesProvider = Provider.family<List<BrowseSectionEntry>, LibraryMode>((ref, mode) => const []);

/// The sources of a media mode that can be pinned: installed anime sources by default; Movies & TV's add-ons come
/// from the Stremio feature by overriding this.
final browseMediaPinSourcesProvider = Provider.family<List<BrowseSourceInfo>, LibraryMode>((ref, mode) {
  if (mode != LibraryMode.anime) return const [];
  return [
    for (final s in ref.watch(browseAnimeSourcesProvider))
      BrowseSourceInfo(
        id: '${s.id}',
        name: s.name,
        iconUrl: s.iconUrl,
        // iOS: the language, then "External" for a source that isn't ours.
        subtitle: [languageName(s.lang), if (!s.isVerified) currentL10n().settingsBrowseExternalSource].join(' · '),
        lang: s.lang,
      ),
  ];
});

/// An anime source as Modern Browse and Customize list it (iOS `MediaHub.SourceSummary`).
typedef BrowseAnimeSource = ({int id, String name, String lang, String? iconUrl, bool isVerified});

/// iOS `app.media.sources(for: .anime)`: the installed media sources that serve anime and the Aniyomi extensions'
/// sources on this device (`MediaHub.installed` takes `localExtensions.animeSources()`, verified), sorted by name.
final browseAnimeSourcesProvider = Provider<List<BrowseAnimeSource>>((ref) {
  return [
    for (final row in ref.watch(animeSourceRowsProvider))
      (id: row.openId, name: row.name, lang: row.open.lang, iconUrl: row.open.iconUrl, isVerified: row.open.isVerified),
  ];
});

/// One row per anime source, whatever its languages.
final animeSourceRowsProvider = Provider<List<SourceGroupRow<BrowseAnimeSource>>>((ref) {
  return watchSourceRows<BrowseAnimeSource>(
    ref.watch,
    ref.watch(_animeSourcesProvider),
    idOf: (s) => s.id,
    nameOf: (s) => s.name,
    langOf: (s) => s.lang,
  );
});

final _animeSourcesProvider = Provider<List<BrowseAnimeSource>>((ref) {
  final installed = ref.watch(installedMediaSourcesProvider).value ?? const [];
  final onDevice = ref.watch(onDeviceAnimeSourcesProvider);
  final local = {for (final s in onDevice) s.id};
  return <BrowseAnimeSource>[
    for (final s in installed)
      if (mediaSourceServes(s.entry.types, LibraryMode.anime) && !local.contains(s.id))
        (id: s.id, name: s.entry.name, lang: s.entry.lang, iconUrl: s.entry.iconUrl?.toString(), isVerified: s.isVerified),
    for (final s in onDevice)
      (id: s.id, name: s.name, lang: s.lang, iconUrl: s.iconUrl, isVerified: true),
  ];
});

final browseCatalogProvider = Provider.family<BrowseSectionCatalog, LibraryMode>((ref, mode) {
  final fixed = [
    for (final id in BrowseSection.fixed(mode))
      BrowseSectionEntry(
        id: id,
        title: BrowseSection.title(id, mode),
        icon: BrowseSection.icon(id),
        symbol: BrowseSection.symbol(id),
      ),
  ];
  switch (mode) {
    case LibraryMode.manga:
      final layout = ref.watch(browseLayoutProvider(mode));
      // iOS `app.sources` (no local source) that aren't hidden, in your languages: one per source, A to Z.
      final rows = ref.watch(mangaSourceRowsProvider);
      final pinned = ref.watch(pinnedSourcesProvider);
      final lastUsed = ref.watch(lastUsedSourceProvider);
      final auto = {
        for (final id in BrowseLayoutLogic.defaultMangaShelves(
          sources: [for (final row in rows) shelfAnchor(row, layout)],
          pinned: {for (final row in rows) if (row.isPinned(pinned)) '${shelfAnchor(row, layout)}'},
          lastUsed: rows.where((r) => r.contains(lastUsed)).map((r) => shelfAnchor(r, layout)).firstOrNull ?? lastUsed,
        ))
          BrowseSection.sourceShelf(id),
      };
      // iOS: each manga shelf entry carries its source's icon.
      final icons = ref.watch(sourceIconsProvider);
      return BrowseSectionCatalog(
        mode: mode,
        entries: [
          ...fixed,
          for (final row in rows)
            BrowseSectionEntry(
              id: BrowseSection.sourceShelf(shelfAnchor(row, layout)),
              title: row.name,
              icon: CupertinoIcons.rectangle_stack,
              iconUrl: icons[row.openId]?.url,
              iconData: icons[row.openId],
              isShelf: true,
            ),
        ],
        defaultVisible: (id) => BrowseSection.sourceId(id) == null || auto.contains(id),
      );
    case LibraryMode.anime:
      final layout = ref.watch(browseLayoutProvider(mode));
      final rows = [...ref.watch(animeSourceRowsProvider)];
      return BrowseSectionCatalog(
        mode: mode,
        entries: [
          ...fixed,
          // iOS `app.media.sources(for: .anime)`: the sources that serve anime, those on this device too.
          for (final row in rows)
            BrowseSectionEntry(
              id: BrowseSection.sourceShelf(shelfAnchor(row, layout)),
              title: currentL10n().settingsBrowseLatestOn(row.name),
              icon: CupertinoIcons.rectangle_stack,
              iconUrl: row.open.iconUrl,
              isShelf: true,
            ),
        ],
        defaultVisible: (_) => true,
      );
    case LibraryMode.moviesTV:
      return BrowseSectionCatalog(
        mode: mode,
        entries: [...fixed, ...ref.watch(browseExtraEntriesProvider(mode))],
        defaultVisible: (_) => true,
      );
    case LibraryMode.novels:
      return BrowseSectionCatalog(
        mode: mode,
        entries: [...fixed, ...ref.watch(browseExtraEntriesProvider(mode))],
        defaultVisible: (_) => true,
      );
  }
});
