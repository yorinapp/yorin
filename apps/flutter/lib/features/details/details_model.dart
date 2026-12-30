/// The state and actions of the details page (iOS `MangaDetailsModel`): the stored manga and its chapters (live from
/// the database), the categories, a refresh from the source that syncs details and chapters into the database, and
/// everything the page does to them: favourite, categories, chapter flags, read, bookmark, scanlator filter, edits.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/custom_info.dart';
import '../../data/db/off_main_read.dart';
import '../../data/db/records.dart';
import 'details_hooks.dart' show detailsMarkedReadProvider, detailsTrackingProvider;
import '../../data/db/scanlator_filter.dart';
import '../../data/db/repositories/category_repository.dart';
import '../../data/db/repositories/chapter_repository.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/yorin_database.dart';
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../recents/library_update/library_updater.dart' show titlesKeptOnThisDevice;
import '../../design/haptics.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../../sources/mihon/mihon_source.dart' show MihonSource, storedSourceChapters;
import '../sources/source_health.dart';
import 'chapter_defaults.dart';
import 'chapter_flags.dart';
import 'custom_covers.dart';
import 'details_database.dart';
import 'details_providers.dart';
import 'duplicate_manga.dart' show DuplicateFinder;

/// iOS `Source.displayName`: "MangaDex (ALL)"; the local source keeps its bare name (`AppModel.sourceName(id:)`).
String sourceDisplayName(MangaSource source) =>
    source.id == 0 ? source.name : '${source.name} (${source.lang.toUpperCase()})';

class DetailsState {
  const DetailsState({
    required this.seed,
    this.manga,
    this.allChapters = const [],
    this.categories = const [],
    this.mangaCategories = const {},
    this.sourceName = '',
    this.refreshing = false,
    this.error,
    this.customCover,
    this.duplicate,
  });

  /// The listing's entry, shown until the stored manga is there.
  final SourceManga seed;
  final MangaRecord? manga;

  /// Every stored chapter, the hidden scanlators' included.
  final List<ChapterRecord> allChapters;
  final List<CategoryRecord> categories;
  final Set<int> mangaCategories;
  final String sourceName;
  final bool refreshing;
  final String? error;

  /// A custom cover's `file://` URL.
  final String? customCover;
  final MangaRecord? duplicate;

  bool get favorite => manga?.favorite ?? false;
  ChapterFlags get flags => ChapterFlags(manga?.chapterFlags ?? 0);
  Set<String> get excludedScanlators => ScanlatorFilter.decode(manga?.filteredScanlators);

  /// The chapters the series shows, the hidden scanlators' taken out: what the list, the Read button, the counts and
  /// the bulk actions work on.
  List<ChapterRecord> get chapters => _visible[this] ??= ScanlatorFilter.visible(allChapters, excludedScanlators);

  /// [chapters] per state: the page asks for them many times a build, and the filter makes a new list each time.
  static final _visible = Expando<List<ChapterRecord>>('visibleChapters');

  List<String> get scanlators => ScanlatorFilter.scanlatorsIn(allChapters);
  int get hiddenScanlatorCount {
    final excluded = excludedScanlators;
    return excluded.isEmpty ? 0 : scanlators.where(excluded.contains).length;
  }

  List<ChapterRecord> displayed() => _displayed[this] ??= ChapterList.displayed(chapters, flags);

  static final _displayed = Expando<List<ChapterRecord>>('displayedChapters');

  /// The manga as the header shows it.
  SourceManga get shown => manga?.sourceManga ?? seed;
  String? get coverUrl => customCover ?? manga?.thumbnailUrl ?? seed.thumbnailUrl;

  /// Names of the categories the manga is in, in the library's order.
  List<String> get categoryNames => [for (final c in categories) if (mangaCategories.contains(c.id)) c.name];

  DetailsState copyWith({
    MangaRecord? manga,
    List<ChapterRecord>? allChapters,
    List<CategoryRecord>? categories,
    Set<int>? mangaCategories,
    String? sourceName,
    bool? refreshing,
    String? error,
    bool clearError = false,
    String? customCover,
    bool clearCustomCover = false,
  }) =>
      DetailsState(
        seed: seed,
        manga: manga ?? this.manga,
        allChapters: allChapters ?? this.allChapters,
        categories: categories ?? this.categories,
        mangaCategories: mangaCategories ?? this.mangaCategories,
        sourceName: sourceName ?? this.sourceName,
        refreshing: refreshing ?? this.refreshing,
        error: clearError ? null : error ?? this.error,
        customCover: clearCustomCover ? null : customCover ?? this.customCover,
      );
}

/// How the cover changes in the edit sheet.
sealed class CoverChange {
  const CoverChange();
}

class KeepCover extends CoverChange {
  const KeepCover();
}

class SetCover extends CoverChange {
  const SetCover(this.bytes);
  final List<int> bytes;
}

class ResetCover extends CoverChange {
  const ResetCover();
}

List<ChapterRecord> _readChapters(YorinDatabase db, int mangaId) => ChapterRepository(db).chaptersOf(mangaId);

class DetailsNotifier extends Notifier<DetailsState> {
  DetailsNotifier(this.key);

  final MangaKey key;

  YorinDatabase? _db;
  final _subscriptions = <StreamSubscription<Object?>>[];

  int get mangaId => state.manga!.id!;

  @override
  DetailsState build() {
    ref.onDispose(() {
      for (final s in _subscriptions) {
        s.cancel();
      }
    });
    // A stored title is read here, so the page's first frame has its chapters: that frame is drawn before the push
    // slide starts (`YorinPageRoute`), where the chapters arriving one frame later landed in the slide's first
    // frame. A title not stored yet still loads after the frame.
    final db = ref.read(appDatabaseProvider).value;
    if (db != null) {
      final stored = MangaRepository(db).byUrl(key.manga.url, key.sourceId);
      if (stored != null) {
        try {
          final opened = _open(db, DetailsState(seed: key.manga));
          Future.microtask(() async {
            try {
              await _afterOpen(opened);
            } catch (error) {
              if (ref.mounted) state = state.copyWith(error: _describe(error));
            }
          });
          return opened;
        } catch (_) {
          // Read it again after the frame, where a failure shows as the banner.
        }
      }
    }
    Future.microtask(_load);
    return DetailsState(seed: key.manga);
  }

  MangaRepository get _mangas => MangaRepository(_db!);
  ChapterRepository get _chapters => ChapterRepository(_db!);
  CategoryRepository get _categories => CategoryRepository(_db!);

  Future<void> _load() async {
    try {
      final db = await ref.read(appDatabaseProvider.future);
      if (!ref.mounted) return;
      state = _open(db, state);
      await _afterOpen(state);
    } catch (error) {
      if (ref.mounted) state = state.copyWith(error: _describe(error));
    }
  }

  /// Reads the stored manga, its chapters and categories into [from], and watches them.
  DetailsState _open(YorinDatabase db, DetailsState from) {
    _db = db;
    final existed = _mangas.byUrl(key.manga.url, key.sourceId) != null;
    var manga = _mangas.networkToLocal(key.manga, key.sourceId);
    // Android: a series stored for the first time starts with the default chapter settings.
    final store = ref.read(settingsStoreProvider).value;
    if (!existed && store != null) {
      final defaults = ChapterDefaults.read(store);
      if (defaults != 0) {
        _mangas.setChapterFlags(manga.id!, ChapterDefaults.apply(manga.chapterFlags, defaults));
        manga = _mangas.byId(manga.id!) ?? manga;
      }
    }
    final source = ref.read(sourceByIdProvider(key.sourceId));
    final opened = from.copyWith(
      manga: manga,
      // A source's name even when its extension is not installed (iOS `AppModel.sourceName(id:)`).
      sourceName: (source == null ? null : sourceDisplayName(source)) ??
          _mangas.sourceName(key.sourceId) ??
          currentL10n().detailsSourceFallbackName(key.sourceId),
      categories: _categories.all(),
      mangaCategories: _categories.categoryIdsOf(manga.id!).toSet(),
      allChapters: _chapters.chaptersOf(manga.id!),
    );
    final id = manga.id!;
    _subscriptions
      // On a background isolate: every reading-progress write runs it again while the reader is open over this
      // page, and a long series has hundreds of chapters. Its first value is the list just read.
      ..add(watchOffMainIsolate(db, const {'chapters'}, id, _readChapters)
          .skip(1)
          .listen((chapters) => state = state.copyWith(allChapters: chapters)))
      // The watches' first values are what was just read: skipped, so the page does not rebuild for nothing as it
      // slides in.
      ..add(db.watch({'mangas'}, () => _mangas.byId(id)).skip(1).listen((m) {
        if (m != null) state = state.copyWith(manga: m);
      }))
      ..add(_categories.watchAll().skip(1).listen((c) => state = state.copyWith(categories: c)))
      ..add(db.watch({'mangas_categories'}, () => _categories.categoryIdsOf(id).toSet()).skip(1).listen(
            (ids) => state = state.copyWith(mangaCategories: ids),
          ));
    return opened;
  }

  /// After the stored data shows: the custom cover, and the source's details and chapters when none are stored.
  Future<void> _afterOpen(DetailsState opened) async {
    final manga = opened.manga!;
    final id = manga.id!;
    // The custom cover is a file lookup: it does not hold up the source refresh (iOS reads it synchronously).
    unawaited(ref.read(customCoversProvider).urlOf(id).then((cover) {
      if (ref.mounted && cover != null) state = state.copyWith(customCover: cover);
    }));
    if (!manga.initialized || opened.allChapters.isEmpty) await refresh();
  }

  static String _describe(Object error) {
    final text = error.toString();
    for (final prefix in ['Exception: ', 'Bad state: ', 'StateError: ']) {
      if (text.startsWith(prefix)) return text.substring(prefix.length);
    }
    return text;
  }

  /// Fetches details and chapters from the source (J2K's pull to refresh) and stores them. A failure of either shows
  /// as the error banner; the other half is still stored.
  Future<void> refresh() async {
    final manga = state.manga;
    if (manga == null || _db == null) return;
    final source = ref.read(sourceByIdProvider(key.sourceId));
    if (source == null) {
      // The state holds the shown text; no widget is at hand here, so the device's language words it.
      state = state.copyWith(error: currentL10n().detailsExtensionNotInstalled(state.sourceName));
      return;
    }
    state = state.copyWith(refreshing: true);
    String? failure;
    final seed = manga.sourceManga;
    try {
      // A Mihon extension is asked once, as native does: details and chapters come from one `getMangaUpdate`.
      final update = source is MihonSource ? source.update(seed, existing: storedSourceChapters(state.allChapters)) : null;
      final results = await Future.wait<Object?>([
        (update?.then((u) => u.manga) ?? source.details(seed)).then<Object?>((d) => d, onError: (Object e) => e),
        (update?.then((u) => u.chapters) ?? source.chapters(seed)).then<Object?>((c) => c, onError: (Object e) => e),
      ]);
      if (!ref.mounted) return;
      final details = results[0];
      final chapters = results[1];
      // iOS `MangaDetailsModel.refresh`: the fetch's outcome feeds Source health and the Browse problem badge.
      final fetchError = details is SourceManga ? (chapters is List<SourceChapter> ? null : chapters) : details;
      ref.read(sourceHealthProvider.notifier).record(source.id, SourceOperation.details, error: fetchError);
      if (details is SourceManga) {
        final store = ref.read(settingsStoreProvider).value;
        _mangas.updateDetails(mangaId, details, keepTitle: store != null && titlesKeptOnThisDevice(store));
      } else if (details is Object) {
        failure = _describe(details);
      }
      if (chapters is List<SourceChapter>) {
        try {
          _chapters.syncChapters(chapters, _mangas.byId(mangaId) ?? manga);
        } catch (e) {
          failure ??= _describe(e);
        }
      } else if (chapters is Object) {
        failure ??= _describe(chapters);
      }
    } catch (error) {
      failure = _describe(error);
    }
    if (!ref.mounted) return;
    state = failure == null ? state.copyWith(refreshing: false, clearError: true) : state.copyWith(refreshing: false, error: failure);
  }

  // Library ---------------------------------------------------------------------------------------------------------

  /// Library titles that are probably the same series (iOS `DuplicateFinder`), other sources first, for the
  /// "Already in library?" sheet.
  List<MangaRecord> findDuplicates() {
    final manga = state.manga;
    if (manga == null || _db == null) return const [];
    return DuplicateFinder.duplicates(manga, [for (final m in _mangas.library()) m.manga]);
  }

  void setFavorite(bool favorite, {Set<int> categories = const {}}) {
    if (state.manga == null) return;
    // iOS `setFavorite`: success on add, toggle on remove, whichever path (button, categories sheet, undo).
    Haptics.play(favorite ? HapticEvent.success : HapticEvent.toggle);
    _mangas.setFavorite(mangaId, favorite, categories: categories.toList());
    // As iOS `setFavorite`: reload the manga and its categories now instead of waiting for the watchers.
    final updated = _mangas.byId(mangaId);
    state = state.copyWith(
      manga: updated,
      categories: _categories.all(),
      mangaCategories: favorite ? categories : const {},
    );
  }

  /// Replaces the categories of a manga already in the library.
  void setCategories(Set<int> chosen) {
    if (state.manga == null) return;
    _categories.setCategories([mangaId], chosen.toList());
    state = state.copyWith(categories: _categories.all(), mangaCategories: chosen);
  }

  CategoryRecord createCategory(String name) => _categories.create(name);

  // Chapters --------------------------------------------------------------------------------------------------------

  /// Android "Set as default": this series' filter, sort and display become the ones new series start with, and with
  /// [applyToLibrary] every series in the library gets them too.
  Future<void> setFlagsAsDefault({required bool applyToLibrary}) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null || state.manga == null) return;
    await ChapterDefaults.write(store, state.flags);
    if (applyToLibrary) {
      final ids = [for (final m in _mangas.favorites()) ?m.id];
      _mangas.applyChapterFlags(ids, ChapterDefaults.read(store), ChapterDefaults.mask);
      final updated = _mangas.byId(mangaId);
      if (updated != null) state = state.copyWith(manga: updated);
    }
  }

  /// Android "Reset": this series takes the saved defaults again.
  void resetFlagsToDefault() {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null || state.manga == null) return;
    setFlags(ChapterFlags(ChapterDefaults.apply(state.flags.rawValue, ChapterDefaults.read(store))));
  }

  void setFlags(ChapterFlags flags) {
    final manga = state.manga;
    if (manga == null) return;
    _mangas.setChapterFlags(mangaId, flags.rawValue);
    final updated = _mangas.byId(mangaId);
    if (updated != null) state = state.copyWith(manga: updated);
  }

  /// Marks [chapters] read or unread (iOS `setRead`). Marked read, they go to the trackers (when "Update progress
  /// after marking as read" is on) and count as finished when only one was marked (iOS `HabitStore.finishTime`: bulk
  /// marks bring the record up to date rather than read). [removeDownloads] is J2K's "remove when marked as read",
  /// which iOS applies to "Mark all as read" and the selection's Read only.
  void setRead(List<ChapterRecord> chapters, bool read, {bool removeDownloads = false}) {
    final ids = [for (final c in chapters) ?c.id];
    if (ids.isEmpty || _db == null) return;
    _chapters.setRead(ids, read, finishedAt: read ? finishTime(markingRead: chapters.length) : null);
    _reloadChapters();
    if (!read) return;
    ref.read(detailsTrackingProvider)?.chaptersMarkedRead?.call(chapters);
    final manga = state.manga;
    if (removeDownloads && manga != null) ref.read(detailsMarkedReadProvider)?.call(chapters, manga);
  }

  /// When chapters marked read by hand count as finished (iOS `HabitStore.finishTime(markingRead:)`): one at a time
  /// does, bulk marks don't.
  static Millis? finishTime({required int markingRead}) => markingRead == 1 ? nowMillis() : null;

  void setBookmark(List<ChapterRecord> chapters, bool bookmark) {
    final ids = [for (final c in chapters) ?c.id];
    if (ids.isEmpty || _db == null) return;
    _chapters.setBookmark(ids, bookmark);
    _reloadChapters();
  }

  /// Shows a chapter write at once (Start reading, counts) rather than on the watcher's next event.
  void _reloadChapters() {
    if (state.manga == null || _db == null) return;
    state = state.copyWith(allChapters: _chapters.chaptersOf(mangaId));
  }

  /// Marks every chapter before this one (in source order) as read, as J2K's "Mark previous as read".
  void markPreviousRead(ChapterRecord chapter) =>
      setRead([for (final c in state.chapters) if (c.sourceOrder > chapter.sourceOrder && !c.read) c], true);

  void setExcludedScanlators(Set<String> excluded) {
    if (state.manga == null) return;
    final updated = _mangas.setExcludedScanlators(mangaId, excluded);
    if (updated != null) state = state.copyWith(manga: updated);
  }

  // Edit ------------------------------------------------------------------------------------------------------------

  /// The manga as the source has it, without the user's edits, for the edit sheet's "source" hints.
  MangaRecord? sourceManga() {
    final manga = state.manga;
    if (manga == null || _db == null) return null;
    final info = _mangas.customInfo(mangaId);
    return info == null ? manga : info.restoreSource(manga);
  }

  Future<void> saveEdits(MangaInfoEdit edit, CoverChange cover) async {
    if (state.manga == null) return;
    try {
      final updated = _mangas.setCustomInfo(mangaId, edit);
      if (updated != null) state = state.copyWith(manga: updated);
      final covers = ref.read(customCoversProvider);
      switch (cover) {
        case KeepCover():
          break;
        case SetCover(:final bytes):
          await covers.set(bytes is Uint8List ? bytes : Uint8List.fromList(bytes), mangaId);
          state = state.copyWith(customCover: await covers.urlOf(mangaId));
        case ResetCover():
          await covers.reset(mangaId);
          state = state.copyWith(clearCustomCover: true);
      }
      state = state.copyWith(clearError: true);
    } catch (error) {
      state = state.copyWith(error: _describe(error));
    }
  }
}

final detailsModelProvider =
    NotifierProvider.autoDispose.family<DetailsNotifier, DetailsState, MangaKey>(DetailsNotifier.new);
