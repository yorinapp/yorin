/// What Library knows about personal servers (port of `MediaCore/Servers/LibraryServers.swift` and
/// `ServerLibraryBrowse.swift`). Plain Dart.
library;

import '../../l10n/l10n.dart';
import 'jellyfin_models.dart';
import 'share_models.dart';

/// What kind of personal server a library source is: its icon on the Library strip and the poster badge.
enum LibraryServerKind {
  jellyfin('Jellyfin'),
  emby('Emby'),
  webdav('WebDAV'),
  smb('SMB');

  const LibraryServerKind(this.title);
  final String title;

  static LibraryServerKind ofJellyfin(JellyfinServerKind kind) =>
      kind == JellyfinServerKind.emby ? emby : jellyfin;

  static LibraryServerKind ofShare(ShareKind kind) => kind == ShareKind.smb ? smb : webdav;

  /// A shared folder rather than a media server (opens its folder view, has no counts).
  bool get isShare => this == webdav || this == smb;
}

/// One server or share as Library sees it.
class LibraryServer {
  const LibraryServer({required this.sourceId, required this.kind, required this.name});
  final int sourceId;
  final LibraryServerKind kind;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is LibraryServer && other.sourceId == sourceId && other.kind == kind && other.name == name;

  @override
  int get hashCode => Object.hash(sourceId, kind, name);
}

/// A server's line on the Library strip.
sealed class LibraryServerStatus {
  const LibraryServerStatus();

  /// "Signed in · 1,240 movies · 86 shows", "Signed in", "Signed out — sign in again", "Can't reach".
  String get text;

  /// Shown in a warning colour.
  bool get isProblem => this is! LibrarySignedIn;

  /// The status from what the app knows: signed out wins, then a failed last request, then the counts.
  static LibraryServerStatus resolve({
    required bool signedIn,
    required bool lastRequestFailed,
    JellyfinCounts? counts,
  }) {
    if (!signedIn) return const LibrarySignedOut();
    if (lastRequestFailed) return const LibraryUnreachable();
    return LibrarySignedIn(movies: counts?.movies, shows: counts?.shows);
  }

  static String _grouped(int n) {
    final digits = n.abs().toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return n < 0 ? '-$out' : '$out';
  }
}

class LibrarySignedIn extends LibraryServerStatus {
  const LibrarySignedIn({this.movies, this.shows});

  /// Null when the server didn't tell them (or it is a share).
  final int? movies;
  final int? shows;

  @override
  String get text {
    final l10n = currentL10n();
    final parts = [l10n.serversSignedIn];
    final m = movies;
    final s = shows;
    if (m != null && m > 0) parts.add(l10n.serversMoviesCount(m, LibraryServerStatus._grouped(m)));
    if (s != null && s > 0) parts.add(l10n.serversShowsCount(s, LibraryServerStatus._grouped(s)));
    return parts.join(' · ');
  }

  @override
  bool operator ==(Object other) => other is LibrarySignedIn && other.movies == movies && other.shows == shows;

  @override
  int get hashCode => Object.hash(movies, shows);
}

class LibrarySignedOut extends LibraryServerStatus {
  const LibrarySignedOut();
  @override
  String get text => currentL10n().serversSignedOutAgain;

  @override
  bool operator ==(Object other) => other is LibrarySignedOut;

  @override
  int get hashCode => 1;
}

/// The last request to it failed.
class LibraryUnreachable extends LibraryServerStatus {
  const LibraryUnreachable();
  @override
  String get text => currentL10n().serversCantReachShort;

  @override
  bool operator ==(Object other) => other is LibraryUnreachable;

  @override
  int get hashCode => 2;
}

/// Library's Source filter: everything, everything not from a server ("Sources & add-ons"), or one server.
sealed class LibrarySourceFilter {
  const LibrarySourceFilter();

  static const all = LibraryFilterAll();
  static const addons = LibraryFilterAddons();
  static LibrarySourceFilter server(int sourceId) => LibraryFilterServer(sourceId);

  /// Stored in preferences: `all`, `addons`, `server:<sourceId>`.
  String get rawValue;

  static LibrarySourceFilter fromRaw(String raw) {
    if (raw == 'addons') return addons;
    if (raw.startsWith('server:')) {
      final id = int.tryParse(raw.substring('server:'.length));
      if (id != null) return server(id);
    }
    return all;
  }

  /// A stored filter naming a server that is gone (or with no servers left) falls back to All.
  LibrarySourceFilter resolved(List<LibraryServer> servers) => switch (this) {
        LibraryFilterAll() => all,
        LibraryFilterAddons() => servers.isEmpty ? all : this,
        LibraryFilterServer(:final sourceId) => servers.any((s) => s.sourceId == sourceId) ? this : all,
      };

  bool includes(int sourceId, Set<int> servers) => switch (this) {
        LibraryFilterAll() => true,
        LibraryFilterAddons() => !servers.contains(sourceId),
        LibraryFilterServer(sourceId: final id) => sourceId == id,
      };

  /// The chips in order: All, Sources & add-ons, then each server by name. Empty without servers (no filter shown).
  static List<({LibrarySourceFilter filter, String title})> options(List<LibraryServer> servers) {
    if (servers.isEmpty) return const [];
    final l10n = currentL10n();
    return [
      (filter: all, title: l10n.serversFilterAll),
      (filter: addons, title: l10n.serversFilterSources),
      for (final s in servers) (filter: server(s.sourceId), title: s.name),
    ];
  }

  @override
  bool operator ==(Object other) => other is LibrarySourceFilter && other.rawValue == rawValue;

  @override
  int get hashCode => rawValue.hashCode;
}

class LibraryFilterAll extends LibrarySourceFilter {
  const LibraryFilterAll();
  @override
  String get rawValue => 'all';
}

class LibraryFilterAddons extends LibrarySourceFilter {
  const LibraryFilterAddons();
  @override
  String get rawValue => 'addons';
}

class LibraryFilterServer extends LibrarySourceFilter {
  const LibraryFilterServer(this.sourceId);
  final int sourceId;
  @override
  String get rawValue => 'server:$sourceId';
}

abstract final class LibraryServers {
  /// The titles the filter keeps, in their order.
  static List<T> filter<T>(
    List<T> items,
    LibrarySourceFilter filter,
    List<LibraryServer> servers,
    int Function(T) sourceId,
  ) {
    final resolved = filter.resolved(servers);
    if (resolved == LibrarySourceFilter.all) return items;
    final ids = {for (final s in servers) s.sourceId};
    return [
      for (final item in items)
        if (resolved.includes(sourceId(item), ids)) item,
    ];
  }

  /// The server whose own library a chip shows instead of the saved titles: a Jellyfin or Emby server picked in the
  /// Source filter. Shared folders keep showing the titles saved from them.
  static LibraryServer? libraryServer(LibrarySourceFilter filter, List<LibraryServer> servers) {
    final resolved = filter.resolved(servers);
    if (resolved is! LibraryFilterServer) return null;
    for (final s in servers) {
      if (s.sourceId == resolved.sourceId && !s.kind.isShare) return s;
    }
    return null;
  }

  /// The poster badge for a title: the kind of the server it comes from, null for sources and add-ons.
  static LibraryServerKind? badge(int sourceId, List<LibraryServer> servers) {
    for (final s in servers) {
      if (s.sourceId == sourceId) return s.kind;
    }
    return null;
  }
}

/// What a Library server chip shows: the server's own titles for the Library section, paged like the server page.
enum ServerLibrarySection {
  /// Movies & TV with the All shelf: movies and shows.
  moviesAndShows(['Movie', 'Series'], 'movies or shows'),

  /// Movies & TV with the Movies shelf.
  movies(['Movie'], 'movies'),

  /// Movies & TV with the Shows shelf.
  shows(['Series'], 'shows'),

  /// Anime: shows (series) from the server's anime libraries when it has any.
  anime(['Series'], 'anime');

  const ServerLibrarySection(this.itemTypes, this.noun);

  /// Jellyfin item types asked for (`IncludeItemTypes`).
  final List<String> itemTypes;

  /// The empty state's words.
  final String noun;
}

abstract final class ServerLibraryBrowse {
  /// A library looks like anime by its name ("Anime", "アニメ", "Animes").
  static bool isAnime(JellyfinLibrary library) {
    final name = library.name.toLowerCase();
    return name.contains('anime') || name.contains('アニメ');
  }

  /// The libraries to page through, in the server's order. Anime: its anime libraries, else every show library.
  /// Movies & TV: the libraries that hold that kind, leaving anime libraries out when there are others.
  static List<String> parents(List<JellyfinLibrary> libraries, ServerLibrarySection section) {
    bool holds(JellyfinLibrary l, Set<String> kinds) => l.collectionType == null || kinds.contains(l.collectionType);
    if (section == ServerLibrarySection.anime) {
      final anime = libraries.where(isAnime).toList();
      if (anime.isNotEmpty) return [for (final l in anime) l.id];
      return [
        for (final l in libraries)
          if (holds(l, const {'tvshows', 'mixed'})) l.id,
      ];
    }
    final kinds = switch (section) {
      ServerLibrarySection.movies => const {'movies', 'mixed', 'homevideos'},
      ServerLibrarySection.shows => const {'tvshows', 'mixed'},
      _ => const {'movies', 'tvshows', 'mixed', 'homevideos'},
    };
    final matching = [
      for (final l in libraries)
        if (holds(l, kinds)) l,
    ];
    final notAnime = matching.where((l) => !isAnime(l)).toList();
    return [for (final l in (notAnime.isEmpty ? matching : notAnime)) l.id];
  }

  /// Which section a Library page shows: Anime is anime; Movies & TV follows its shelf.
  static ServerLibrarySection section({required bool anime, required String shelf}) {
    if (anime) return ServerLibrarySection.anime;
    return switch (shelf) {
      'Movies' => ServerLibrarySection.movies,
      'Shows' => ServerLibrarySection.shows,
      _ => ServerLibrarySection.moviesAndShows,
    };
  }
}

/// Pages through several libraries one after another: asks for the next page of the current library until it has all
/// of them, then moves to the next. Titles already shown (by URL) are skipped.
class ServerLibraryPager {
  ServerLibraryPager(this.parents);

  final List<String> parents;
  final cards = <JellyfinCard>[];
  var _index = 0;
  var _loadedInParent = 0;
  var _totalInParent = 1 << 62;

  /// Nothing more to load.
  bool get isComplete => _index >= parents.length;

  /// The next request: a library and how many of it were already asked for; null when done.
  ({String parent, int start})? get next => isComplete ? null : (parent: parents[_index], start: _loadedInParent);

  /// A page arrived for the current library. An empty page or the last one moves on to the next library.
  void receive(List<JellyfinCard> page, int total) {
    if (isComplete) return;
    _loadedInParent += page.length;
    _totalInParent = total;
    for (final card in page) {
      if (!cards.any((c) => c.url == card.url)) cards.add(card);
    }
    if (page.isEmpty || _loadedInParent >= _totalInParent) {
      _index++;
      _loadedInParent = 0;
      _totalInParent = 1 << 62;
    }
  }

  /// A request failed: stop paging (what was loaded stays).
  void stop() => _index = parents.length;
}
