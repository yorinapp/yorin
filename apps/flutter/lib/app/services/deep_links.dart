import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The tabs a link opens on, in `RootView.Tab` order (iOS `Shell/RootView.swift`).
enum AppLinkTab { library, recents, browse, search, settings }

/// A page pushed onto a tab's stack by a link: a name and its parameters, the shape of iOS `Route`. The router
/// (lib/app/router.dart) turns these into locations; this layer does not know the route table.
@immutable
class AppPage {
  const AppPage(this.name, [this.params = const {}]);

  static const sourceHealth = AppPage('source-health');
  static const recaps = AppPage('recaps');
  static const updateErrors = AppPage('update-errors');

  /// `readingDay`: the local day, as a midnight date.
  factory AppPage.readingDay(DateTime day) => AppPage('reading-day', {'day': DateTime(day.year, day.month, day.day)});
  factory AppPage.manga(int id) => AppPage('manga', {'id': id});
  factory AppPage.reader({required int mangaId, required int chapterId}) =>
      AppPage('reader', {'mangaId': mangaId, 'chapterId': chapterId});

  final String name;
  final Map<String, Object?> params;

  @override
  bool operator ==(Object other) => other is AppPage && other.name == name && mapEquals(other.params, params);

  @override
  int get hashCode => Object.hash(name, Object.hashAllUnordered(params.entries.map((e) => Object.hash(e.key, e.value))));

  @override
  String toString() => 'AppPage($name, $params)';
}

/// Where a link lands: the tab, and the pages pushed there (bottom to top).
@immutable
class AppLinkDestination {
  const AppLinkDestination(this.tab, [this.path = const []]);

  final AppLinkTab tab;
  final List<AppPage> path;

  @override
  bool operator ==(Object other) => other is AppLinkDestination && other.tab == tab && listEquals(other.path, path);

  @override
  int get hashCode => Object.hash(tab, Object.hashAll(path));

  @override
  String toString() => 'AppLinkDestination($tab, $path)';
}

/// What a build with social features (Friends) knows about links: the destination of a page by name, or null.
/// iOS: `Social.features?.linkDestination`. The plain build passes none, so unknown names parse to null.
typedef SocialLinkResolver = AppLinkDestination? Function(String name);

/// A screen that notifications, quick actions and Siri/Assistant open, written into a notification as text
/// (iOS `AppLink`). [rawValue] and [AppLink.parse] round-trip exactly as the iOS strings do.
@immutable
sealed class AppLink {
  const AppLink();

  /// The key a notification payload keeps its link under (`AppLink.userInfoKey`).
  static const userInfoKey = 'appLink';

  static const sourceHealth = SourceHealthLink();
  static const updates = UpdatesLink();

  /// The Update errors page (Android's notification of a library update with failures).
  static const updateErrors = UpdateErrorsLink();
  static const recaps = RecapsLink();
  static const today = TodayLink();
  static const library = LibraryLink();

  /// A page of the social features, by name.
  static AppLink social(String name) => SocialLink(name);
  static AppLink manga(int id) => MangaLink(id);
  static AppLink reader({required int mangaId, required int chapterId}) =>
      ReaderLink(mangaId: mangaId, chapterId: chapterId);

  /// Parses [rawValue] like `AppLink.init?(rawValue:)`: split on `/` dropping empty parts, the first part picks
  /// the case; `manga` needs exactly one integer, `reader` exactly two; anything else is a social page when
  /// [social] knows it, else null.
  static AppLink? parse(String rawValue, {SocialLinkResolver? social}) {
    final parts = rawValue.split('/').where((part) => part.isNotEmpty).toList();
    final first = parts.isEmpty ? null : parts.first;
    switch (first) {
      case 'source-health':
        return sourceHealth;
      case 'updates':
        return updates;
      case 'recaps':
        return recaps;
      case 'update-errors':
        return updateErrors;
      case 'today':
        return today;
      case 'library':
        return library;
      case 'manga':
        final id = parts.length == 2 ? _int64(parts[1]) : null;
        return id == null ? null : MangaLink(id);
      case 'reader':
        final manga = parts.length == 3 ? _int64(parts[1]) : null;
        final chapter = parts.length == 3 ? _int64(parts[2]) : null;
        return manga == null || chapter == null ? null : ReaderLink(mangaId: manga, chapterId: chapter);
      default:
        if (social?.call(rawValue) == null) return null;
        return SocialLink(rawValue);
    }
  }

  static int? _int64(String text) {
    // Swift's `Int64(String)` accepts an optional sign and digits only.
    if (!RegExp(r'^[+-]?\d+$').hasMatch(text)) return null;
    return int.tryParse(text);
  }

  String get rawValue;

  /// The tab it opens on and the pages pushed there. [social] resolves [SocialLink]s; [now] is "today".
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now});

  @override
  bool operator ==(Object other) => other is AppLink && other.runtimeType == runtimeType && other.rawValue == rawValue;

  @override
  int get hashCode => Object.hash(runtimeType, rawValue);

  @override
  String toString() => 'AppLink($rawValue)';
}

class SourceHealthLink extends AppLink {
  const SourceHealthLink();
  @override
  String get rawValue => 'source-health';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      const AppLinkDestination(AppLinkTab.browse, [AppPage.sourceHealth]);
}

/// Recents, showing updates.
class UpdatesLink extends AppLink {
  const UpdatesLink();
  @override
  String get rawValue => 'updates';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      const AppLinkDestination(AppLinkTab.recents);
}

/// The Library tab's Update errors page.
class UpdateErrorsLink extends AppLink {
  const UpdateErrorsLink();
  @override
  String get rawValue => 'update-errors';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      const AppLinkDestination(AppLinkTab.library, [AppPage.updateErrors]);
}

class RecapsLink extends AppLink {
  const RecapsLink();
  @override
  String get rawValue => 'recaps';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      const AppLinkDestination(AppLinkTab.recents, [AppPage.recaps]);
}

/// Today's finished chapters.
class TodayLink extends AppLink {
  const TodayLink();
  @override
  String get rawValue => 'today';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      AppLinkDestination(AppLinkTab.recents, [AppPage.readingDay(now ?? DateTime.now())]);
}

/// The Library tab, at its top.
class LibraryLink extends AppLink {
  const LibraryLink();
  @override
  String get rawValue => 'library';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      const AppLinkDestination(AppLinkTab.library);
}

class SocialLink extends AppLink {
  const SocialLink(this.name);
  final String name;
  @override
  String get rawValue => name;
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      social?.call(name) ?? const AppLinkDestination(AppLinkTab.library);
}

class MangaLink extends AppLink {
  const MangaLink(this.id);
  final int id;
  @override
  String get rawValue => 'manga/$id';
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) =>
      AppLinkDestination(AppLinkTab.library, [AppPage.manga(id)]);
}

class ReaderLink extends AppLink {
  const ReaderLink({required this.mangaId, required this.chapterId});
  final int mangaId;
  final int chapterId;
  @override
  String get rawValue => 'reader/$mangaId/$chapterId';

  /// Back from the reader lands on the manga, as when reading from its page.
  @override
  AppLinkDestination destination({SocialLinkResolver? social, DateTime? now}) => AppLinkDestination(
        AppLinkTab.library,
        [AppPage.manga(mangaId), AppPage.reader(mangaId: mangaId, chapterId: chapterId)],
      );
}

/// A link waiting for the shell, with an id so the same link opened twice still counts as two requests.
@immutable
class DeepLinkRequest {
  const DeepLinkRequest(this.link, this.id);
  final AppLink link;
  final int id;

  @override
  bool operator ==(Object other) => other is DeepLinkRequest && other.id == id && other.link == link;

  @override
  int get hashCode => Object.hash(id, link);
}

/// Links waiting to be opened by the shell: from a tapped notification, a quick action or an assistant intent,
/// which may arrive before the first screen is up (iOS `DeepLinkCenter`). The shell watches this, calls
/// [consume] and navigates to `link.destination()`.
class DeepLinkCenter extends Notifier<DeepLinkRequest?> {
  int _next = 0;

  @override
  DeepLinkRequest? build() => null;

  void open(AppLink link) => state = DeepLinkRequest(link, _next++);

  void consume() => state = null;
}

final deepLinkCenterProvider = NotifierProvider<DeepLinkCenter, DeepLinkRequest?>(DeepLinkCenter.new);
