/// The Anime hero of Modern Browse (iOS `ModernAnimeBrowseView.heroState`): trending anime with a banner, genres and
/// year over the title, Watch (finds it on your sources) and Plan to watch.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/manga.dart' show SourceManga;
import '../../browse/modern_shelves.dart' show HeroEntry, ModernHeroFeed, ModernHeroLoading, ModernHeroNone, ModernHeroReady, ShelfItem;
import '../catalog/catalog_models.dart';
import 'catalog_actions.dart';
import 'discover_model.dart';
import '../../../l10n/l10n.dart';

/// [context] must sit under a [CatalogOpener] (`BrowseModeContent.modernWrap`) for Watch and Plan to watch.
ModernHeroFeed animeModernHero(BuildContext context, WidgetRef ref) {
  final state = ref.watch(discoverModelProvider);
  final actions = CatalogActions.of(context);
  return switch (state.featured) {
    LoadPending() => const ModernHeroLoading(),
    LoadFailed() => const ModernHeroNone(),
    LoadReady(:final value) => ModernHeroReady([
        for (final media in value)
          HeroEntry(
            item: ShelfItem(
              sourceId: 0,
              manga: SourceManga(url: '${media.id}', title: media.title, thumbnailUrl: media.cover),
              subtitle: media.posterCaption,
              art: media.banner,
            ),
            eyebrow: [...media.genres.take(2), ?media.startYear?.toString()].join(' · '),
            primaryLabel: context.l10n.mediaWatch,
            primaryIcon: CupertinoIcons.play_fill,
            onPrimary: () => actions.open(media),
            secondaryLabel: context.l10n.mediaPlanToWatch,
            secondaryIcon: CupertinoIcons.plus,
            onSecondary: () => actions.addToPlan(media),
          ),
      ]),
  };
}
