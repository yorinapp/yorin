/// A title none of the installed sources has: AniList's page in the show page's look, without episodes (port of
/// `App/MediaShow/AniListInfoView.swift`). "Open on AniList", then Cast · Relations · Details.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/glass.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../catalog/catalog_providers.dart';
import '../media_target.dart';
import '../show/anilist_show.dart';
import '../show/show_info.dart';
import '../show/show_parts.dart';
import '../show/show_scaffold.dart';
import '../show/show_tabs.dart';
import 'media_detail_model.dart' show showInfoStoreProvider;
import 'media_detail_screen.dart' show pushTitle;
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

class AniListInfoScreen extends ConsumerStatefulWidget {
  const AniListInfoScreen({super.key, required this.anilistId, required this.title, this.cover});

  final int anilistId;
  final String title;
  final String? cover;

  /// Cast when AniList lists characters, Relations when there are any, then Details.
  static List<String> tabsFor(ShowInfo? info) => [
        if (info?.anilist?.characters.isNotEmpty ?? false) 'Cast',
        if (info?.relations.isNotEmpty ?? false) 'Relations',
        'Details',
      ];

  @override
  ConsumerState<AniListInfoScreen> createState() => _AniListInfoScreenState();
}

class _AniListInfoScreenState extends ConsumerState<AniListInfoScreen> {
  ShowInfo? _info;
  String _tab = 'Details';
  int? _resolving;

  AniListShow? get _show => _info?.anilist;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    ShowInfo? info;
    try {
      info = await ref.read(showInfoStoreProvider).anime(anilistId: widget.anilistId);
    } on Object {
      info = const ShowInfo();
    }
    if (mounted) setState(() => _info = info);
  }

  String get _webUrl => _show?.webUrl ?? 'https://anilist.co/anime/${widget.anilistId}';

  void _openOnAniList() => unawaited(launchUrl(Uri.parse(_webUrl), mode: LaunchMode.externalApplication));

  Future<void> _open(ShowRelation relation) async {
    HapticFeedback.mediumImpact();
    setState(() => _resolving = relation.anilistId);
    try {
      final sources = ref.read(animeSourcesProvider);
      final match = await RelationFinder.find(relation, [for (final s in sources) (id: s.id, search: s.search)]);
      if (!mounted) return;
      if (match != null) {
        pushTitle(
          context,
          MediaTarget(sourceId: match.sourceId, url: match.item.url, title: match.item.title, coverUrl: match.item.cover),
        );
      } else {
        pushAniListInfo(context, id: relation.anilistId, title: relation.title, cover: relation.cover);
      }
    } finally {
      if (mounted) setState(() => _resolving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final show = _show;
    final cover = show?.cover ?? widget.cover;
    final tabs = AniListInfoScreen.tabsFor(_info);
    final tab = tabs.contains(_tab) ? _tab : tabs.last;
    final accent = ShowKind.anime.accent;
    final themed = Palette(
      primary: accent,
      secondary: accent,
      onPrimary: ShowKind.anime.onAccent,
      background: palette.background,
      onSurface: palette.onSurface,
    );
    final more = YorinMenuButton(
      semanticLabel: context.l10n.mediaMore,
      alignEnd: true,
      entries: () => [
        YorinMenuAction(label: context.l10n.mediaOpenInBrowser, icon: CupertinoIcons.compass, symbol: 'safari', onTap: _openOnAniList),
      ],
      child: SizedBox(
        width: 48,
        height: NavBarMetrics.button,
        child: Center(child: Icon(CupertinoIcons.ellipsis_circle, size: 24, color: palette.onSurface)),
      ),
    );
    return YorinTheme(
      palette: themed,
      dark: context.isDark,
      child: CupertinoTheme(
        data: CupertinoTheme.of(context).copyWith(primaryColor: accent, primaryContrastingColor: ShowKind.anime.onAccent),
        child: Stack(children: [
          ShowScaffold(
            title: show?.englishTitle ?? show?.title ?? widget.title,
            hero: ShowHero(ShowHeroStyle.blurred, show?.banner ?? cover, seed: widget.title),
            tabs: tabs,
            selected: tab,
            onSelect: (t) => setState(() => _tab = t),
            trailing: SizedBox.square(
              dimension: NavBarMetrics.button,
              child: LiquidGlass(shape: const CircleBorder(), child: more),
            ),
            header: (_) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ShowHeader(
                title: show?.title ?? widget.title,
                cover: cover,
                kindLabel: ShowKind.anime.labelIn(context.l10n),
                facts: ShowFacts.anime(
                  l10n: context.l10n,
                  year: (show?.seasonYear ?? show?.startDate?.year)?.toString(),
                  format: AniListShowClient.humanize(show?.format),
                  episodes: show?.episodes,
                  status: show?.status,
                  studio: show?.studios.firstOrNull,
                ),
                rating: _info?.rating,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                child: ShowPrimaryCapsule(title: context.l10n.mediaOpenOnAniList, icon: CupertinoIcons.globe, onTap: _openOnAniList),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(context.l10n.mediaNotOnYourSources, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ),
              if (show?.description case final text? when text.trim().isNotEmpty)
                ShowDescription(text: AniListShowClient.stripHtml(text)),
            ]),
            content: (t) => SliverToBoxAdapter(
              child: switch (t) {
                'Cast' => ShowCastTab(characters: show?.characters ?? const []),
                'Relations' => ShowRelationsTab(relations: _info?.relations ?? const [], resolving: _resolving, onOpen: _open),
                _ => ShowDetailsTab(details: ShowDetails(info: _info, l10n: context.l10n)),
              },
            ),
          ),
          if (_info == null) const Center(child: CupertinoActivityIndicator()),
        ]),
      ),
    );
  }
}

/// Pushes AniList's page of a title no source has on the current tab's stack (iOS `.mediaAniList`).
void pushAniListInfo(BuildContext context, {required int id, required String title, String? cover}) {
  Navigator.of(context).push(
    YorinPageRoute<void>(builder: (_) => AniListInfoScreen(anilistId: id, title: title, cover: cover)),
  );
}
