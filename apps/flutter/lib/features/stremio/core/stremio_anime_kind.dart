/// Whether a Stremio or add-on title is anime from what the add-on itself says, before any lookup (port of MediaCore
/// `StremioAnimeKind.swift`). Signals, in order: the CloudStream extension's types (all anime), the meta id prefix
/// (`kitsu:`, `mal:`, `anilist:`, `anidb:`), the genres (`Anime`).
library;

abstract final class StremioAnimeKind {
  static const animeTypes = {'anime', 'animemovie', 'ova'};
  static const animeIdPrefixes = ['kitsu:', 'mal:', 'anilist:', 'anidb:'];

  /// [extensionTypes] is the types of the Yorin Server CloudStream extension the title came from, null when it did not
  /// come from one. An extension that mixes anime with other types decides nothing alone.
  static bool isAnime({required String id, required List<String> genres, List<String>? extensionTypes}) {
    final types = extensionTypes;
    if (types != null && types.isNotEmpty && types.every((t) => animeTypes.contains(t.toLowerCase()))) return true;
    final lowered = id.toLowerCase();
    if (animeIdPrefixes.any(lowered.startsWith)) return true;
    return genres.any((g) => g.trim().toLowerCase() == 'anime');
  }
}
