/// Writes Stremio items into the media tables, as the tracker import does: `series/tt...` and `movie/tt...` Stremio
/// items (episodes from Cinemeta's video list when progress is imported), `kitsu:` ids as AniList-backed anime through
/// ani.zip's Kitsu mapping, add-ons through the hub's install path. One bad item never stops the run (port of
/// `StremioImportWorker.swift`).
library;

import 'dart:convert';

import '../../../data/db/media_records.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../domain/media/media_http.dart';
import '../../../sources/runtime/source_ids.dart';
import '../core/stremio_library.dart';
import '../core/stremio_manifest.dart';
import '../core/stremio_models.dart';
import '../data/stremio_entry_store.dart';
import '../data/stremio_hub.dart';
import 'stremio_account_client.dart';
import 'stremio_import_rules.dart';

class StremioImportResult {
  int added = 0;
  int alreadyThere = 0;
  int episodesWatched = 0;
  int resumePoints = 0;
  int addonsAdded = 0;
  int addonsSkipped = 0;
  List<String> skippedTitles = [];
}

class StremioImportWorker {
  StremioImportWorker({required this.repo, required this.hub, required this.http, required this.options});

  final MediaRepository repo;
  final StremioHubNotifier hub;
  final MediaHttp http;
  final ImportOptions options;

  /// Anime whose Kitsu id maps to nothing Yorin can use.
  final unmapped = <String>[];

  static final int anilistSourceId = md5SourceId('anilist/anime/1');

  Future<void> apply(StremioFetchedItem fetched, StremioImportResult output) async {
    final entry = fetched.item.entry;
    if (entry == null) return;
    // History-only titles (Continue watching) are not in the library: only their progress comes over.
    final inLibrary = fetched.item is ImportLibraryItem;
    if (entry.kind == ImportKind.anime) {
      await _applyAnime(entry, inLibrary, output);
    } else {
      await _applyTitle(entry, inLibrary, output);
    }
  }

  // Movies and shows

  Future<void> _applyTitle(ImportEntry entry, bool isLibrary, StremioImportResult output) async {
    final url = entry.stremioUrl;
    if (url == null) return;
    var existing = repo.bySource(StremioLibrary.sourceId, url);
    if (existing == null && entry.imdbId != null) {
      existing = repo.byExternalId('imdb', entry.imdbId!).firstOrNull;
    }
    final wantsProgress = options.progress && (entry.watched == true || entry.watchedField != null || entry.resume != null);
    final meta = wantsProgress ? await hub.meta(type: entry.stremioType, id: entry.imdbId ?? '') : null;
    final videos = meta == null ? const <ImportVideo>[] : videosOf(meta);
    final watchedIds = entry.watchedField == null ? const <String>[] : (StremioImportRules.decodeWatched(entry.watchedField!, videos) ?? const []);
    final local = _localState(existing);
    final imported = ImportImported(
      inLibrary: isLibrary,
      watched: entry.watched,
      watchedVideoIds: watchedIds.toSet(),
      resume: entry.resume,
      lastWatched: entry.lastWatched,
      mtime: entry.mtime,
    );
    final merge = StremioImportRules.merge(local: local, imported: imported, options: options);
    final target = merge.result;
    if ((merge.action != ImportAction.added && merge.action != ImportAction.updated) || target == null) {
      if (merge.action == ImportAction.alreadyThere) output.alreadyThere += 1;
      return;
    }
    try {
      final record = _ensureRecord(entry, existing, meta);
      final mediaId = record.id;
      if (mediaId == null) return;
      if (target.inLibrary && !record.favorite) repo.setFavorite(mediaId, true);
      final counts = _applyProgress(target, mediaId, local, entry.stremioType);
      output.episodesWatched += counts.watched;
      output.resumePoints += counts.resumed;
      if (merge.action == ImportAction.added) {
        output.added += isLibrary ? 1 : 0;
      } else {
        output.alreadyThere += 1;
      }
    } catch (_) {
      // One bad item never stops the import.
    }
  }

  /// The stored title: filled from the meta when there is one, else a bare Stremio item like the tracker import's.
  MediaRecord _ensureRecord(ImportEntry entry, MediaRecord? existing, StremioMeta? meta) {
    final kind = entry.stremioType == 'movie' ? MediaKind.movie : MediaKind.tv;
    final url = entry.stremioUrl ?? '';
    if (meta != null) return StremioEntryStore.store(repo, meta, url: url, coverUrl: entry.poster).media;
    if (existing != null) return existing;
    final record = StremioEntryStore.storeBare(repo, kind: kind, url: url, title: entry.title, poster: entry.poster, year: entry.year);
    final id = record.id;
    if (entry.imdbId != null && id != null) repo.setExternalIds(id, {'imdb': entry.imdbId!});
    return record;
  }

  ({int watched, int resumed}) _applyProgress(ImportLocal target, int mediaId, ImportLocal? local, String stremioType) {
    final episodes = repo.episodesOf(mediaId);
    int? episodeId(String videoId) {
      final url = StremioRef(stremioType, videoId).url;
      return episodes.where((e) => e.url == url).firstOrNull?.id;
    }

    final newlySeen = <int>[];
    for (final videoId in target.watchedVideoIds.difference(local?.watchedVideoIds ?? const {})) {
      final id = episodeId(videoId);
      if (id != null) newlySeen.add(id);
    }
    if (target.watched && local?.watched != true && stremioType == 'movie' && episodes.isNotEmpty) {
      final first = episodes.first.id;
      if (first != null) newlySeen.add(first);
    }
    if (newlySeen.isNotEmpty) repo.setSeen(newlySeen, true);
    var resumed = 0;
    final resume = target.resume;
    if (resume != null && resume != local?.resume) {
      final id = episodeId(resume.videoId);
      final episode = id == null ? null : episodes.where((e) => e.id == id).firstOrNull;
      if (id != null && !newlySeen.contains(id) && episode?.seen != true) {
        repo.saveProgress(
          id,
          MediaProgress(positionMs: resume.positionMs, durationMs: resume.durationMs ?? 0),
          at: resume.lastWatched ?? DateTime.now().millisecondsSinceEpoch,
        );
        resumed = 1;
      }
    }
    return (watched: newlySeen.length, resumed: resumed);
  }

  /// The title as Yorin has it, for the merge rules.
  ImportLocal? _localState(MediaRecord? record) {
    final mediaId = record?.id;
    if (record == null || mediaId == null) return null;
    final episodes = repo.episodesOf(mediaId);
    final isMovie = record.kind == MediaKind.movie;
    final seen = <String>{};
    for (final episode in episodes) {
      if (!episode.seen) continue;
      final ref = StremioRef.parse(episode.url);
      if (ref != null) seen.add(ref.id);
    }
    final started = [for (final e in episodes) if (!e.seen && e.positionMs > 0) e];
    final stamps = repo.lastSeen([for (final e in started) ?e.id]);
    MediaEpisodeRecord? latest;
    for (final e in started) {
      if (latest == null || (stamps[e.id] ?? 0) > (stamps[latest.id] ?? 0)) latest = e;
    }
    LocalResume? resume;
    if (latest != null) {
      final ref = StremioRef.parse(latest.url);
      if (ref != null) {
        resume = LocalResume(
          videoId: ref.id,
          positionMs: latest.positionMs,
          durationMs: latest.durationMs > 0 ? latest.durationMs : null,
          lastWatched: stamps[latest.id],
        );
      }
    }
    return ImportLocal(
      inLibrary: record.favorite,
      watched: isMovie && seen.isNotEmpty,
      watchedVideoIds: isMovie ? const {} : seen,
      resume: resume,
    );
  }

  /// A Cinemeta video list as the watched bitfield's rules read it.
  static List<ImportVideo> videosOf(StremioMeta meta) => [
    for (final v in meta.videos)
      ImportVideo(
        id: v.id,
        season: v.season,
        episode: v.episode,
        released: v.releasedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(v.releasedMs!, isUtc: true).toIso8601String(),
      ),
  ];

  // Anime

  Future<void> _applyAnime(ImportEntry entry, bool inLibrary, StremioImportResult output) async {
    final kitsu = entry.kitsuId;
    if (!options.library || !inLibrary || kitsu == null) return;
    final (mediaId, anilist) = await _findAnime(kitsu);
    ImportLocal? local;
    final record = mediaId == null ? null : repo.byId(mediaId);
    if (record != null) local = ImportLocal(inLibrary: record.favorite, watched: false);
    final imported = ImportImported(inLibrary: true, mtime: entry.mtime);
    final merge = StremioImportRules.merge(local: local, imported: imported, options: options);
    switch (merge.action) {
      case ImportAction.alreadyThere || ImportAction.updated:
        output.alreadyThere += 1;
        if (mediaId != null && local?.inLibrary == false) repo.setFavorite(mediaId, true);
      case ImportAction.added:
        var created = false;
        if (anilist != null) {
          try {
            _createAnime(entry, kitsu, anilist);
            created = true;
          } catch (_) {}
        }
        if (created) {
          output.added += 1;
        } else {
          unmapped.add(entry.title);
        }
      default:
        break;
    }
  }

  /// The anime already in the library for a Kitsu id (directly, or through its AniList id from ani.zip's mapping), and
  /// the AniList id when there is one.
  Future<(int?, int?)> _findAnime(int kitsu) async {
    final direct = repo.byExternalId('kitsu', '$kitsu').firstOrNull?.id;
    if (direct != null) return (direct, null);
    final anilist = await _aniZipAnilist(kitsu);
    if (anilist == null) return (null, null);
    return (repo.byExternalId('anilist', '$anilist').firstOrNull?.id, anilist);
  }

  Future<int?> _aniZipAnilist(int kitsu) async {
    try {
      final response = await http.get('https://api.ani.zip/mappings?kitsu_id=$kitsu', headers: const {'Accept': 'application/json'});
      if (response.status != 200) return null;
      final root = jsonDecode(response.text);
      final mappings = root is Map ? root['mappings'] : null;
      final id = mappings is Map ? mappings['anilist_id'] : null;
      return id is num ? id.toInt() : int.tryParse('$id');
    } catch (_) {
      return null;
    }
  }

  /// An AniList-backed anime, as the tracker import makes them, in the library with no category.
  void _createAnime(ImportEntry entry, int kitsu, int anilist) {
    final stored = repo.networkToLocal(
      MediaRecord(
        kind: MediaKind.anime,
        sourceId: anilistSourceId,
        url: 'anime/$anilist',
        title: entry.title,
        thumbnailUrl: entry.poster,
        year: entry.year,
      ),
    );
    final id = stored.id;
    if (id == null) throw const StremioApiError('No id');
    repo.setExternalIds(id, {'anilist': '$anilist', 'kitsu': '$kitsu'});
    if (!stored.favorite) repo.setFavorite(id, true);
  }

  // Add-ons

  /// Installs the plan's add-ons like pasted manifest links (configured URLs go to the secret store); returns how many
  /// went in.
  Future<int> install(ImportAddonPlan plan, Map<String, Object?> collection) async {
    final list = collection['addons'];
    var added = 0;
    for (final addon in plan.add) {
      Object? raw;
      for (final item in list is List ? list : const []) {
        if (item is Map && item['transportUrl'] == addon.url) {
          raw = item['manifest'];
          break;
        }
      }
      if (raw == null) continue;
      final manifest = StremioManifest.parse(utf8.encode(jsonEncode(raw)));
      if (manifest == null) continue;
      try {
        await hub.install(StremioAddonPreview(url: addon.url, manifest: manifest));
        added += 1;
      } catch (_) {
        continue;
      }
    }
    return added;
  }
}
