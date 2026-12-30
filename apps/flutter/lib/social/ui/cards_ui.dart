/// Shiori Cards on screen: the card face, the hub and album, a card's detail, the maker sheet for a capture, the
/// Arena and profile sections, the Library strip and toolbar button (iOS `Cards/CardsHub.swift`,
/// `CardAlbumView.swift`, `CardDetailView.swift`, `CardMakerSheet.swift`, `CardArenaSections.swift`,
/// `CardsLibraryStrip.swift`).
library;

import 'dart:async';
import 'dart:io' show Directory, File;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/states.dart';
import '../../app/services/plugins/device_plugins.dart' show shareFile;
import '../../features/habits/recap_share.dart' show renderCardImage;
import '../../features/reader/reader_platform.dart' show readerPlatformProvider;
import '../../l10n/l10n.dart';
import '../core/card_pager.dart';
import '../core/card_print_sheet.dart';
import '../core/card_spin.dart' show CardSide;
import '../core/cards.dart';
import '../state/card_store.dart';
import '../state/friends_store.dart';
import '../state/social_providers.dart';
import 'arena_widgets.dart';
import 'card_back_painter.dart';
import 'card_live_view.dart';
import 'card_pager_view.dart';
import 'card_edit_frame.dart';
import 'card_print.dart';
import 'card_reveal.dart';
import 'card_viewer.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_alert.dart';

const _white = Color(0xFFFFFFFF);

Color gradeColor(CardGrade grade) => Color(0xFF000000 | int.parse(grade.rankHex.substring(1), radix: 16));

/// The card's aspect ratio (63 × 88 mm).
const cardAspect = 63 / 88;

/// A card's front: the art without the crop's grey bars, the custom frame when ready, name, rank and stats.
class CardFace extends ConsumerWidget {
  const CardFace({super.key, required this.card, this.width = 160, this.showText = true, this.animation, this.animated = false});
  final YorinCard card;
  final double width;
  final bool showText;

  /// An animated edit's decoded frames (the carousel's loader), and whether it plays; off draws frame 0.
  final CardFrameAnimation? animation;
  final bool animated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = ref.watch(cardImageProvider((CardBucket.art, card.artPath))).value;
    final framePath = card.frameImagePath;
    final frame = framePath == null ? null : ref.watch(cardImageProvider((CardBucket.frames, framePath))).value;
    final color = gradeColor(card.grade);
    final height = width / cardAspect;
    final fill = card.scores?.artFill ?? CardArtFill.none;
    final radius = width * 0.05;
    Widget artView() {
      if (art == null) return ColoredBox(color: Color.lerp(color, arenaNight, 0.6)!, child: const Center(child: CupertinoActivityIndicator()));
      return LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / math.max(0.01, 1 - fill.left - fill.right);
        final h = box.maxHeight / math.max(0.01, 1 - fill.top - fill.bottom);
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            maxWidth: w,
            maxHeight: h,
            child: Transform.translate(
              offset: Offset(-fill.left * w, -fill.top * h),
              child: Image.memory(art, width: w, height: h, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
        );
      });
    }

    final edit = card.isCardEdit && frame != null;
    return Semantics(
      label: context.l10n.socialCardAccessibility(card.grade.label(context.l10n), card.cardName),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, _white, 0.35)!, color, Color.lerp(color, const Color(0xFF000000), 0.35)!],
          ),
          boxShadow: card.grade.celebrates ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: width * 0.08)] : null,
        ),
        padding: EdgeInsets.all(edit ? 0 : width * 0.035),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius * 0.7),
          child: edit
              ? CardEditFrame(bytes: frame, animation: animation, animated: animated)
              : Stack(fit: StackFit.expand, children: [
                  artView(),
                  if (frame != null) Image.memory(frame, fit: BoxFit.fill, gaplessPlayback: true),
                  if (showText) ..._text(context, color),
                ]),
        ),
      ),
    );
  }

  List<Widget> _text(BuildContext context, Color color) {
    final small = width * 0.065;
    return [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: width * 0.04, vertical: width * 0.025),
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3000000), Color(0x00000000)])),
          child: Row(children: [
            Expanded(
              child: Text(card.cardName,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: width * 0.08, fontWeight: FontWeight.w900, color: _white)),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: width * 0.025, vertical: width * 0.005),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(width * 0.03)),
              child: Text(card.grade.rank, style: TextStyle(fontSize: small, fontWeight: FontWeight.w900, color: arenaNight)),
            ),
          ]),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Container(
          padding: EdgeInsets.fromLTRB(width * 0.04, width * 0.06, width * 0.04, width * 0.03),
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC000000), Color(0x00000000)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (width >= 140 && card.flavor.isNotEmpty)
              Text(card.flavor,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: small * 0.85, fontStyle: FontStyle.italic, color: const Color(0xD9FFFFFF))),
            Row(children: [
              for (final (label, value) in [
                (context.l10n.socialCardStatPowerShort, card.stats.power),
                (context.l10n.socialCardStatAuraShort, card.stats.aura),
                (context.l10n.socialCardStatDramaShort, card.stats.drama),
              ]) ...[
                Text('$label ', style: TextStyle(fontSize: small * 0.8, fontWeight: FontWeight.w700, color: const Color(0xB3FFFFFF))),
                Text('$value  ', style: TextStyle(fontSize: small, fontWeight: FontWeight.w900, color: _white)),
              ],
              const Spacer(),
              Text(card.serialText(context.l10n), style: TextStyle(fontSize: small * 0.8, fontWeight: FontWeight.w700, color: const Color(0xB3FFFFFF))),
            ]),
          ]),
        ),
      ),
    ];
  }
}

/// Opens a card's detail in the tab the caller is on.
/// Opens a card's detail; [ids] is the album's order the detail swipes through.
void openCard(BuildContext context, YorinCard card, {List<String>? ids}) =>
    context.push('${socialBase(context)}/cards/${card.id}', extra: ids);

// MARK: Hub and album

/// "Shiori Cards": make a card, friends' pulls, then the collection by season (iOS `CardsHub`, `CardAlbumView`).
class CardsHubScreen extends ConsumerStatefulWidget {
  const CardsHubScreen({super.key, this.hub = true});
  final bool hub;

  @override
  ConsumerState<CardsHubScreen> createState() => _CardsHubScreenState();
}

class _CardsHubScreenState extends ConsumerState<CardsHubScreen> {
  CardCollectionScope _scope = CardCollectionScope.mine;
  CardAlbumSort _sort = CardAlbumSort.newest;
  CardAlbumFilter _filter = const CardAlbumFilter();

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(friendsStoreProvider.notifier).start();
      await ref.read(cardStoreProvider.notifier).load();
    });
  }

  Future<void> _filterSheet(List<YorinCard> scoped) async {
    final store = ref.read(cardStoreProvider.notifier);
    final l10n = context.l10n;
    await showYorinMenu(context, [
      for (final s in CardAlbumSort.values)
        YorinMenuAction(label: '${_sort == s ? '✓ ' : ''}${l10n.socialCardSortBy(s.title(l10n))}', onTap: () { setState(() => _sort = s); }),
      for (final g in CardGrade.values)
      if (scoped.any((c) => c.grade == g))
        YorinMenuAction(label: '${_filter.grades.contains(g) ? '✓ ' : ''}${g.label(l10n)}', onTap: () { final grades = {..._filter.grades};
      grades.contains(g) ? grades.remove(g) : grades.add(g);
      setState(() => _filter = CardAlbumFilter(grades: grades, themes: _filter.themes, series: _filter.series, owner: _filter.owner)); }),
      if (_filter.isActive)
        YorinMenuAction(label: l10n.socialCardClearFilters, destructive: true, onTap: () { setState(() => _filter = const CardAlbumFilter()); }),
    ]);
    store.clearError();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(cardStoreProvider);
    final friends = ref.watch(friendsStoreProvider);
    final store = ref.read(cardStoreProvider.notifier);
    final me = store.me;
    final names = {for (final p in friends.arena?.players.values ?? const <Never>[]) p.id: p.name};
    final scoped = _scope.cards(state.album, me);
    final sections = CardAlbum.collection(scoped, _filter, _sort, store.zone, ownerName: (id) => names[id] ?? id);
    // The detail swipes through the album in the order shown.
    final albumIds = [for (final section in sections) for (final c in section.cards) c.id];
    final rarest = CardAlbum.rarest(state.mine(me));
    Widget body;
    if (!friends.isPlaying && friends.phase is! FriendsLoadingPhase) {
      body = EmptyStateView(
        icon: CupertinoIcons.rectangle_stack,
        title: context.l10n.socialCardJoinTitle,
        message: context.l10n.socialCardJoinArena,
      );
    } else if (!state.loaded) {
      body = state.errorMessage == null ? const LoadingView() : ErrorStateView(message: state.errorMessage!, onRetry: () => store.load(force: true));
    } else {
      body = CustomScrollView(slivers: [
        CupertinoSliverRefreshControl(onRefresh: () => store.load(force: true)),
        SliverPadding(
          padding: const EdgeInsets.all(Spacing.l),
          sliver: SliverList.list(children: [
            if (widget.hub) ...[
              ArenaCard(
                child: Row(children: [
                  const Text('🃏', style: TextStyle(fontSize: 40)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.l10n.socialCardMake, style: IosType.headline.copyWith(color: palette.onSurface)),
                      Text(context.l10n.socialCardPulledToday(state.pulledToday[me] ?? 0, CardRules.dailyLimit),
                          style: IosType.footnote.copyWith(color: palette.secondaryText)),
                      const SizedBox(height: 4),
                      Text(context.l10n.socialCardHowTo,
                          style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ]),
                  ),
                ]),
              ),
              if (state.feed.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(context.l10n.socialCardFromFriends, style: IosType.headline.copyWith(color: palette.onSurface)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 120 / cardAspect + 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: state.feed.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, i) {
                      final card = state.feed[i];
                      return GestureDetector(
                        onTap: () => openCard(context, card),
                        child: SizedBox(
                          width: 120,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            CardFace(card: card, width: 120, showText: false),
                            const SizedBox(height: 4),
                            Text(
                                CardAlbum.feedText(
                                    context.l10n, card.owner == me ? context.l10n.socialYou : names[card.owner] ?? context.l10n.socialSomeone, card),
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(color: palette.secondaryText)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 20),
            ],
            Row(children: [
              Expanded(child: Text(context.l10n.socialCardCollection, style: IosType.headline.copyWith(color: palette.onSurface))),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => _filterSheet(scoped),
                child: Icon(_filter.isActive ? CupertinoIcons.line_horizontal_3_decrease_circle_fill : CupertinoIcons.line_horizontal_3_decrease_circle),
              ),
            ]),
            const SizedBox(height: 8),
            CupertinoSlidingSegmentedControl<CardCollectionScope>(
              groupValue: _scope,
              children: {for (final s in CardCollectionScope.values) s: Text(s.title(context.l10n))},
              onValueChanged: (s) => setState(() => _scope = s ?? _scope),
            ),
            if (_scope == CardCollectionScope.mine && rarest != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                GestureDetector(onTap: () => openCard(context, rarest), child: CardFace(card: rarest, width: 90, showText: false)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(context.l10n.socialCardRarest, style: IosType.caption.bold.copyWith(color: palette.secondaryText)),
                    Text(rarest.cardName, style: IosType.headline.copyWith(color: palette.onSurface)),
                    Text('${rarest.grade.label(context.l10n)} · ${rarest.seriesTitle}', style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      for (final (g, n) in CardAlbum.counts(state.mine(me)))
                        if (n > 0) Text('${g.rank} $n', style: IosType.caption.bold.copyWith(color: gradeColor(g))),
                    ]),
                  ]),
                ),
              ]),
            ],
            if (sections.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(children: [
                  Text(_filter.isActive ? context.l10n.socialCardNoMatch : context.l10n.socialCardNone, style: IosType.headline.copyWith(color: palette.secondaryText)),
                  if (_filter.isActive)
                    CupertinoButton(onPressed: () => setState(() => _filter = const CardAlbumFilter()), child: Text(context.l10n.socialCardClearFilters)),
                ]),
              ),
            for (final section in sections) ...[
              const SizedBox(height: 16),
              Text(section.title(context.l10n), style: IosType.footnote.semibold.copyWith(color: palette.secondaryText)),
              const SizedBox(height: 8),
              LayoutBuilder(builder: (context, box) {
                final columns = math.max(3, (box.maxWidth / 130).floor());
                final w = (box.maxWidth - (columns - 1) * 8) / columns;
                return Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final card in section.cards)
                    GestureDetector(onTap: () => openCard(context, card, ids: albumIds), child: CardFace(card: card, width: w, showText: w >= 110)),
                ]);
              }),
            ],
          ]),
        ),
      ]);
    }
    return InlineTitlePage(title: widget.hub ? 'Shiori Cards' : context.l10n.socialCardAlbum, child: body);
  }
}

// MARK: Detail

class CardDetailScreen extends ConsumerStatefulWidget {
  const CardDetailScreen({super.key, required this.cardId, this.ids = const []});
  final String cardId;

  /// The album's order, for swiping between cards; empty for a card on its own.
  final List<String> ids;

  @override
  ConsumerState<CardDetailScreen> createState() => _CardDetailScreenState();
}

class _CardDetailScreenState extends ConsumerState<CardDetailScreen> {
  late CardPager _pager;
  late String? _current;
  final Set<String> _flipped = {};
  late final CardCarouselLoader _loader;

  @override
  void initState() {
    super.initState();
    final list = widget.ids.isEmpty ? [widget.cardId] : widget.ids;
    _pager = CardPager(list);
    _current = list.contains(widget.cardId) ? widget.cardId : list.first;
    _loader = CardCarouselLoader(fetch: _fetch, lookup: (id) => ref.read(cardStoreProvider).card(id))..addListener(_loaded);
    Future.microtask(() async {
      await ref.read(cardStoreProvider.notifier).load();
      if (mounted) _loadWindow();
    });
  }

  @override
  void dispose() {
    _loader
      ..removeListener(_loaded)
      ..dispose();
    super.dispose();
  }

  void _loaded() {
    if (mounted) setState(() {});
  }

  /// The cards of the album that are in the store, in order.
  List<YorinCard> _shown() {
    final state = ref.read(cardStoreProvider);
    return [for (final id in _pager.ids) ?state.card(id)];
  }

  void _loadWindow() {
    final ids = [for (final c in _shown()) c.id];
    _loader.update(ids, ids.indexOf(_current ?? ''));
  }

  /// A card's full images: the art and frame (kept by the image provider) and, for the centred animated edit, the
  /// decoded GIF.
  Future<CardImages> _fetch(YorinCard card, bool animated) async {
    final art = ref.read(cardImageProvider((CardBucket.art, card.artPath)).future);
    final framePath = card.frameImagePath;
    final frame = framePath == null ? null : ref.read(cardImageProvider((CardBucket.frames, framePath)).future);
    await art;
    final bytes = await frame;
    if (!animated || bytes == null || card.frameAnimationPath == null) return const CardImages();
    return CardImages(animation: await CardFrameAnimation.decode(bytes));
  }

  void _select(String id) {
    if (id == _current) return;
    Haptics.play(HapticEvent.selection);
    setState(() => _current = id);
    _loadWindow();
  }

  void _flip(String id) {
    Haptics.play(HapticEvent.selection);
    setState(() => _flipped.contains(id) ? _flipped.remove(id) : _flipped.add(id));
  }

  /// A tap on the centred card opens it in the 3D viewer.
  Future<void> _open(YorinCard card) async {
    Haptics.play(HapticEvent.press);
    final side = await showCardViewer(context, card, side: _flipped.contains(card.id) ? CardSide.back : CardSide.front);
    if (side == null || !mounted) return;
    // Come back on the face the viewer closed on.
    setState(() => side == CardSide.back ? _flipped.add(card.id) : _flipped.remove(card.id));
  }

  Future<void> _delete(YorinCard card) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(context.l10n.socialCardDeleteTitle(card.cardName)),
        content: Text(context.l10n.socialCardDeleteMessage),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(context).pop(false), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.of(context).pop(true), child: Text(context.l10n.commonDelete)),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await ref.read(cardStoreProvider.notifier).delete(card);
    if (!deleted || !mounted) return;
    final (pager, next) = _pager.afterRemoving(card.id);
    if (next == null) {
      context.pop();
      return;
    }
    setState(() {
      _pager = pager;
      _current = next;
    });
    _loadWindow();
  }

  /// Saves one face as an image to Photos: the back as the print-ready PNG, the front as drawn on screen.
  Future<void> _saveFace(YorinCard card, {required bool back}) async {
    final l10n = context.l10n;
    final png = back ? await renderCardBackPng(CardBackContent.of(card), width: 1200) : await _frontPng(card);
    if (png == null || !mounted) return;
    final error = await ref.read(readerPlatformProvider).savePage(png);
    if (!mounted) return;
    await _notice(error == null ? l10n.socialCardSaved : l10n.socialCardSaveFailed(error));
  }

  /// The front as drawn on screen, as PNG bytes.
  Future<Uint8List?> _frontPng(YorinCard card) async {
    final art = ref.read(cardImageProvider((CardBucket.art, card.artPath))).value;
    if (art != null) await precacheImage(MemoryImage(art), context);
    if (!mounted) return null;
    return renderCardImage(
      context: context,
      card: UncontrolledProviderScope(
        container: ProviderScope.containerOf(context),
        child: SizedBox(width: 360, height: 360 / cardAspect, child: CardFace(card: card, width: 360)),
      ),
      images: const [],
    );
  }

  Future<void> _notice(String title) => showCupertinoDialog<void>(
    context: context,
    builder: (context) => YorinAlertDialog(
      title: Text(title),
      actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonOk))],
    ),
  );

  /// Front and back side by side at 63 x 88 mm with crop marks, as a PDF to print or share.
  Future<void> _print(YorinCard card) async {
    final l10n = context.l10n;
    try {
      final front = await _frontPng(card);
      final back = await renderCardBackPng(CardBackContent.of(card), width: 1200);
      if (front == null || back == null || !mounted) return;
      final caption = l10n.socialCardPrintCaption(card.cardName, card.serialText(l10n));
      final pdf = await renderCardPrintPdf(front: front, back: back, caption: caption);
      final folder = await Directory('${(await getTemporaryDirectory()).path}/Share').create(recursive: true);
      final file = await File('${folder.path}/${CardPrintSheet.fileName(card.cardName, card.serialText(l10n))}.pdf').writeAsBytes(pdf, flush: true);
      if (!mounted) return;
      await shareFile(context, file);
    } on Object catch (e) {
      if (mounted) await _notice(l10n.socialCardSaveFailed(e.toString()));
    }
  }

  Future<void> _original(YorinCard card) => Navigator.of(context, rootNavigator: true).push(pageSheetRoute<void>((context) => Consumer(builder: (context, ref, _) {
          final art = ref.watch(cardImageProvider((CardBucket.art, card.artPath))).value;
          return CupertinoPageScaffold(
            navigationBar: YorinNavigationBar(
              middle: Text(context.l10n.socialCardOriginalPanel),
              trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonDone)),
            ),
            child: SafeArea(
              child: art == null ? const LoadingView() : InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(art))),
            ),
          );
        }),
      ));

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(cardStoreProvider);
    final shown = [for (final id in _pager.ids) ?state.card(id)];
    final card = _current == null ? null : state.card(_current!);
    final me = ref.read(cardStoreProvider.notifier).me;
    if (card == null) {
      return InlineTitlePage(title: '', child: state.loaded ? EmptyStateView(icon: CupertinoIcons.rectangle_stack, title: context.l10n.socialCardNotFound) : const LoadingView());
    }
    final mine = card.owner == me;
    final scores = card.scores;
    return InlineTitlePage(
      title: card.cardName,
      trailing: mine
          ? CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => ref.read(cardStoreProvider.notifier).toggleFavorite(card),
              child: Icon(card.favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart),
            )
          : null,
      child: ListView(padding: const EdgeInsets.all(Spacing.l).plusBottomInset(context), children: [
        CardCarouselView(
          cards: shown,
          current: _current,
          flipped: _flipped,
          loader: _loader,
          onChanged: _select,
          onOpen: (id) => _open(state.card(id)!),
          onFlip: _flip,
        ),
        Builder(builder: (context) {
          final friends = ref.watch(friendsStoreProvider);
          final names = {for (final p in friends.arena?.players.values ?? const <Never>[]) p.id: p.name};
          final owner = card.owner == me ? context.l10n.socialYou : names[card.owner] ?? context.l10n.socialSomeone;
          final label = _pager.label(shown.indexWhere((c) => c.id == card.id));
          return Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(color: palette.separator.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Text(
                    label == null ? owner : context.l10n.socialCardPagerCaption(label.$1, label.$2, owner),
                    style: IosType.caption.semibold.tabular.copyWith(color: palette.secondaryText),
                  ),
                ),
              ),
            ),
          );
        }),
        if (card.frameStatus.isWaiting)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(child: Text(context.l10n.socialCardForging, style: IosType.footnote.copyWith(color: palette.secondaryText))),
          ),
        if (state.forged.contains(card.id))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(child: Text(context.l10n.socialCardCustom, style: IosType.footnote.semibold.copyWith(color: palette.primary))),
          ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _button(context, context.l10n.socialCardFlip, CupertinoIcons.arrow_2_circlepath, () => _flip(card.id))),
          const SizedBox(width: 8),
          Expanded(child: _button(context, context.l10n.socialCardViewerOpen, CupertinoIcons.cube, () => _open(card))),
          const SizedBox(width: 8),
          Expanded(child: _button(context, context.l10n.socialCardOriginalPanel, CupertinoIcons.photo, () => _original(card))),
          if (mine) ...[
            const SizedBox(width: 8),
            Expanded(child: _button(context, context.l10n.commonDelete, CupertinoIcons.trash, () => _delete(card), destructive: true)),
          ],
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _button(context, context.l10n.socialCardSaveFront, CupertinoIcons.arrow_down_to_line, () => _saveFace(card, back: false))),
          const SizedBox(width: 8),
          Expanded(child: _button(context, context.l10n.socialCardSaveBack, CupertinoIcons.arrow_down_to_line, () => _saveFace(card, back: true))),
          const SizedBox(width: 8),
          Expanded(child: _button(context, context.l10n.socialCardPrint, CupertinoIcons.printer, () => _print(card))),
        ]),
        const SizedBox(height: 16),
        ArenaCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${card.grade.label(context.l10n)} · ${card.theme.label(context.l10n)}', style: IosType.headline.copyWith(color: gradeColor(card.grade))),
            Text(card.seriesLine(context.l10n), style: IosType.subheadline.copyWith(color: palette.onSurface)),
            Text('${card.serialText(context.l10n)} · ${card.seasonText(context.l10n, ref.read(cardStoreProvider.notifier).zone)}',
                style: IosType.footnote.copyWith(color: palette.secondaryText)),
            if (card.flavor.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('“${card.flavor}”', style: IosType.subheadline.copyWith(fontStyle: FontStyle.italic, color: palette.secondaryText)),
            ],
          ]),
        ),
        if (scores != null && scores.criteria(context.l10n).isNotEmpty) ...[
          const SizedBox(height: 16),
          ArenaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.l10n.socialCardJudgeScores, style: IosType.subheadline.bold.copyWith(color: palette.onSurface)),
              const SizedBox(height: 8),
              for (final (name, value) in scores.criteria(context.l10n))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    SizedBox(width: 110, child: Text(name, style: IosType.footnote.copyWith(color: palette.onSurface))),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          height: 8,
                          child: Stack(children: [
                            Positioned.fill(child: ColoredBox(color: palette.separator)),
                            FractionallySizedBox(widthFactor: (value / 10).clamp(0, 1).toDouble(), child: ColoredBox(color: gradeColor(card.grade))),
                          ]),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(value.toStringAsFixed(1), style: IosType.caption.tabular.copyWith(color: palette.secondaryText)),
                  ]),
                ),
              if (scores.pointsToNextRank case final double points)
                if (scores.nextGrade case final String next)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(context.l10n.socialCardPointsToRank(points, points.toStringAsFixed(1), CardGrade.parse(next).rank),
                        style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _button(BuildContext context, String label, IconData icon, VoidCallback onTap, {bool destructive = false}) {
    final palette = context.palette;
    final color = destructive ? CupertinoColors.destructiveRed : palette.primary;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(vertical: 10),
      color: palette.surface,
      onPressed: onTap,
      child: Column(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(height: 2),
        Text(label, maxLines: 1, style: IosType.caption.semibold.copyWith(color: color)),
      ]),
    );
  }
}


// MARK: Maker

/// "Make a card" from a capture: frame the panel, name the character (optional), summon (iOS `CardMakerSheet`).
Future<void> showCardMaker(BuildContext context, {required Uint8List image, required CardSeriesContext series}) =>
    Navigator.of(context, rootNavigator: true).push(pageSheetRoute<void>((_) => CardMakerSheet(image: image, series: series)));

class CardMakerSheet extends ConsumerStatefulWidget {
  const CardMakerSheet({super.key, required this.image, required this.series});
  final Uint8List image;
  final CardSeriesContext series;

  @override
  ConsumerState<CardMakerSheet> createState() => _CardMakerSheetState();
}

class _CardMakerSheetState extends ConsumerState<CardMakerSheet> {
  final _transform = TransformationController();
  final _name = TextEditingController();
  Size? _imageSize;
  Size _viewport = Size.zero;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    unawaited(decodeImageFromList(widget.image).then((img) {
      if (mounted) setState(() => _imageSize = Size(img.width.toDouble(), img.height.toDouble()));
    }));
    Future.microtask(() {
      ref.read(cardStoreProvider.notifier).resetPull();
      final me = ref.read(cardStoreProvider.notifier).me;
      if (me != null) unawaited(ref.read(cardStoreProvider.notifier).loadPulledToday(me));
    });
  }

  @override
  void dispose() {
    _transform.dispose();
    _name.dispose();
    super.dispose();
  }

  Size _childSize() {
    final image = _imageSize!;
    final scale = math.max(_viewport.width / image.width, _viewport.height / image.height);
    return Size(image.width * scale, image.height * scale);
  }

  Future<void> _summon() async {
    final image = _imageSize;
    if (image == null || _viewport.isEmpty) return;
    final codec = ref.read(socialImageCodecProvider);
    final child = _childSize();
    final inverse = Matrix4.inverted(_transform.value);
    final topLeft = MatrixUtils.transformPoint(inverse, Offset.zero);
    final bottomRight = MatrixUtils.transformPoint(inverse, Offset(_viewport.width, _viewport.height));
    final crop = (
      left: topLeft.dx / child.width,
      top: topLeft.dy / child.height,
      width: (bottomRight.dx - topLeft.dx) / child.width,
      height: (bottomRight.dy - topLeft.dy) / child.height,
    );
    const outW = CardRules.artWidth;
    const outH = CardRules.artHeight;
    final fill = CardArtFill.of(
      x: -crop.left / crop.width * outW,
      y: -crop.top / crop.height * outH,
      w: outW / crop.width,
      h: outH / crop.height,
      outW: outW.toDouble(),
      outH: outH.toDouble(),
    );
    setState(() => _started = true);
    final jpeg = await codec.cardArt(widget.image, crop: crop, width: outW, height: outH, quality: CardRules.jpegQuality);
    if (jpeg == null) {
      setState(() => _started = false);
      if (mounted) {
        await showCupertinoDialog<void>(
          context: context,
          builder: (context) => YorinAlertDialog(
            title: Text(context.l10n.socialCardCantMake),
            content: Text(context.l10n.socialCardNoEncoder),
            actions: [CupertinoDialogAction(onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonOk))],
          ),
        );
      }
      return;
    }
    await ref.read(cardStoreProvider.notifier).pull(jpeg, widget.series, name: _name.text, artFill: fill);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cardStoreProvider);
    final store = ref.read(cardStoreProvider.notifier);
    final pulled = state.pulledToday[store.me] ?? 0;
    final pull = state.pull;
    return CupertinoPageScaffold(
      backgroundColor: arenaNight,
      navigationBar: YorinNavigationBar(
        backgroundColor: arenaNight,
        middle: Text(_started ? '' : context.l10n.socialCardMake, style: const TextStyle(color: _white)),
        leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(pull is CardPullRevealed ? context.l10n.commonDone : context.l10n.commonCancel)),
      ),
      child: SafeArea(
        child: switch (pull) {
          CardPullRevealed(:final card) => CardRevealView(card: card, done: () => Navigator.of(context).pop()),
          CardPullUploading() || CardPullSummoning() => CardSummoning(uploading: pull is CardPullUploading),
          _ => _crop(pulled, pull is CardPullFailed ? pull.message : null),
        },
      ),
    );
  }

  Widget _crop(int pulled, String? error) {
    final limitReached = pulled >= CardRules.dailyLimit;
    return Column(children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.l),
          child: Center(
            child: AspectRatio(
              aspectRatio: CardRules.artWidth / CardRules.artHeight,
              child: LayoutBuilder(builder: (context, box) {
                _viewport = box.biggest;
                if (_imageSize == null) return const Center(child: CupertinoActivityIndicator(color: _white));
                final child = _childSize();
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: const Color(0xFF808080),
                    child: InteractiveViewer(
                      transformationController: _transform,
                      constrained: false,
                      minScale: 0.4,
                      maxScale: 8,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: Image.memory(widget.image, width: child.width, height: child.height, fit: BoxFit.fill),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Column(children: [
          Text('${context.l10n.socialCardCropHint} ${context.l10n.socialCardCropJudge}',
              textAlign: TextAlign.center, style: IosType.footnote.copyWith(color: const Color(0xB3FFFFFF))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(context.l10n.socialCardNameLabel, style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13))),
            Text('${_name.text.length}/${CardRules.nameLimit}', style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          CupertinoTextField(
            controller: _name,
            placeholder: context.l10n.socialCardNamePlaceholder,
            placeholderStyle: const TextStyle(color: Color(0x66FFFFFF)),
            style: const TextStyle(color: _white),
            maxLength: CardRules.nameLimit,
            onChanged: (_) => setState(() {}),
            decoration: BoxDecoration(color: const Color(0x1AFFFFFF), borderRadius: BorderRadius.circular(10)),
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 13)),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: CupertinoButton.filled(
              onPressed: _imageSize == null || limitReached ? null : _summon,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(CupertinoIcons.sparkles),
                const SizedBox(width: 6),
                Text(limitReached
                    ? CardPullError.dailyLimit(context.l10n, pulled, CardRules.dailyLimit).message
                    : context.l10n.socialCardSummon),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Text(context.l10n.socialCardPulledToday(pulled, CardRules.dailyLimit), style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12)),
          const SizedBox(height: 12),
        ]),
      ),
    ]);
  }
}

// MARK: Sections and library pieces

/// The Arena's cards section: a way into the hub and the latest pulls.
class ArenaCardsSection extends ConsumerWidget {
  const ArenaCardsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(cardStoreProvider);
    final me = ref.read(cardStoreProvider.notifier).me;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialCards, icon: CupertinoIcons.rectangle_stack_fill),
      const SizedBox(height: 12),
      GestureDetector(
        onTap: () => context.push('${socialBase(context)}/cards'),
        child: ArenaCard(
          child: Row(children: [
            const Text('🃏', style: TextStyle(fontSize: 26)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.l10n.socialCardsOpen('Shiori Cards'), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                Text('${context.l10n.socialCardsMine(state.mine(me).length)} · ${context.l10n.socialCardsInArena(state.album.length)}',
                    style: IosType.caption.copyWith(color: palette.secondaryText)),
              ]),
            ),
            Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText),
          ]),
        ),
      ),
    ]);
  }
}

/// A player's cards on their profile: the rarest and the count.
class ProfileCardsSection extends ConsumerWidget {
  const ProfileCardsSection({super.key, required this.playerId});
  final String playerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final cards = ref.watch(cardStoreProvider).mine(playerId);
    final rarest = CardAlbum.rarest(cards);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ArenaSectionTitle(context.l10n.socialCards, icon: CupertinoIcons.rectangle_stack_fill),
        const SizedBox(height: 10),
        if (rarest == null)
          Text(context.l10n.socialCardNone, style: IosType.subheadline.copyWith(color: palette.secondaryText))
        else
          Row(children: [
            CardFace(card: rarest, width: 80, showText: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.l10n.socialCardRarestCard, style: IosType.caption.bold.copyWith(color: palette.secondaryText)),
                Text(rarest.cardName, style: IosType.headline.copyWith(color: palette.onSurface)),
                Text(context.l10n.socialCardsCollected(cards.length), style: IosType.caption.copyWith(color: palette.secondaryText)),
              ]),
            ),
          ]),
      ]),
    );
  }
}

/// The Library's row of my latest cards.
class CardsLibraryStrip extends ConsumerStatefulWidget {
  const CardsLibraryStrip({super.key});

  /// Shown when switched on, configured, and the library isn't narrowed by a search or filter.
  static bool shows({required bool enabled, required bool configured, required bool narrowed}) => enabled && configured && !narrowed;

  @override
  ConsumerState<CardsLibraryStrip> createState() => _CardsLibraryStripState();
}

class _CardsLibraryStripState extends ConsumerState<CardsLibraryStrip> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(friendsStoreProvider.notifier).start();
      await ref.read(cardStoreProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(cardStoreProvider);
    final cards = state.mine(ref.read(cardStoreProvider.notifier).me).take(12).toList();
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(children: [
            Expanded(child: Text(context.l10n.socialCards, style: IosType.headline.copyWith(color: palette.onSurface))),
            GestureDetector(
              onTap: () => context.push('/library/cards'),
              child: Semantics(
                label: context.l10n.socialCardsSeeAllLabel,
                child: Text(context.l10n.socialCardsSeeAll, style: IosType.subheadline.copyWith(color: palette.primary)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 84 / cardAspect,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            scrollDirection: Axis.horizontal,
            itemCount: cards.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => GestureDetector(
              onTap: () => context.push('/library/cards/${cards[i].id}'),
              child: CardFace(card: cards[i], width: 84, showText: false),
            ),
          ),
        ),
      ]),
    );
  }
}

/// The library toolbar's 🃏.
class CardsToolbarButton extends StatelessWidget {
  const CardsToolbarButton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Shiori Cards',
        button: true,
        child: GestureDetector(onTap: () => context.push('/library/cards'), child: const Text('🃏', style: TextStyle(fontSize: 20))),
      );
}
