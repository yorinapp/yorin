/// Turns the app's titles into [TvItem]s whose actions open or play them (Android `TvItems`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../l10n/l10n.dart';
import '../media_show/catalog/catalog_models.dart';
import '../media_show/detail/episode_display.dart' show ResumeLogic;
import '../media_show/detail/media_playback.dart';
import '../media_show/discover/catalog_actions.dart';
import '../media_show/library/media_library_slivers.dart' show mediaTargetOf;
import '../media_show/media_show_paths.dart';
import '../media_show/media_target.dart';
import '../search/search_hit.dart';
import '../search/search_navigation.dart';
import '../stremio/core/stremio_models.dart';
import '../stremio/data/anime_detect_store.dart';
import '../stremio/data/stremio_entry_store.dart';
import '../stremio/ui/tv_discover_model.dart' show TvDiscoverText;
import 'tv_models.dart';
import 'tv_panels.dart';
import 'tv_rules.dart';
import 'tv_state.dart';

const _animeAccent = Color(0xFFFF375F);
const _showsAccent = Color(0xFFBF5AF2);

Color? _accentOf(MediaKind kind) {
  final value = TvRules.accentValue(kind);
  return value == null ? null : Color(value);
}

class TvItems {
  TvItems(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  /// The menu of a Continue watching card (held OK): its page, or removing it from the row.
  Future<void> continueMenu(MediaHistoryItem item) async {
    final choice = await showTvChoicePanel<String>(
      context,
      title: item.media.title,
      choices: [('open', context.l10n.tvOpenPage), ('remove', context.l10n.tvRemoveFromContinue)],
    );
    if (choice == 'open') {
      openTitle(mediaTargetOf(item.media));
    } else if (choice == 'remove' && item.media.id != null) {
      ref.read(tvContinueHiddenProvider.notifier).hide(item.media.id!);
    }
  }

  void openTitle(MediaTarget target) {
    if (context.mounted) unawaited(context.push(MediaShowPaths.detail, extra: target));
  }

  /// Plays where the user left off; the page instead when that fails (source gone, nothing stored yet).
  Future<void> resume(LibraryMedia entry) async {
    final episodes = ref.read(mediaRepositoryProvider).episodesOf(entry.id);
    final episode = ResumeLogic.resumeEpisode(episodes);
    if (episode == null || !context.mounted) return openTitle(mediaTargetOf(entry.media));
    await MediaPlayback.play(context, ref, media: entry.media, episode: episode);
  }

  /// A library title: opens its page; the hero also offers Play.
  TvItem library(LibraryMedia entry, {String? eyebrow}) {
    final media = entry.media;
    final started = entry.seen > 0 && entry.seen < entry.totalEpisodes;
    return TvItem(
      key: 'media:${entry.id}',
      title: media.title,
      image: media.thumbnailUrl,
      backdrop: media.backgroundUrl,
      meta: TvRules.meta([media.year?.toString(), (media.genre ?? '').split(',').take(3).join(', ')]),
      description: media.description == null ? null : TvRules.plainText(media.description!),
      progress: started ? entry.seen / entry.totalEpisodes : null,
      accent: _accentOf(media.kind),
      eyebrow: eyebrow,
      onPlay: entry.totalEpisodes > 0 ? () => unawaited(resume(entry)) : null,
      onSelect: () => openTitle(mediaTargetOf(media)),
    );
  }

  /// A Continue watching card: plays right away; held OK offers its page and removing it from the row.
  TvItem continuing(MediaHistoryItem item) {
    final episode = item.episode;
    final media = item.media;
    return TvItem(
      key: 'continue:${media.id}',
      title: media.title,
      image: episode.previewUrl ?? media.backgroundUrl ?? media.thumbnailUrl,
      backdrop: media.backgroundUrl,
      meta: TvRules.meta([
        MediaPlayback.episodeNumberText(episode),
        TvRules.remaining(episode.positionMs, episode.durationMs, context.l10n),
      ]),
      progress: episode.durationMs > 0 ? episode.positionMs / episode.durationMs : null,
      accent: _accentOf(media.kind),
      onLongSelect: () => unawaited(continueMenu(item)),
      onSelect: () => unawaited(MediaPlayback.resume(context, ref, item, askOnPage: false)),
    );
  }

  /// An AniList title; it finds a source to play, else opens its info page.
  TvItem catalog(CatalogMedia media, {String? eyebrow}) => TvItem(
        key: 'anilist:${media.id}',
        title: media.title,
        image: media.cover,
        backdrop: media.banner,
        meta: TvRules.meta([
          media.startYear?.toString(),
          media.format?.replaceAll('_', ' '),
          media.averageScore == null ? null : '★ ${(media.averageScore! / 10).toStringAsFixed(1)}',
          media.genres.take(2).join(', '),
        ]),
        description: media.description == null ? null : TvRules.plainText(media.description!),
        accent: _animeAccent,
        eyebrow: eyebrow,
        onSelect: () => CatalogActions.of(context).open(media),
      );

  /// A Stremio add-on title (Cinemeta and the others).
  TvItem stremio(StremioMetaPreview item, {String? eyebrow}) {
    final imdb = item.id.startsWith('tt') ? item.id.split(':').first : null;
    final anime = ref.read(animeDetectStoreProvider).isAnime(imdb);
    return TvItem(
      key: 'stremio:${item.type}:${item.id}',
      title: item.name,
      image: item.poster,
      backdrop: item.background,
      meta: TvRules.meta([
        TvDiscoverText.caption(item, isAnime: anime),
        item.genres.take(2).join(', '),
      ]),
      description: item.description,
      accent: anime ? _animeAccent : _showsAccent,
      eyebrow: eyebrow,
      onSelect: () => openTitle(StremioEntryStore.targetOf(item)),
    );
  }

  /// A manga of the library: its details, then the reader.
  TvItem manga(LibraryManga item) {
    final manga = item.manga;
    return TvItem(
      key: 'manga:${manga.id}',
      title: manga.title,
      image: manga.thumbnailUrl,
      badge: item.unread > 0 ? '${item.unread}' : null,
      onSelect: () {
        if (context.mounted) unawaited(context.push(Routes.manga(manga.source), extra: manga.sourceManga));
      },
    );
  }

  /// A search result of any kind: what it opens is the hit's own business.
  TvItem hit(SearchHit hit) => TvItem(
        key: 'hit:${hit.id}',
        title: hit.title,
        image: hit.cover,
        meta: hit.subtitle,
        onSelect: () {
          if (context.mounted) openSearchHit(context, hit);
        },
      );
}
