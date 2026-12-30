/// "Track your library" for Movies & TV: Trakt's watched shows and watchlist, Simkl's Watching and Plan to watch,
/// each added as a Stremio item (`series/tt...` / `movie/tt...`, keyed by its IMDb id) and linked to the tracker
/// entry; the tracker pull then fills in the progress. Entries without an IMDb id are skipped. Port of
/// `TV/TVListImport.swift`.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../settings/widgets/settings_controls.dart' show SettingsPickerRow;
import '../settings/widgets/settings_group.dart';
import 'media_tracking_providers.dart';
import 'simkl_client.dart';
import 'tracker_models.dart';
import 'trakt_client.dart';
import '../../l10n/l10n.dart';

/// The Stremio source's id in `media.source_id` (`MediaRecord.stremioSourceID`).
const stremioSourceId = 8425771932667600381;

/// One entry to import, from either tracker.
class TvImportItem {
  const TvImportItem({
    required this.tracker,
    required this.remoteId,
    required this.kind,
    required this.title,
    required this.imdbId,
    required this.status,
  });

  final MediaTracker tracker;
  final int remoteId;
  final MediaKind kind;
  final String title;
  final String imdbId;
  final AnimeStatus status;

  String get stremioUrl => '${kind == MediaKind.movie ? 'movie' : 'series'}/$imdbId';
}

class TvListImporter extends ChangeNotifier {
  bool running = false;
  int added = 0;
  int alreadyThere = 0;
  int skipped = 0;
  bool finished = false;
  String? error;

  Future<void> start(MediaTracker tracker, {required Future<TraktClient> trakt, required Future<SimklClient> simkl, required MediaRepository media, required Future<void> Function(int mediaId) pull, required void Function(int mediaId, MediaTracker tracker) markSynced}) async {
    if (running) return;
    running = true;
    finished = false;
    error = null;
    added = 0;
    alreadyThere = 0;
    skipped = 0;
    notifyListeners();
    try {
      final (found, skip) = await items(tracker, trakt: await trakt, simkl: await simkl);
      skipped = skip;
      final mediaIds = <int>[];
      for (final item in found) {
        final result = add(item, media, markSynced);
        if (result == null) continue;
        mediaIds.add(result.$1);
        result.$2 ? alreadyThere++ : added++;
      }
      for (final id in mediaIds) {
        await pull(id);
      }
    } on Object catch (e) {
      error = e.toString();
    } finally {
      running = false;
      finished = true;
      notifyListeners();
    }
  }

  /// The tracker's list as importable items (with an IMDb id) and how many had none.
  static Future<(List<TvImportItem>, int)> items(
    MediaTracker tracker, {
    required TraktClient trakt,
    required SimklClient simkl,
  }) async {
    final found = <TvImportItem>[];
    var skipped = 0;
    if (tracker == MediaTracker.trakt) {
      for (final row in await trakt.importList()) {
        final imdb = row.item.ids['imdb'];
        if (imdb == null || !imdb.startsWith('tt')) {
          skipped++;
          continue;
        }
        found.add(TvImportItem(
          tracker: tracker,
          remoteId: row.item.traktId,
          kind: row.item.kind,
          title: row.item.title,
          imdbId: imdb,
          status: row.status,
        ));
      }
    } else {
      for (final item in await simkl.importList()) {
        final imdb = item.ids['imdb'];
        if (imdb == null || !imdb.startsWith('tt')) {
          skipped++;
          continue;
        }
        found.add(TvImportItem(
          tracker: tracker,
          remoteId: item.simklId,
          kind: item.kind,
          title: item.title,
          imdbId: imdb,
          status: item.status,
        ));
      }
    }
    return (found, skipped);
  }

  /// Adds and links one entry; returns its media id and whether it was in the library already. Also used by
  /// "Import from trackers" (iOS `TVListImporter.add`).
  static (int, bool)? add(TvImportItem item, MediaRepository media, void Function(int, MediaTracker) markSynced) {
    final stored = media.networkToLocal(
      MediaRecord(kind: item.kind, sourceId: stremioSourceId, url: item.stremioUrl, title: item.title),
    );
    final mediaId = stored.id;
    if (mediaId == null) return null;
    final existed = stored.favorite;
    if (!existed) media.setFavorite(mediaId, true);
    media.setExternalIds(mediaId, {'imdb': item.imdbId, item.tracker.externalIdKey: '${item.remoteId}'});
    final existing = media.tracksOf(mediaId);
    if (existing.any((t) => t.trackerId == item.tracker.id)) return (mediaId, existed);
    media.saveTrack(MediaTrackRecord(
      mediaId: mediaId,
      trackerId: item.tracker.id,
      remoteId: item.remoteId,
      title: item.title,
      status: item.status.value,
      totalEpisodes: item.kind == MediaKind.movie ? 1 : 0,
      remoteUrl: item.tracker == MediaTracker.trakt
          ? TraktRequests.webUrl(item.kind, '${item.remoteId}')
          : SimklRequests.webUrl(item.kind, item.remoteId),
    ));
    markSynced(mediaId, item.tracker);
    return (mediaId, existed);
  }
}

final tvListImporterProvider = Provider<TvListImporter>((ref) {
  final importer = TvListImporter();
  ref.onDispose(importer.dispose);
  return importer;
});

/// The Movies & TV half of "Track your library".
class TvListImportSections extends ConsumerStatefulWidget {
  const TvListImportSections({super.key});

  @override
  ConsumerState<TvListImportSections> createState() => _TvListImportSectionsState();
}

class _TvListImportSectionsState extends ConsumerState<TvListImportSections> {
  MediaTracker? _tracker;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final manager = ref.watch(mediaTrackingManagerProvider);
    ref.watch(mediaTrackingRevisionProvider);
    final importer = ref.watch(tvListImporterProvider);
    final trackers = manager == null ? <MediaTracker>[] : MediaTracker.tvTrackers.where(manager.service.isLoggedIn).toList();
    if (trackers.isEmpty) {
      return SettingsGroup(
        hasLeading: false,
        header: context.l10n.mediaModeMoviesTv,
        children: [_Note(context.l10n.mediaImportTvLogIn)],
      );
    }
    final tracker = _tracker != null && trackers.contains(_tracker) ? _tracker! : trackers.first;
    return ListenableBuilder(
      listenable: importer,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            hasLeading: false,
            header: context.l10n.mediaModeMoviesTv,
            footer: context.l10n.mediaImportTvFooter,
            children: [
              if (trackers.length > 1)
                // A menu `Picker` (`TVListImport.swift:151`).
                SettingsPickerRow<MediaTracker>(
                  title: context.l10n.mediaImportFrom,
                  value: tracker,
                  options: [for (final t in trackers) (t, t.title)],
                  onChanged: (picked) => setState(() => _tracker = picked),
                ),
              if (importer.running)
                Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Row(children: [const CupertinoActivityIndicator(), const SizedBox(width: 8), Text(context.l10n.mediaImportingEllipsis)]),
                )
              else
                SettingsRow(
                  title: context.l10n.mediaImportMoviesShows,
                  icon: CupertinoIcons.arrow_down_doc,
                  chevron: false,
                  onTap: () => unawaited(importer.start(
                    tracker,
                    trakt: ref.read(traktClientProvider.future),
                    simkl: ref.read(simklClientProvider.future),
                    media: ref.read(mediaRepositoryProvider),
                    pull: (id) => manager!.pull(id, interactive: false, force: true),
                    markSynced: (id, t) {
                      manager!.markSynced(id, t.id);
                      manager.bump();
                    },
                  )),
                ),
            ],
          ),
          if (importer.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.xl, vertical: Spacing.s),
              child: Text(importer.error!, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed)),
            ),
          if (importer.finished && importer.error == null)
            SettingsGroup(
              hasLeading: false,
              header: context.l10n.mediaImportDoneHeader,
              children: [
                _Stat(context.l10n.mediaImportAdded, '${importer.added}', palette.onSurface),
                _Stat(context.l10n.mediaImportAlreadyInLibrary, '${importer.alreadyThere}', palette.onSurface),
                if (importer.skipped > 0) _Stat(context.l10n.mediaImportNoImdbSkipped, '${importer.skipped}', palette.onSurface),
              ],
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Spacing.l),
        child: Text(text, style: IosType.body.copyWith(color: context.palette.secondaryText)),
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Row(
          children: [
            Expanded(child: Text(label, style: IosType.body.copyWith(color: color))),
            Text(value, style: IosType.body.copyWith(color: context.palette.secondaryText)),
          ],
        ),
      );
}

