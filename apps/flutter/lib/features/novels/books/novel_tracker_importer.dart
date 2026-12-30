/// The Books library's "Import from trackers" (iOS `NovelTrackerImporter` and `NovelTrackerImportSheet`): the novel
/// lists of AniList (format NOVEL), MyAnimeList (light novels and novels) and Hardcover (every shelf but Ignored). A
/// novel already in the library is only linked to the entry. Any other is added as a `novel/tracker` light novel (url
/// `anilist:<id>` or `mal:<id>`), or a book for Hardcover (url `hardcover:<id>`), in the category named after its
/// status; "Find in sources" on its page matches it to a plugin later. Nothing is removed.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/records.dart' show TrackRecord;
import '../../../data/db/repositories/novel_repository.dart';
import '../../../data/tracking/clients/anilist.dart';
import '../../../data/tracking/clients/hardcover.dart';
import '../../../data/tracking/clients/myanimelist.dart';
import '../../../data/tracking/track_storage.dart' show NovelTrackStorage;
import '../../../data/tracking/tracker_id.dart';
import '../../../data/tracking/tracking_manager.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../sources/sheet_frame.dart';
import '../../tracking/tracker_import/tracker_import_logic.dart';
import '../library/novel_components.dart';
import '../../../l10n/l10n.dart';

/// One tracker's entry for a novel: its list row (a [TrackRecord] with no novel yet) and what matching needs.
class NovelRemoteEntry {
  const NovelRemoteEntry({
    required this.tracker,
    required this.track,
    required this.title,
    this.altTitles = const [],
    this.cover,
    this.malId,
    this.year,
    required this.status,
  });

  final TrackerId tracker;
  final TrackRecord track;
  final String title;
  final List<String> altTitles;
  final String? cover;
  final int? malId;
  final int? year;
  final TrackerImportStatus status;

  int get remoteId => track.mediaId;

  /// iOS `trackerEntry`: the entry as the title matcher takes it.
  TrackerImportEntry get importEntry => TrackerImportEntry(
        tracker: tracker.id,
        kind: TrackerImportKind.manga,
        remoteId: remoteId,
        title: title,
        altTitles: altTitles,
        status: status,
        progress: track.lastChapterRead.toInt(),
        year: year,
      );
}

/// One title across trackers.
class NovelImportItem {
  NovelImportItem(this.entries);
  final Map<TrackerId, NovelRemoteEntry> entries;

  NovelRemoteEntry get main => entries[TrackerId.aniList] ?? entries.values.first;
}

/// The stored tracker status (1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read, 6 rereading) as a list.
TrackerImportStatus importStatusOfStored(int status) => switch (status) {
      2 => TrackerImportStatus.completed,
      3 => TrackerImportStatus.paused,
      4 => TrackerImportStatus.dropped,
      5 => TrackerImportStatus.planning,
      _ => TrackerImportStatus.current,
    };

abstract final class NovelTrackerImport {
  /// iOS `merge`: AniList entries first; a MyAnimeList entry joins one that has its id (`idMal`) or a matching title;
  /// Hardcover's books are their own catalogue, one item each.
  static List<NovelImportItem> merge(Map<TrackerId, List<NovelRemoteEntry>> lists) {
    final items = [for (final e in lists[TrackerId.aniList] ?? const <NovelRemoteEntry>[]) NovelImportItem({TrackerId.aniList: e})];
    for (final entry in lists[TrackerId.myAnimeList] ?? const <NovelRemoteEntry>[]) {
      final index = items.indexWhere((item) =>
          item.entries[TrackerId.myAnimeList] == null &&
          (item.main.malId == entry.remoteId ||
              TrackerImport.matchesLibraryTitle(item.main.importEntry, entry.title, entry.altTitles)));
      if (index >= 0) {
        items[index].entries[TrackerId.myAnimeList] = entry;
      } else {
        items.add(NovelImportItem({TrackerId.myAnimeList: entry}));
      }
    }
    for (final e in lists[TrackerId.hardcover] ?? const <NovelRemoteEntry>[]) {
      items.add(NovelImportItem({TrackerId.hardcover: e}));
    }
    return items;
  }

  /// iOS `externalIDs`: the ids the item carries, by key (`anilist`, `mal`, `hardcover`).
  static Map<String, String> externalIds(NovelImportItem item) {
    final ids = <String, String>{};
    final aniList = item.entries[TrackerId.aniList];
    if (aniList != null) {
      ids['anilist'] = '${aniList.remoteId}';
      if (aniList.malId != null) ids['mal'] = '${aniList.malId}';
    }
    final mal = item.entries[TrackerId.myAnimeList];
    if (mal != null) ids['mal'] = '${mal.remoteId}';
    final hardcover = item.entries[TrackerId.hardcover];
    if (hardcover != null) ids['hardcover'] = '${hardcover.remoteId}';
    return ids;
  }

  /// iOS `trackerURLs`: `anilist:<id>`, `mal:<id>`, `hardcover:<id>`, in that order.
  static List<String> trackerUrls(NovelImportItem item) => [
        for (final (tracker, prefix) in const [
          (TrackerId.aniList, 'anilist'),
          (TrackerId.myAnimeList, 'mal'),
          (TrackerId.hardcover, 'hardcover'),
        ])
          if (item.entries[tracker] case final e?) '$prefix:${e.remoteId}',
      ];

  /// iOS `findMatch`: a tracker novel with one of the urls, then a novel bound to one of the entries or carrying one
  /// of the ids, then a library title that matches.
  static LibraryNovel? findMatch(NovelImportItem item, List<LibraryNovel> library, NovelRepository repository) {
    final ids = externalIds(item);
    final urls = trackerUrls(item);
    for (final candidate in library) {
      final id = candidate.novel.id;
      if (id == null) continue;
      if (candidate.novel.sourceId == NovelIds.trackerSourceId && urls.contains(candidate.novel.url)) return candidate;
      final tracks = repository.tracksOf(id);
      for (final t in tracks) {
        final tracker = TrackerId.fromId(t.trackerId);
        if (tracker != null && item.entries[tracker]?.remoteId == t.remoteId) return candidate;
      }
      final known = repository.externalIds(id);
      if (ids.entries.any((e) => known[e.key] == e.value)) return candidate;
    }
    final entry = item.main.importEntry;
    for (final candidate in library) {
      if (TrackerImport.matchesLibraryTitle(entry, candidate.novel.title)) return candidate;
    }
    return null;
  }
}

sealed class NovelImportPhase {
  const NovelImportPhase();
}

class NovelImportIdle extends NovelImportPhase {
  const NovelImportIdle();
}

class NovelImportRunning extends NovelImportPhase {
  const NovelImportRunning(this.done, this.total);
  final int done;
  final int total;
}

class NovelImportFinished extends NovelImportPhase {
  const NovelImportFinished();
}

/// Loads a tracker's novel list. Tests replace it.
typedef NovelListLoader = Future<List<NovelRemoteEntry>> Function(TrackerId tracker);

class NovelTrackerImporter extends ChangeNotifier {
  // A private field can't be a named initializing formal.
  // ignore: prefer_initializing_formals
  NovelTrackerImporter(this._ref, {NovelListLoader? loader}) : _loader = loader;
  final Ref _ref;
  final NovelListLoader? _loader;

  NovelImportPhase phase = const NovelImportIdle();
  int added = 0;
  int linked = 0;
  final List<String> errors = [];

  List<TrackerId> get loggedIn {
    final manager = _ref.read(trackingManagerProvider.notifier);
    return [for (final t in TrackerId.novelTrackers) if (manager.isLoggedIn(t)) t];
  }

  Future<List<NovelRemoteEntry>> _list(TrackerId tracker) async {
    final loader = _loader;
    if (loader != null) return loader(tracker);
    final client = _ref.read(trackingManagerProvider.notifier).client(tracker);
    switch (tracker) {
      case TrackerId.aniList:
        return [
          for (final row in await (client as AniListClient).novelListEntries())
            NovelRemoteEntry(
              tracker: tracker,
              track: row.track,
              title: row.media.title,
              altTitles: row.media.altTitles,
              cover: row.media.cover,
              malId: row.media.malId,
              year: row.media.year,
              status: TrackerImportStatus.fromAniList(row.status) ?? importStatusOfStored(row.track.status),
            ),
        ];
      case TrackerId.myAnimeList:
        return [
          for (final row in await (client as MyAnimeListClient).novelList())
            NovelRemoteEntry(
              tracker: tracker,
              track: row.track,
              title: row.media.title,
              altTitles: row.media.altTitles,
              cover: row.media.cover,
              year: row.media.year,
              status: TrackerImportStatus.fromMyAnimeList(row.status) ?? importStatusOfStored(row.track.status),
            ),
        ];
      case TrackerId.hardcover:
        return [
          for (final track in await (client as HardcoverClient).list())
            NovelRemoteEntry(tracker: tracker, track: track, title: track.title, status: importStatusOfStored(track.status)),
        ];
      default:
        throw currentL10n().novelsTrackerImportUnsupported;
    }
  }

  Future<void> run() async {
    added = 0;
    linked = 0;
    errors.clear();
    phase = const NovelImportRunning(0, 0);
    notifyListeners();
    final lists = <TrackerId, List<NovelRemoteEntry>>{};
    for (final tracker in loggedIn) {
      try {
        lists[tracker] = await _list(tracker);
      } catch (e) {
        errors.add('${tracker.title}: $e');
      }
    }
    final items = NovelTrackerImport.merge(lists);
    phase = NovelImportRunning(0, items.length);
    notifyListeners();
    final repository = _ref.read(novelRepositoryProvider);
    final library = [...repository.library()];
    final categories = <String, int>{};
    for (final (index, item) in items.indexed) {
      try {
        final match = NovelTrackerImport.findMatch(item, library, repository);
        if (match != null) {
          final id = match.novel.id;
          if (id != null) _bind(item, id, repository);
          linked++;
        } else if (_add(item, categories, repository) case final created?) {
          library.add(created);
          added++;
        }
      } catch (e) {
        errors.add('${item.main.title}: $e');
      }
      phase = NovelImportRunning(index + 1, items.length);
      notifyListeners();
    }
    _ref.invalidate(novelTracksProvider);
    phase = const NovelImportFinished();
    notifyListeners();
  }

  void _bind(NovelImportItem item, int novelId, NovelRepository repository) {
    final bound = {for (final t in repository.tracksOf(novelId)) t.trackerId};
    for (final MapEntry(key: tracker, value: entry) in item.entries.entries) {
      if (bound.contains(tracker.id)) continue;
      repository.saveTrack(NovelTrackStorage.fromTrack(entry.track.copyWith(mangaId: novelId)));
    }
    final known = repository.externalIds(novelId);
    // The novel's own ids win.
    repository.setExternalIds(novelId, {...NovelTrackerImport.externalIds(item), ...known});
  }

  LibraryNovel? _add(NovelImportItem item, Map<String, int> categories, NovelRepository repository) {
    final urls = NovelTrackerImport.trackerUrls(item);
    if (urls.isEmpty) return null;
    final kind = item.entries.containsKey(TrackerId.hardcover) ? NovelKind.book : NovelKind.light;
    final cover = [for (final e in item.entries.values) ?e.cover].firstOrNull;
    final stored = repository.networkToLocal(
      NovelRecord(kind: kind, sourceId: NovelIds.trackerSourceId, url: urls.first, title: item.main.title, coverUrl: cover),
    );
    final novelId = stored.id;
    if (novelId == null) return null;
    final name = item.main.status.category(TrackerImportKind.manga);
    final categoryId = categories[name] ??
        repository.categories().where((c) => c.name == name).firstOrNull?.id ??
        repository.createCategory(name).id ??
        0;
    categories[name] = categoryId;
    repository.setFavorite(novelId, true, categories: [categoryId]);
    _bind(item, novelId, repository);
    return repository.library().where((l) => l.novel.id == novelId).firstOrNull;
  }
}

final novelTrackerImporterProvider = Provider.autoDispose<NovelTrackerImporter>((ref) {
  final importer = NovelTrackerImporter(ref);
  ref.onDispose(importer.dispose);
  return importer;
});

/// iOS `NovelTrackerImportSheet`, from the Books library's options menu.
Future<void> showNovelTrackerImportSheet(BuildContext context) => showSourcesSheet<void>(
      context,
      title: context.l10n.novelsTrackerImportTitle,
      heightFactor: 0.92,
      builder: (_) => const NovelTrackerImportSheet(),
    );

class NovelTrackerImportSheet extends ConsumerWidget {
  const NovelTrackerImportSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final importer = ref.watch(novelTrackerImporterProvider);
    ref.watch(trackingManagerProvider);
    return ListenableBuilder(
      listenable: importer,
      builder: (context, _) {
        final palette = context.palette;
        final l10n = context.l10n;
        final loggedIn = importer.loggedIn;
        Widget padded(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11), child: child);
        Widget labeled(String label, int value) => padded(Row(children: [
              Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
              Text('$value', style: IosType.body.copyWith(color: palette.secondaryText)),
            ]));
        return ListView(
          padding: EdgeInsets.only(top: Spacing.l, bottom: MediaQuery.paddingOf(context).bottom + Spacing.xl),
          children: [
            switch (importer.phase) {
              NovelImportIdle() => GroupedSection(children: [
                  if (loggedIn.isEmpty)
                    padded(Text(
                      l10n.novelsTrackerImportLogIn,
                      style: IosType.body.copyWith(color: context.novelsMuted),
                    ))
                  else ...[
                    padded(Text(
                      l10n.novelsTrackerImportExplain(loggedIn.map((t) => t.title).reduce(l10n.novelsDetailsListAnd)),
                      style: IosType.body.copyWith(color: palette.onSurface),
                    )),
                    Semantics(
                      identifier: 'novel-import-trackers',
                      child: PressableRow(
                        onTap: importer.run,
                        child: Text(l10n.novelsTrackerImportRun, style: IosType.body.copyWith(color: palette.primary)),
                      ),
                    ),
                  ],
                ]),
              NovelImportRunning(:final done, :final total) => GroupedSection(children: [
                  padded(ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: Stack(children: [
                        Positioned.fill(child: ColoredBox(color: palette.onSurface.withValues(alpha: 0.12))),
                        FractionallySizedBox(
                          widthFactor: (done / (total < 1 ? 1 : total)).clamp(0.0, 1.0),
                          child: ColoredBox(color: palette.primary),
                        ),
                      ]),
                    ),
                  )),
                ]),
              NovelImportFinished() => GroupedSection(header: l10n.novelsTrackerImportDone, children: [
                  labeled(l10n.novelsTrackerImportAdded, importer.added),
                  labeled(l10n.novelsTrackerImportLinked, importer.linked),
                ]),
            },
            if (importer.errors.isNotEmpty)
              GroupedSection(header: l10n.novelsTrackerImportProblems, children: [
                for (final e in importer.errors) padded(Text(e, style: IosType.footnote.copyWith(color: palette.onSurface))),
              ]),
          ],
        );
      },
    );
  }
}
