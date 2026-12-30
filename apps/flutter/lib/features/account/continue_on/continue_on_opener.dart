import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../data/account/cloud_row.dart';
import '../../../data/account/continue_on.dart';
import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../data/db/records.dart';
import '../../../domain/manga.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../../details/details_screen.dart';
import '../../media_show/detail/media_playback.dart';
import '../../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../../media_show/detail/media_detail_model.dart' show installedSourceNameProvider;
import '../../media_show/detail/media_continue_hint.dart' show WatchContinueHint;
import '../../media_show/media_target.dart';
import '../../novels/novels_routes.dart';
import '../../reader/reader_args.dart';
import '../../recents/recents_logic.dart' show visibleChapters;
import '../../search/global_search_screen.dart' show openGlobalSearch;
import '../../sources/sources_catalog.dart' show SourcesTab;
import '../../sources/sources_settings_screen.dart' show SourcesSettingsScreen;
import '../../sources/migration_screens.dart';
import '../account_controller.dart';
import 'continue_on_center.dart';
import 'continue_on_widgets.dart';
import 'missing_source_sheet.dart';
import '../../../design/widgets/yorin_page_route.dart';

/// Taps on a Continue on card (iOS `ContinueOnOpening`): the reader at the other device's page, the novel reader at
/// its chapter, or the player at its position. A manga whose source is not installed here offers Install, or Find on
/// another source; a show or movie whose source is missing opens its title page, with the position kept.
///
/// The integrator provides it: `continueOnOpenerProvider.overrideWithValue(const DefaultContinueOnOpener())`.
class DefaultContinueOnOpener implements ContinueOnOpener {
  const DefaultContinueOnOpener();

  @override
  Future<void> open(BuildContext context, WidgetRef ref, ContinueOnItem item) async {
    switch (item.card.record.kind) {
      case NowPlayingKind.manga:
        await _openManga(context, ref, item);
      case NowPlayingKind.novel:
        await _openNovel(context, ref, item);
      case NowPlayingKind.media:
        await _openMedia(context, ref, item);
    }
  }

  // Manga.

  Future<void> _openManga(BuildContext context, WidgetRef ref, ContinueOnItem item) async {
    final record = item.card.record;
    final target = HandoffTarget.forRecord(record);
    if (target == null) return;
    if (ref.read(sourceByIdProvider(target.source)) == null) {
      await _missingSource(context, ref, item, target);
      return;
    }
    try {
      final found = await resolveManga(ref, target);
      if (!context.mounted) return;
      final chapters = visibleChapters(
        ref.read(chapterRepositoryProvider).chaptersOf(found.manga.id!),
        found.manga,
        keeping: found.chapter?.id,
      );
      final index = found.chapter == null ? -1 : chapters.indexWhere((c) => c.id == found.chapter!.id);
      if (index < 0) {
        Navigator.of(context).push(
          YorinPageRoute<void>(
            builder: (_) => MangaDetailsScreen(sourceId: found.manga.source, manga: found.manga.sourceManga),
          ),
        );
        return;
      }
      context.push(
        Routes.reader,
        extra: ReaderArgs(
          sourceId: found.manga.source,
          manga: found.manga.sourceManga,
          chapters: [for (final c in chapters) c.sourceChapter],
          chapterIndex: index,
          mangaId: found.manga.id,
          startPage: target.page,
        ),
      );
    } catch (_) {
      if (context.mounted) openGlobalSearch(context, target.title);
    }
  }

  /// The manga on this device (made from the record when it is new here) and the chapter the record names, fetching
  /// the source's chapter list when it isn't stored yet (iOS `Continuity.resolve`).
  static Future<({MangaRecord manga, ChapterRecord? chapter})> resolveManga(WidgetRef ref, HandoffTarget target) async {
    final mangas = ref.read(mangaRepositoryProvider);
    final chapters = ref.read(chapterRepositoryProvider);
    var manga = mangas.byUrl(target.url, target.source) ??
        mangas.networkToLocal(
          SourceManga(url: target.url, title: target.title, thumbnailUrl: target.thumbnail),
          target.source,
        );
    final wanted = target.chapterUrl;
    ChapterRecord? find() {
      if (wanted == null) return null;
      for (final c in chapters.chaptersOf(manga.id!)) {
        if (c.url == wanted) return c;
      }
      return null;
    }

    var chapter = find();
    if (chapter == null && wanted != null) {
      final source = ref.read(sourceByIdProvider(target.source))!;
      final fetched = await source.chapters(manga.sourceManga);
      manga = mangas.byId(manga.id!) ?? manga;
      chapters.syncChapters(fetched, manga);
      chapter = find();
    }
    return (manga: manga, chapter: chapter);
  }

  Future<void> _missingSource(BuildContext context, WidgetRef ref, ContinueOnItem item, HandoffTarget target) async {
    final record = item.card.record;
    final name = (record.source?.name ?? '').isEmpty ? context.l10n.accountThisSource : record.source!.name;
    final choice = await showMissingSourceSheet(
      context,
      sourceName: name,
      deviceName: item.deviceName,
      unitLabel: record.unitLabel,
      position: record.position,
    );
    if (!context.mounted) return;
    switch (choice) {
      case MissingSourceChoice.install:
        // iOS `.mangaSourcesSearch(name)`: the sources page with the source's name searched.
        await Navigator.of(context).push(
          YorinPageRoute<void>(builder: (_) => SourcesSettingsScreen(jump: SourcesTab.manga, query: name)),
        );
      case MissingSourceChoice.find:
        // The manga is made here from the record, and the migrate flow takes it from there.
        final manga = ref.read(mangaRepositoryProvider).networkToLocal(
          SourceManga(url: target.url, title: target.title, thumbnailUrl: target.thumbnail),
          target.source,
        );
        await pushMigration(context, ref, manga);
      case MissingSourceChoice.notNow || null:
        break;
    }
  }

  // Novels.

  Future<void> _openNovel(BuildContext context, WidgetRef ref, ContinueOnItem item) async {
    final record = item.card.record;
    final parsed = CloudKeys.parseNovel(record.itemKey);
    if (parsed == null) return;
    final novels = ref.read(novelRepositoryProvider);
    final novel = novels.bySource(parsed.source, parsed.url);
    final novelId = novel?.id;
    if (novelId == null) {
      openGlobalSearch(context, record.title ?? parsed.url);
      return;
    }
    final url = record.unitKey.startsWith('ch:') ? record.unitKey.substring(3) : null;
    for (final chapter in novels.chaptersOf(novelId)) {
      if (chapter.url == url && chapter.id != null) {
        context.push(NovelRoutes.reader(novelId, chapter.id!));
        return;
      }
    }
    pushNovelDetails(context, novelId);
  }

  // Media.

  Future<void> _openMedia(BuildContext context, WidgetRef ref, ContinueOnItem item) async {
    final record = item.card.record;
    final parsed = CloudKeys.parseItem(record.itemKey);
    if (parsed == null || parsed.manga) return;
    final title = record.title ?? parsed.url;
    final media = ref.read(mediaRepositoryProvider).bySource(parsed.source, parsed.url);
    if (media?.id == null) {
      // Not in this library: look for the title on the sources this device has.
      openGlobalSearch(context, title);
      return;
    }
    final offset = ref.read(accountControllerProvider).clockOffset;
    final position = item.card.positionAt(DateTime.now().millisecondsSinceEpoch + offset);
    final target = MediaTarget(
      sourceId: media!.sourceId,
      url: media.url,
      title: media.title,
      coverUrl: media.thumbnailUrl,
      kind: media.kind,
    );
    final cloudKind = CloudMediaKind.fromCode(media.kind.code);
    MediaEpisodeRecord? episode;
    for (final e in ref.read(mediaRepositoryProvider).episodesOf(media.id!)) {
      final key = CloudKeys.episode(
        kind: cloudKind,
        season: e.seasonNumber,
        mediaSeason: media.seasonNumber,
        number: e.episodeNumber,
      );
      if (key == record.unitKey) {
        episode = e;
        break;
      }
    }
    if (episode == null || episode.id == null) {
      pushTitle(context, target);
      return;
    }
    // The other device's position becomes this episode's saved one, so playing (or the title page's Where to watch,
    // when the source is missing here) continues from it.
    if (position > 0) {
      ref.read(mediaRepositoryProvider).saveProgress(
        episode.id!,
        MediaProgress(positionMs: position, durationMs: math.max(episode.durationMs, record.length)),
      );
      episode = episode.copyWith(positionMs: position, durationMs: math.max(episode.durationMs, record.length));
    }
    final custom = ref.read(streamResolversProvider).containsKey(media.sourceId);
    final host = custom ? true : await ref.read(mediaHostProvider(media.sourceId).future) != null;
    if (!context.mounted) return;
    if (!host) {
      // iOS `ContinueOnOpening`: the title page opens Where to watch for the episode, saying why.
      final original = record.source?.name ?? ref.read(installedSourceNameProvider(media.sourceId)) ?? context.l10n.accountTheSource;
      PendingPlayAsk.request = (
        sourceId: target.sourceId,
        url: target.url,
        episodeId: episode.id,
        note: context.l10n.accountSourceNotInstalledPick(original, WatchContinueHint.clock(position)),
      );
      pushTitle(context, target);
      return;
    }
    await MediaPlayback.play(context, ref, media: media, episode: episode);
  }
}

