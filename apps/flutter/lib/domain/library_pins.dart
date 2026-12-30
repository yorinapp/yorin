/// Pinned library titles and media category sections (`contracts/fixtures/library/README.md`). Pure rules shared by
/// the database (backup restore, cloud sync) and the library screens; the golden cases are
/// `contracts/fixtures/library/cases.json`. Mirrors iOS `LibraryPins` and `MediaCategorySection`. No Flutter imports.
library;

/// Pinned titles: `pinned_at` in ms, 0 = not pinned.
abstract final class LibraryPins {
  /// A stored or received pin time: negatives count as not pinned (0).
  static int pinnedAt(int raw) => raw < 0 ? 0 : raw;

  /// `items` in the order the library's active sort and filters produced, with pinned titles moved to the front:
  /// most recently pinned first, equal pin times in their active order. Unpinned titles keep their order.
  static List<T> pinnedFirst<T>(List<T> items, int Function(T) pinnedAt) {
    final pinned = <({int index, int at, T item})>[];
    final rest = <T>[];
    for (var i = 0; i < items.length; i++) {
      final at = LibraryPins.pinnedAt(pinnedAt(items[i]));
      if (at > 0) {
        pinned.add((index: i, at: at, item: items[i]));
      } else {
        rest.add(items[i]);
      }
    }
    if (pinned.isEmpty) return items;
    pinned.sort((a, b) => a.at != b.at ? b.at.compareTo(a.at) : a.index.compareTo(b.index));
    return [for (final p in pinned) p.item, ...rest];
  }

  /// A restore's pin: the later of the device's (null for a title the restore creates) and the backup's.
  static int restored({int? local, required int backup}) {
    final a = pinnedAt(local ?? 0);
    final b = pinnedAt(backup);
    return a > b ? a : b;
  }

  /// A synced row's pin (`syncPinnedAt`): the field present gives its value (not a number or negative: 0), absent
  /// keeps [local]; a row that is not a favorite is never pinned.
  static int synced({required int? local, required bool favorite, required Map<String, Object?> data}) {
    if (!favorite) return 0;
    if (!data.containsKey('pinned_at')) return pinnedAt(local ?? 0);
    final raw = data['pinned_at'];
    return raw is num ? pinnedAt(raw.toInt()) : 0;
  }

  /// The `pinned_at` a library row writes to sync (`rowFields`): 0 when unpinned or out of the library.
  static int rowField({required int pinnedAt, required bool favorite}) => favorite ? LibraryPins.pinnedAt(pinnedAt) : 0;
}

/// The library a media category belongs to. A category without one (null) is shared by both.
enum MediaCategorySection {
  anime,
  movies;

  /// Exactly `anime` or `movies` (case-sensitive, untrimmed); anything else (null, empty, unknown) is shared (null).
  static MediaCategorySection? parse(String? raw) => switch (raw) {
        'anime' => anime,
        'movies' => movies,
        _ => null,
      };

  /// The stored value: the raw string, or null for shared.
  static String? stored(MediaCategorySection? section) => section?.name;

  /// Whether a category with this stored section shows in [library].
  static bool shows(String? raw, MediaCategorySection library) {
    final own = parse(raw);
    return own == null || own == library;
  }

  /// The categories one library shows, in their order: its own and the shared ones.
  static List<T> categoriesIn<T>(List<T> categories, MediaCategorySection library, String? Function(T) section) =>
      [for (final c in categories) if (shows(section(c), library)) c];

  /// The whole list's order after the shown categories were reordered: the other library's categories keep their
  /// places, and the shown ones fill the places the shown ones had, in their new order (iOS
  /// `MediaCategorySections.mergedOrder`).
  static List<int> mergedOrder({required List<int> all, required List<int> shown, required List<int> reorderedShown}) {
    final shownSet = shown.toSet();
    final replacements = reorderedShown.iterator;
    return [
      for (final id in all)
        if (!shownSet.contains(id))
          id
        else if (replacements.moveNext())
          replacements.current
        else
          id,
    ];
  }

  /// A restore's section: a new or shared category takes the backup's; one with a section keeps it.
  static MediaCategorySection? restored({String? local, required bool isNew, String? backup}) {
    final own = parse(local);
    if (!isNew && own != null) return own;
    return parse(backup);
  }

  /// A synced category row's section (`syncSection`): present gives `parse` of it (`""`, null and unknown are
  /// shared), absent keeps [local].
  static MediaCategorySection? synced({String? local, required Map<String, Object?> data}) {
    if (!data.containsKey('section')) return parse(local);
    final raw = data['section'];
    return parse(raw is String ? raw : null);
  }
}
