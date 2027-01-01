/// How the top of a title page is laid out, per kind of page (iOS `TitlePageSettings.swift`): the button bar's style and
/// buttons, Share at the top right, the entries of the menu and the second title. Stored as JSON under
/// `title_page_<kind>` plus one shared by all kinds (`title_page_all`, `title_page_same`), all synced as on iOS.
/// The title pages read [titleLayoutProvider]; Settings > Appearance > Title pages edits it.
library;

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show IconData, CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../browse/browse_prefs.dart';
import 'settings_providers.dart';
import '../../l10n/l10n.dart';

enum TitlePageKind {
  manga,
  anime,
  movies,
  books;

  String titleIn(L10n l10n) => switch (this) {
    manga => l10n.settingsTitlePagesKindManga,
    anime => l10n.settingsTitlePagesKindAnime,
    movies => l10n.settingsTitlePagesKindMovies,
    books => l10n.settingsTitlePagesKindBooks,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());
}

/// How the button bar under the title looks.
enum TitleBarStyle {
  /// One glass capsule, the buttons side by side with hairline dividers.
  connected(5),

  /// A card per button, the label under the icon.
  tiles(4),

  /// Round buttons with the label under.
  compact(5);

  const TitleBarStyle(this.maxButtons);

  String titleIn(L10n l10n) => switch (this) {
    connected => l10n.settingsTitlePagesBarConnected,
    tiles => l10n.settingsTitlePagesBarTiles,
    compact => l10n.settingsTitlePagesBarCompact,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// How many buttons fit: the bar shows the first ones and leaves the rest out.
  final int maxButtons;

  static TitleBarStyle? byName(Object? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

/// The colour of the bar's icons and labels.
enum TitleIconColor {
  /// The theme's accent.
  theme,

  /// The text colour, for every glyph.
  white;

  String titleIn(L10n l10n) => switch (this) {
    theme => l10n.settingsTitlePagesIconTheme,
    white => l10n.settingsTitlePagesIconWhite,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  static TitleIconColor? byName(Object? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

/// The actions a button in the bar can run. Each page offers the ones that apply to it.
enum TitleAction {
  library(CupertinoIcons.heart),
  tracking(CupertinoIcons.arrow_2_circlepath),
  webView(CupertinoIcons.globe),
  share(CupertinoIcons.share),
  trailer(CupertinoIcons.play_rectangle),
  download(CupertinoIcons.arrow_down_circle),
  selectChapters(CupertinoIcons.checkmark_circle),
  edit(CupertinoIcons.pencil);

  const TitleAction(this.icon);

  /// The button's label ("WebView" is a name and stays as it is).
  String titleIn(L10n l10n) => switch (this) {
    library => l10n.settingsTitleActionLibrary,
    tracking => l10n.settingsSectionTracking,
    webView => 'WebView',
    share => l10n.settingsTitleActionShare,
    trailer => l10n.settingsTitleActionTrailer,
    download => l10n.settingsTitleActionDownload,
    selectChapters => l10n.settingsTitleActionSelect,
    edit => l10n.commonEdit,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());
  final IconData icon;

  /// The iOS `TitleAction.systemImage`.
  String get symbol => switch (this) {
        library => 'heart',
        tracking => 'arrow.triangle.2.circlepath',
        webView => 'globe',
        share => 'square.and.arrow.up',
        trailer => 'play.rectangle',
        download => 'arrow.down.circle',
        selectChapters => 'checkmark.circle',
        edit => 'pencil',
      };

  static TitleAction? byName(Object? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// The actions a kind of page can show, in the order the Add menu lists them.
  static List<TitleAction> available(TitlePageKind kind) => switch (kind) {
    TitlePageKind.manga => const [library, tracking, webView, share, download, selectChapters, edit],
    TitlePageKind.anime => const [library, tracking, webView, share, download, selectChapters],
    TitlePageKind.movies => const [library, tracking, trailer, webView, share, download, selectChapters],
    TitlePageKind.books => const [library, tracking, webView, share, download],
  };
}

/// One entry of a page's menu that can be hidden or moved. [id] also names it in the saved layout.
class TitleMenuItem {
  const TitleMenuItem(this.id, this.icon);
  final String id;
  final IconData icon;

  /// The menu item's label.
  String titleIn(L10n l10n) => switch (id) {
    'selectChapters' => l10n.settingsTitleMenuSelectChapters,
    'editCategories' => l10n.settingsTitleMenuEditCategories,
    'edit' => l10n.commonEdit,
    'sourceSettings' => l10n.settingsTitleMenuSourceSettings,
    'suggestions' => l10n.detailsSuggestions,
    'recommendations' => l10n.detailsSuggestionsRecommendations,
    'migrate' => l10n.settingsTitleMenuMigrate,
    'social' => l10n.settingsTitleMenuSuggest,
    'recommend' => l10n.settingsTitleMenuRecommend,
    'markAllRead' || 'markRead' => l10n.settingsTitleMenuMarkAllRead,
    'download' => l10n.settingsTitleActionDownload,
    'refresh' => l10n.settingsTitleMenuRefresh,
    'markWatched' => l10n.settingsTitleMenuMarkWatched,
    'tracking' => l10n.settingsSectionTracking,
    'matchAniList' => l10n.settingsTitleMenuMatchAniList,
    'share' => l10n.settingsTitleActionShare,
    'openBrowser' => l10n.settingsTitleMenuOpenBrowser,
    'webView' => l10n.settingsTitleMenuOpenWebView,
    'searchElsewhere' => l10n.settingsTitleMenuSearchElsewhere,
    'details' => l10n.settingsTitleMenuFindDetails,
    'sourceTools' => l10n.settingsTitleMenuRefreshAndKind,
    _ => id,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// The entries each kind of page has, in their default order. [social] adds the friend entry of the Friends build.
  static List<TitleMenuItem> items(TitlePageKind kind, {bool social = false}) {
    switch (kind) {
      case TitlePageKind.manga:
        return [
          const TitleMenuItem('selectChapters', CupertinoIcons.checkmark_circle),
          const TitleMenuItem('editCategories', CupertinoIcons.folder),
          const TitleMenuItem('edit', CupertinoIcons.pencil),
          const TitleMenuItem('sourceSettings', CupertinoIcons.gear),
          const TitleMenuItem('migrate', CupertinoIcons.arrow_right_arrow_left),
          const TitleMenuItem('suggestions', CupertinoIcons.square_grid_2x2),
          const TitleMenuItem('recommendations', CupertinoIcons.sparkles),
          if (social) const TitleMenuItem('social', CupertinoIcons.person_2),
          const TitleMenuItem('recommend', CupertinoIcons.paperplane),
          const TitleMenuItem('markAllRead', CupertinoIcons.eye),
          const TitleMenuItem('download', CupertinoIcons.arrow_down_circle),
        ];
      case TitlePageKind.anime:
      case TitlePageKind.movies:
        return [
          const TitleMenuItem('refresh', CupertinoIcons.refresh),
          const TitleMenuItem('markWatched', CupertinoIcons.checkmark_circle),
          const TitleMenuItem('download', CupertinoIcons.arrow_down_circle),
          const TitleMenuItem('editCategories', CupertinoIcons.folder),
          const TitleMenuItem('tracking', CupertinoIcons.arrow_2_circlepath),
          const TitleMenuItem('matchAniList', CupertinoIcons.link),
          // Anime pages only; From <source> is not on the Flutter anime page yet.
          if (kind == TitlePageKind.anime) const TitleMenuItem('recommendations', CupertinoIcons.sparkles),
          const TitleMenuItem('recommend', CupertinoIcons.paperplane),
          const TitleMenuItem('share', CupertinoIcons.share),
          const TitleMenuItem('openBrowser', CupertinoIcons.compass),
        ];
      case TitlePageKind.books:
        return const [
          TitleMenuItem('webView', CupertinoIcons.globe),
          TitleMenuItem('searchElsewhere', CupertinoIcons.search),
          TitleMenuItem('details', CupertinoIcons.link),
          TitleMenuItem('editCategories', CupertinoIcons.folder),
          TitleMenuItem('download', CupertinoIcons.arrow_down_circle),
          TitleMenuItem('sourceTools', CupertinoIcons.refresh),
          TitleMenuItem('markRead', CupertinoIcons.checkmark_circle),
        ];
    }
  }
}

/// How one kind of title page is laid out.
class TitlePageLayout {
  const TitlePageLayout({
    this.barStyle = TitleBarStyle.connected,
    this.iconColor = TitleIconColor.theme,
    this.barButtons = const [TitleAction.library, TitleAction.tracking, TitleAction.webView],
    this.topShare = true,
    this.menuHidden = const [],
    this.menuOrder = const [],
    this.showOtherTitle = true,
  });

  final TitleBarStyle barStyle;
  final TitleIconColor iconColor;

  /// The bar's buttons in order; the bar shows those that apply to the title, up to the style's maximum.
  final List<TitleAction> barButtons;

  /// Share sits next to the menu at the top right (and leaves the bar).
  final bool topShare;

  /// Menu entries the reader hid, and the order they chose; entries not listed keep their default place after.
  final List<String> menuHidden;
  final List<String> menuOrder;

  /// A second title under the name, when the title has another one.
  final bool showOtherTitle;

  /// Library, Tracking, WebView everywhere, with the Trailer for movies and TV.
  static TitlePageLayout defaults(TitlePageKind kind) => TitlePageLayout(
    barButtons: kind == TitlePageKind.movies
        ? const [TitleAction.library, TitleAction.tracking, TitleAction.trailer, TitleAction.webView]
        : const [TitleAction.library, TitleAction.tracking, TitleAction.webView],
  );

  /// The tablet panel's bar (the approved redesign): In library, Tracking and Share as tiles, whatever the reader's
  /// layout says; their icon colour still applies.
  TitlePageLayout get forPanel => copyWith(
    barStyle: TitleBarStyle.tiles,
    barButtons: const [TitleAction.library, TitleAction.tracking, TitleAction.share],
    topShare: false,
  );

  TitlePageLayout copyWith({
    TitleBarStyle? barStyle,
    TitleIconColor? iconColor,
    List<TitleAction>? barButtons,
    bool? topShare,
    List<String>? menuHidden,
    List<String>? menuOrder,
    bool? showOtherTitle,
  }) => TitlePageLayout(
    barStyle: barStyle ?? this.barStyle,
    iconColor: iconColor ?? this.iconColor,
    barButtons: barButtons ?? this.barButtons,
    topShare: topShare ?? this.topShare,
    menuHidden: menuHidden ?? this.menuHidden,
    menuOrder: menuOrder ?? this.menuOrder,
    showOtherTitle: showOtherTitle ?? this.showOtherTitle,
  );

  /// Connected puts the label beside the icon up to three buttons, and under it for four or five.
  static bool labelsBeside(int count) => count <= 3;

  /// The bar's buttons for a page that offers [available] for this title, in the chosen order, cut to what the style
  /// fits.
  List<TitleAction> shownButtons(Set<TitleAction> available) {
    final wanted = [for (final b in barButtons) if (available.contains(b) && !(topShare && b == TitleAction.share)) b];
    return wanted.take(barStyle.maxButtons).toList();
  }

  /// Whether a menu entry id names a bar action.
  static bool isAction(String id) => TitleAction.byName(id) != null;

  /// The ids [defaults] (what the page has, in its own order) arranged by [menuOrder], without hidden ones and the
  /// action entries (those are pinned).
  List<String> menuItems(List<String> defaults) =>
      [for (final id in arranged(defaults)) if (!isAction(id) && !menuHidden.contains(id)) id];

  /// The actions the menu carries at its top: every action not in the bar and, with Share at the top right, not Share.
  static List<TitleAction> pinned({required List<TitleAction> inBar, required bool topShare}) {
    final taken = {...inBar.map((a) => a.name), if (topShare) 'share'};
    return [for (final a in TitleAction.values) if (!taken.contains(a.name)) a];
  }

  /// [defaults] in the chosen order, hidden ones included: the saved order first, entries it doesn't know after.
  List<String> arranged(List<String> defaults) => [
    for (final id in menuOrder) if (defaults.contains(id)) id,
    for (final id in defaults) if (!menuOrder.contains(id)) id,
  ];

  /// [full] with the elements of [shown] replaced, in their places, by [reordered] (the same elements moved).
  static List<T> merged<T>(List<T> full, {required List<T> shown, required List<T> reordered}) {
    final shownSet = shown.toSet();
    final next = reordered.iterator;
    return [
      for (final e in full)
        if (shownSet.contains(e) && next.moveNext()) next.current else e,
    ];
  }

  /// The second title to show under [shown]: [other] when it is switched on and really differs.
  static String? otherTitle({required String shown, String? other, required bool enabled}) {
    if (!enabled || other == null) return null;
    final clean = other.trim();
    if (clean.isEmpty || clean.toLowerCase() == shown.trim().toLowerCase()) return null;
    return clean;
  }

  Map<String, Object?> toJson() => {
    'barStyle': barStyle.name,
    'iconColor': iconColor.name,
    'barButtons': [for (final b in barButtons) b.name],
    'topShare': topShare,
    'menuHidden': menuHidden,
    'menuOrder': menuOrder,
    'showOtherTitle': showOtherTitle,
  };

  /// Lenient, so settings from a newer version keep what is understood instead of resetting the layout.
  factory TitlePageLayout.fromJson(Map<String, Object?> json, TitlePageKind kind) {
    final buttons = json['barButtons'];
    List<String> strings(Object? v) => v is List ? [for (final e in v) if (e is String) e] : const [];
    return TitlePageLayout(
      barStyle: TitleBarStyle.byName(json['barStyle']) ?? TitleBarStyle.connected,
      iconColor: TitleIconColor.byName(json['iconColor']) ?? TitleIconColor.theme,
      barButtons: buttons is List
          ? [for (final b in buttons) ?TitleAction.byName(b)]
          : defaults(TitlePageKind.manga).barButtons,
      topShare: json['topShare'] is bool ? json['topShare']! as bool : true,
      menuHidden: strings(json['menuHidden']),
      menuOrder: strings(json['menuOrder']),
      showOtherTitle: json['showOtherTitle'] is bool ? json['showOtherTitle']! as bool : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TitlePageLayout &&
      other.barStyle == barStyle &&
      other.iconColor == iconColor &&
      _listEq(other.barButtons, barButtons) &&
      other.topShare == topShare &&
      _listEq(other.menuHidden, menuHidden) &&
      _listEq(other.menuOrder, menuOrder) &&
      other.showOtherTitle == showOtherTitle;

  @override
  int get hashCode => Object.hash(barStyle, iconColor, Object.hashAll(barButtons), topShare, Object.hashAll(menuHidden),
      Object.hashAll(menuOrder), showOtherTitle);

  static bool _listEq<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

abstract final class TitlePageSettings {
  static const sameKey = BoolKey('title_page_same', SettingKind.bool, false);
  static const sharedKey = StringKey('title_page_all', SettingKind.string, '');

  static final _keys = {
    for (final k in TitlePageKind.values) k: StringKey('title_page_${k.name}', SettingKind.string, ''),
  };

  /// One shared instance per kind, so providers keyed by it are shared too.
  static StringKey key(TitlePageKind kind) => _keys[kind]!;

  /// Every key that holds a layout, for the synced settings.
  static List<StringKey> get layoutKeys => [for (final k in TitlePageKind.values) key(k), sharedKey];

  static TitlePageLayout decode(String json, TitlePageKind kind) {
    if (json.isEmpty) return TitlePageLayout.defaults(kind);
    try {
      final value = jsonDecode(json);
      if (value is Map) return TitlePageLayout.fromJson(value.cast<String, Object?>(), kind);
    } on FormatException {
      // Falls through to the defaults.
    }
    return TitlePageLayout.defaults(kind);
  }

  static String encode(TitlePageLayout layout) => jsonEncode(layout.toJson());
}

/// A page's (or the editor's) layout of [kind], read from and written to the settings; it follows sync and restores.
class TitleLayoutController {
  TitleLayoutController(this.ref, this.kind);
  final WidgetRef ref;
  final TitlePageKind kind;

  bool get sameForEveryType => ref.watch(boolPrefProvider(TitlePageSettings.sameKey));

  TitlePageLayout get value {
    final same = ref.watch(boolPrefProvider(TitlePageSettings.sameKey));
    final json = ref.watch(stringSettingProvider(same ? TitlePageSettings.sharedKey : TitlePageSettings.key(kind)));
    return TitlePageSettings.decode(json, kind);
  }

  Future<void> set(TitlePageLayout layout) {
    final same = ref.read(boolPrefProvider(TitlePageSettings.sameKey));
    final key = same ? TitlePageSettings.sharedKey : TitlePageSettings.key(kind);
    return ref.read(stringSettingProvider(key).notifier).set(TitlePageSettings.encode(layout));
  }

  Future<void> reset() => set(TitlePageLayout.defaults(kind));

  /// Switching on makes this kind's layout the shared one; switching off keeps the edits made while on in this kind.
  Future<void> setSameForEveryType(bool on) async {
    final same = ref.read(boolPrefProvider(TitlePageSettings.sameKey));
    final own = ref.read(stringSettingProvider(TitlePageSettings.key(kind)));
    final shared = ref.read(stringSettingProvider(TitlePageSettings.sharedKey));
    if (on && !same) {
      await ref
          .read(stringSettingProvider(TitlePageSettings.sharedKey).notifier)
          .set(own.isEmpty ? TitlePageSettings.encode(TitlePageLayout.defaults(kind)) : own);
    } else if (!on && same && shared.isNotEmpty) {
      await ref.read(stringSettingProvider(TitlePageSettings.key(kind)).notifier).set(shared);
    }
    await ref.read(boolPrefProvider(TitlePageSettings.sameKey).notifier).set(on);
  }
}

/// The layout a title page of [kind] draws with (the shared one when "Same for every type" is on).
final titleLayoutProvider = Provider.family<TitlePageLayout, TitlePageKind>((ref, kind) {
  final same = ref.watch(boolPrefProvider(TitlePageSettings.sameKey));
  final json = ref.watch(stringSettingProvider(same ? TitlePageSettings.sharedKey : TitlePageSettings.key(kind)));
  return TitlePageSettings.decode(json, kind);
});
