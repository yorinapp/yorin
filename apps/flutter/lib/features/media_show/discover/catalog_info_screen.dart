/// The info page of a catalog title, for ones no source has matched yet (port of `CatalogInfoView`), and the match
/// search sheet (`MatchSearchSheet`).
library;

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../details/details_hooks.dart' show detailsPlatformProvider;
import 'catalog_actions.dart' show runAddToPlan;

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/states.dart';
import '../../sources/sheet_frame.dart';
import '../catalog/catalog_matcher.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../media_target.dart';
import '../detail/media_detail_screen.dart' show pushTitle;
import '../media_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/haptics.dart';
import '../../../sources/media/media_models.dart' show MediaItem;
import '../../../design/widgets/grouped_section.dart';
import 'discover_screen.dart' show MediaItemCaption;
import '../../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../../l10n/l10n.dart';

class CatalogInfoScreen extends ConsumerStatefulWidget {
  const CatalogInfoScreen({super.key, required this.media});
  final CatalogMedia media;

  @override
  ConsumerState<CatalogInfoScreen> createState() => _CatalogInfoScreenState();
}

class _CatalogInfoScreenState extends ConsumerState<CatalogInfoScreen> {
  late CatalogMedia _media = widget.media;
  CatalogMatch? _match;
  bool _checked = false;
  bool _expanded = false;
  bool _adding = false;
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() => _now = DateTime.now()));
    unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final stored = ref.read(catalogMatcherProvider).stored(_media);
    setState(() {
      _match = stored;
      _checked = true;
    });
    if (_media.description == null) {
      try {
        final full = await ref.read(aniListClientProvider).media(_media.id);
        if (mounted && full != null) setState(() => _media = full);
      } on Object {
        // The card's own facts stay.
      }
    }
  }

  Future<void> _choose() async {
    final picked = await MatchSearchSheet.show(context, _media);
    if (picked == null || !mounted) return;
    setState(() => _match = picked);
    pushTitle(context, picked.target);
  }

  Future<void> _plan() async {
    setState(() => _adding = true);
    await runAddToPlan(ref, _media);
    if (mounted) setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final media = _media;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: const Color(0x00000000),
        border: null,
        // `ShareLink(item: https://anilist.co/anime/<id>)`: the system share sheet.
        trailing: Builder(
          builder: (button) => Semantics(
            label: context.l10n.mediaShare,
            button: true,
            excludeSemantics: true,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => ref
                  .read(detailsPlatformProvider)
                  .share(button, text: CatalogInfoLinks.anilist(media.id)),
              child: const Icon(CupertinoIcons.share),
            ),
          ),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _header(context, media),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _actions(context),
              const SizedBox(height: 18),
              if (media.nextEpisode != null && media.nextAiringAt != null) ...[
                Text(MediaCountdown.text(episode: media.nextEpisode!, airingAt: media.nextAiringAt!, now: _now),
                    style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                const SizedBox(height: 18),
              ],
              if (media.genres.isNotEmpty) ...[
                SizedBox(
                  height: 28,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: media.genres.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                          shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.07)),
                      child: Text(media.genres[i],
                          style: IosType.caption.copyWith(fontWeight: FontWeight.w500, color: palette.secondaryText)),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
              ],
              if ((media.description ?? '').isNotEmpty)
                Semantics(
                  hint: _expanded ? null : context.l10n.mediaShowsWholeDescription,
                  child: GestureDetector(
                    onTap: () => setState(() => _expanded = !_expanded),
                    // `withAnimation(.snappy)`.
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: Text(media.description!,
                          maxLines: _expanded ? null : 5,
                          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                          style: IosType.body.copyWith(color: palette.onSurface)),
                    ),
                  ),
                ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, CatalogMedia media) {
    final palette = context.palette;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox(
          height: 260,
          width: double.infinity,
          child: Stack(fit: StackFit.expand, children: [
            CatalogInfoBanner(media: media),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.center,
                  end: Alignment.bottomCenter,
                  colors: [palette.background.withValues(alpha: 0), palette.background.withValues(alpha: 0.6), palette.background],
                ),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 190, 20, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Container(
              width: 120,
              decoration: const BoxDecoration(
                boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 6))],
              ),
              child: MediaPoster(title: media.title, coverUrl: media.cover, radius: 10),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(media.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.title2.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface)),
                  if (media.subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(media.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ],
                  const SizedBox(height: 4),
                  Text(media.factsLine(), style: IosType.footnote.copyWith(color: palette.secondaryText)),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 330),
      ],
    );
  }

  Widget _actions(BuildContext context) {
    final palette = context.palette;
    final match = _match;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (match != null) ...[
        _Prominent(
          icon: CupertinoIcons.play_fill,
          label: context.l10n.mediaWatch,
          onTap: () => pushTitle(context, match.target),
        ),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(context.l10n.mediaMatchedOn(match.sourceName), style: IosType.footnote.copyWith(color: palette.secondaryText)),
          Text(' · ', style: IosType.footnote.copyWith(color: palette.secondaryText)),
          GestureDetector(
            onTap: _choose,
            child: Text(context.l10n.mediaChange, style: IosType.footnote.copyWith(color: palette.primary)),
          ),
        ]),
      ] else if (_checked) ...[
        Text(context.l10n.mediaNoInstalledSourceHasTitle,
            style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        const SizedBox(height: 10),
        _Prominent(icon: CupertinoIcons.search, label: context.l10n.mediaFindOnSources, onTap: _choose),
      ],
      const SizedBox(height: 10),
      _Prominent(icon: CupertinoIcons.add, label: context.l10n.mediaAddToPlanToWatch, onTap: _adding ? null : _plan, tinted: true),
    ]);
  }
}

abstract final class CatalogInfoLinks {
  static String anilist(int id) => 'https://anilist.co/anime/$id';
}

/// The 260-point header image (iOS `CatalogInfoView.header`): the banner sharp, or the cover blurred (radius 24) when
/// the title has no banner, or the seeded placeholder when there is no image at all.
class CatalogInfoBanner extends StatelessWidget {
  const CatalogInfoBanner({super.key, required this.media});
  final CatalogMedia media;

  @override
  Widget build(BuildContext context) {
    final url = media.banner ?? media.cover;
    final image = MediaImage(url: url, seed: media.title);
    if (media.banner != null || url == null || url.isEmpty) return image;
    return ClipRect(
      child: ImageFiltered(
        // SwiftUI's blur radius is a Gaussian's radius; Flutter's sigma is about half of it.
        imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12, tileMode: TileMode.clamp),
        child: image,
      ),
    );
  }
}

class _Prominent extends StatelessWidget {
  const _Prominent({required this.icon, required this.label, required this.onTap, this.tinted = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fg = tinted ? palette.primary : palette.onPrimary;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: tinted ? palette.primary.withValues(alpha: 0.14) : palette.primary,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 8),
            Text(label, style: IosType.headline.copyWith(color: fg)),
          ]),
        ),
      ),
    );
  }
}

/// "Change" / "Find on sources" (iOS `MatchSearchSheet`): a search field prefilled with the romaji title, searched on
/// every source right away, the results grouped by source (best score first, up to 8 each). Picking one replaces the
/// saved match and returns it.
class MatchSearchSheet extends ConsumerStatefulWidget {
  const MatchSearchSheet({super.key, required this.media});
  final CatalogMedia media;

  /// Shows the sheet: "Find on sources" with Cancel leading.
  static Future<CatalogMatch?> show(BuildContext context, CatalogMedia media) => showSourcesSheet<CatalogMatch>(
        context,
        title: context.l10n.mediaFindOnSources,
        doneLabel: '',
        leading: Builder(
          builder: (sheet) => CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => Navigator.of(sheet).pop(),
            child: Text(sheet.l10n.commonCancel, style: IosType.body.copyWith(color: sheet.palette.primary)),
          ),
        ),
        builder: (_) => MatchSearchSheet(media: media),
      );

  /// The empty state's title and message (`ContentUnavailableView`).
  static (String, String) emptyText({required bool hasSources, L10n? l10n}) => hasSources
      ? ((l10n ?? currentL10n()).mediaNoResults, (l10n ?? currentL10n()).mediaTryAnotherTitle)
      : ((l10n ?? currentL10n()).mediaNoAnimeSourcesYet, (l10n ?? currentL10n()).mediaInstallSourceHint);

  /// The match a picked item makes: the item's cover, or the catalog's when the item has none.
  static CatalogMatch matchFor(CatalogMedia media, ({int id, String name}) source, MediaItem item) => CatalogMatch(
        sourceId: source.id,
        sourceName: source.name,
        url: item.url,
        title: item.title,
        cover: item.cover ?? media.cover,
      );

  @override
  ConsumerState<MatchSearchSheet> createState() => _MatchSearchSheetState();
}

class _MatchSearchSheetState extends ConsumerState<MatchSearchSheet> {
  late final _controller = TextEditingController(text: widget.media.romaji ?? widget.media.title);
  List<({MatchableSource source, List<MediaItem> items})> _results = const [];
  bool _searching = false;
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _searching = true;
      _results = const [];
    });
    final found = await ref.read(catalogMatcherProvider).searchAll(widget.media, text);
    if (!mounted) return;
    setState(() {
      _results = found;
      _searching = false;
      _searched = true;
    });
  }

  void _pick(MatchableSource source, MediaItem item) {
    final match = MatchSearchSheet.matchFor(widget.media, (id: source.id, name: source.name), item);
    ref.read(catalogMatcherProvider).choose(widget.media, source.id, item.url);
    Haptics.play(HapticEvent.success);
    Navigator.of(context).pop(match);
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    final hasSources = ref.watch(animeSourcesProvider).isNotEmpty;
    return Column(children: [
      // `.searchable(placement: .navigationBarDrawer(displayMode: .always))`.
      Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.s),
        child: ScrollQuiet(child: CupertinoSearchTextField(
          controller: _controller,
          onSubmitted: (_) => unawaited(_search()),
        )),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xl).plusBottomInset(context),
          children: [
            if (_searching && results.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: Spacing.l), child: LoadingView())
            else if (_searched && results.isEmpty)
              Builder(builder: (_) {
                final (title, message) = MatchSearchSheet.emptyText(hasSources: hasSources, l10n: context.l10n);
                return EmptyStateView(icon: CupertinoIcons.search, title: title, message: message);
              }),
            for (final group in results)
              GroupedSection(
                header: group.source.name,
                separatorIndent: Spacing.l + 44 + 12,
                children: [
                  for (final item in group.items.take(8))
                    PressableRow(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
                      onTap: () => _pick(group.source, item),
                      child: _AnimeEntryRow(item: item),
                    ),
                ],
              ),
          ],
        ),
      ),
    ]);
  }
}

/// A source item in a pick list (iOS `AnimeEntryRow`): a 44-point poster, the title in two lines and the caption.
class _AnimeEntryRow extends StatelessWidget {
  const _AnimeEntryRow({required this.item});
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final caption = MediaItemCaption.text(item);
    return Row(children: [
        SizedBox(width: 44, child: MediaPoster(title: item.title, coverUrl: item.cover, radius: 6)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
            if (caption != null) ...[
              const SizedBox(height: 2),
              Text(caption, style: IosType.caption.copyWith(color: palette.secondaryText)),
            ],
          ]),
        ),
      ]);
  }
}
