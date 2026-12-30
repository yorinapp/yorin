/// A novel's title page (iOS `NovelDetailView`, compact layout): an inset grouped list with the hero (cover, title,
/// series, author, kind and status, a meta line, the primary button, the progress line and the layout's action bar),
/// About with genre capsules and the stats strip, the Contents card (chapters of a web novel, the table of contents of
/// an EPUB, the outline of a PDF) and the Details, Your reading and Source cards. Share and More sit at the top right.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/downloads/download_network.dart';
import '../../../data/tracking/tracker_id.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/glass.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/large_title_page.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/states.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../domain/novels/novel_contents.dart';
import '../../../domain/novels/novel_details.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/novel_page_state.dart';
import '../../../domain/novels/novel_reading.dart';
import '../../details/details_hooks.dart';
import '../../details/manga_header.dart' show MangaDescription, MangaHeaderBackdrop;
import '../../details/title_action_bar.dart';
import '../../recents/recents_logic.dart' show RecentsLogic;
import '../../recents/row_swipe_actions.dart';
import '../../settings/title_page_layout.dart';
import '../../settings/title_pages_screen.dart' show TitlePageEditorSheet, TitlePreviewContent;
import '../../sources/sheet_frame.dart';
import '../../tracking/tracking_widgets.dart' show TrackerLogo;
import '../browse/novel_hub.dart';
import '../library/novel_components.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_catalog_service.dart';
import 'novel_contents_rows.dart';
import 'novel_detail_model.dart';
import 'novel_details_block.dart';
import 'novel_pace.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

final _pageUrlProvider = FutureProvider.autoDispose.family<Uri?, int>((ref, novelId) async {
  final novel = ref.read(novelRepositoryProvider).byId(novelId);
  return novel == null ? null : ref.read(novelHubProvider).novelPageUrl(novel);
});

/// Whether the device is online (iOS `NovelReachability`): offline, a web novel's Contents lists its downloaded
/// chapters only.
final novelOnlineProvider = StreamProvider<bool>((ref) async* {
  final network = ref.watch(downloadNetworkProvider);
  yield network.current.online;
  yield* network.changes.map((s) => s.online);
});

/// The texts of the title page that follow from its state (iOS `NovelDetailView`'s computed properties).
abstract final class NovelDetailTexts {
  /// "Continue · Chapter 5", "Start reading", "Read again", "Download & read"...
  static String primaryTitle({
    required NovelPrimary primary,
    required NovelChapterRecord? next,
    required bool finished,
    required bool started,
    L10n? l10n,
  }) {
    final t = l10n ?? currentL10n();
    switch (primary) {
      case NovelPrimary.bookFiles:
        return t.novelsDetailDownloadAndRead;
      case NovelPrimary.importAgain:
        return t.novelsDetailFileMissing;
      case NovelPrimary.openExternal:
        return t.novelsDetailOpenInAnotherApp;
      case NovelPrimary.none:
        return t.novelsDetailNoChapters;
      case NovelPrimary.openEpub || NovelPrimary.openPdf || NovelPrimary.readChapters:
        if (next == null) return t.novelsDetailNoChapters;
        if (finished && primary != NovelPrimary.openPdf) return t.novelsDetailReadAgain;
        if (!started) return t.novelsDetailStartReading;
        final label = primary == NovelPrimary.readChapters
            ? (next.number < 0 ? next.name : t.novelsDetailChapterNumber(number(next.number)))
            : next.name;
        return t.novelsDetailContinue(label);
    }
  }

  static String number(double value) => value == value.roundToDouble() ? value.toInt().toString() : value.toString();

  /// "38% · chapter 5 of 14 · about 3 h 40 min left".
  static String progressLine({
    required double progress,
    required double minutesLeft,
    required List<NovelChapterRecord> chapters,
    required NovelChapterRecord? current,
    L10n? l10n,
  }) {
    final t = l10n ?? currentL10n();
    final parts = [NovelReadingMath.bookStatus(progress: progress, minutesLeft: minutesLeft)];
    final index = current == null ? -1 : chapters.indexWhere((c) => c.id == current.id);
    if (index >= 0 && chapters.length > 1) {
      parts.insert(parts.isEmpty ? 0 : 1, t.novelsDetailChapterOfTotal(index + 1, chapters.length));
    }
    return parts.join(' · ');
  }

  /// Rating, year, size, format and total time, each only when known.
  static String metaLine({
    NovelCatalogDetails? details,
    required bool isBook,
    required bool chapterList,
    required int chapterCount,
    String? badge,
    double? totalMinutes,
    required double minutesPerChapter,
    L10n? l10n,
  }) {
    final t = l10n ?? currentL10n();
    final parts = <String>[];
    final rating = details?.rating;
    if (rating != null && rating > 0) {
      var text = '★ ${rating.toStringAsFixed(1)}';
      final count = details?.ratingCount;
      if (count != null && count > 0) text += ' (${grouped(count)})';
      parts.add(text);
    }
    if (details?.year case final year?) parts.add('$year');
    final pages = details?.pages;
    if (pages != null && pages > 0 && isBook) {
      parts.add(t.novelsDetailPages(pages));
    } else if (chapterList && chapterCount > 0) {
      parts.add(t.novelsDetailChapterCount(chapterCount));
    }
    if (badge != null) parts.add(badge);
    if (isBook && totalMinutes != null && totalMinutes >= 1) {
      parts.add(t.novelsDetailAbout(NovelContents.minutesLabel(totalMinutes.round())));
    } else if (!isBook && chapterCount > 0 && chapterList) {
      parts.add(t.novelsDetailMinutesPerChapterShort(minutesPerChapter.round()));
    }
    return parts.join(' · ');
  }

  /// The Contents header's caption: "14 chapters · 6 h 10 min", or "12 sections" for a PDF's outline.
  static String contentsSummary({
    required NovelContentsKind contents,
    required int chapterCount,
    required int outlineCount,
    double? totalMinutes,
    L10n? l10n,
  }) {
    final t = l10n ?? currentL10n();
    if (contents == NovelContentsKind.outline) return t.novelsDetailSectionCount(outlineCount);
    final parts = [t.novelsDetailChapterCount(chapterCount)];
    if (contents == NovelContentsKind.toc && totalMinutes != null && totalMinutes >= 1) {
      parts.add(NovelContents.minutesLabel(totalMinutes.round()));
    }
    return parts.join(' · ');
  }

  /// 12,345.
  static String grouped(int value) {
    final digits = value.abs().toString();
    final out = StringBuffer(value < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  /// A tracker score: "8", "8.5".
  static String score(double value) {
    final rounded = (value * 10).round() / 10;
    return rounded == rounded.roundToDouble() ? rounded.toInt().toString() : rounded.toStringAsFixed(1);
  }
}

class NovelDetailScreen extends ConsumerStatefulWidget {
  const NovelDetailScreen({super.key, required this.novelId});
  final int novelId;

  @override
  ConsumerState<NovelDetailScreen> createState() => _NovelDetailScreenState();
}

class _NovelDetailScreenState extends ConsumerState<NovelDetailScreen> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);
  final _barGroup = GlobalKey();
  final _currentRow = GlobalKey();
  final _contentsTop = GlobalKey();
  bool _newestFirst = false;
  NovelChapterFilter _filter = NovelChapterFilter.all;
  final _foldedVolumes = <double>{};
  final _foldedNodes = <String>{};
  bool _errorShown = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.offset);
    Future.microtask(() => ref.read(novelPageProvider(widget.novelId).notifier).load());
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  NovelPageNotifier get _model => ref.read(novelPageProvider(widget.novelId).notifier);

  void _open(NovelChapterRecord? chapter, {NovelReaderArgs? args}) {
    final id = chapter?.id;
    if (id == null) return;
    context.push(NovelRoutes.reader(widget.novelId, id), extra: args);
  }

  /// "Edit categories": tick the categories the novel is in, or add one.
  Future<void> _editCategories() async {
    await showSourcesSheet<void>(
      context,
      title: context.l10n.novelsDetailCategories,
      heightFactor: 0.6,
      builder: (_) => _CategorySheet(novelId: widget.novelId, addToLibrary: false, onNew: _newCategory),
    );
  }

  /// Shares the novel's page when it has one, else its title.
  Future<void> _share(NovelSnapshot snap) async {
    final url = await ref.read(novelHubProvider).novelPageUrl(snap.novel);
    if (!mounted) return;
    final text = url?.toString() ?? snap.novel.title;
    await ref.read(detailsPlatformProvider).share(context, text: text, subject: snap.novel.title);
  }

  /// The novel's own page on its site in the web view; back from it refreshes (iOS `webViewSheet { refresh }`).
  Future<void> _openWeb(NovelSnapshot snap) async {
    final url = await ref.read(novelHubProvider).novelPageUrl(snap.novel);
    if (url == null) return;
    await openNovelWebPage(ref, url);
    if (mounted) unawaited(_model.refresh());
  }

  Future<void> _newCategory() async {
    final controller = TextEditingController();
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.novelsDetailNewCategory),
        content: Padding(padding: const EdgeInsets.only(top: 8), child: CupertinoTextField(controller: controller, placeholder: dialog.l10n.novelsDetailCategoryName, autofocus: true)),
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, controller.text), child: Text(dialog.l10n.novelsDetailAdd)),
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonCancel)),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name.trim().isNotEmpty) _model.createCategory(name);
  }

  Future<void> _bookFiles(NovelSnapshot snap, {required bool readWhenDone}) async {
    final result = await ref.read(novelPlatformProvider).openBookFiles(context, snap.novel, readWhenDone: readWhenDone);
    if (result == null || !mounted) return;
    final route = YorinPageRoute<void>(builder: (_) => NovelDetailScreen(novelId: result.novelId));
    // The book took the entry's place: its page gives way to the book's (Back goes where this page came from).
    // Otherwise (Open, or Download & read of a novel with chapters) the book opens on top.
    if (result.replace) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  Future<void> _showActionError(NovelPageData page) async {
    if (_errorShown || page.actionError == null) return;
    _errorShown = true;
    final check = page.actionCheck;
    final pass = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.novelsDetailDownloadFailed),
        content: Text(page.actionError!),
        actions: [
          if (check != null) CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.l10n.novelsDetailPassCheck)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.l10n.commonOk)),
        ],
      ),
    );
    _errorShown = false;
    _model.dismissAction();
    if (pass == true && check != null) {
      await openNovelWebPage(ref, check, check: true);
      if (mounted) unawaited(_model.refresh());
    }
  }

  /// "Current": scrolls the Contents to the chapter Continue opens.
  void _scrollToCurrent(int index) {
    final row = _currentRow.currentContext;
    if (row != null) {
      unawaited(Scrollable.ensureVisible(row, alignment: 0.5, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut));
      return;
    }
    // Not built yet (far down a long list): jump near it, then centre it.
    final top = _contentsTop.currentContext?.findRenderObject() as RenderBox?;
    if (top == null || !top.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(top);
    final base = viewport?.getOffsetToReveal(top, 0).offset ?? _scroll.offset;
    final target = (base + 60 + index * 52.0).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final built = _currentRow.currentContext;
      if (built != null && mounted) unawaited(Scrollable.ensureVisible(built, alignment: 0.5, duration: const Duration(milliseconds: 250)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(novelSnapshotProvider(widget.novelId));
    final page = ref.watch(novelPageProvider(widget.novelId));
    final palette = context.palette;
    final l10n = context.l10n;
    if (page.actionError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showActionError(page));
    }
    final snap = snapshot.value;
    if (snap == null) {
      return InlineTitlePage(
        title: '',
        child: snapshot.isLoading
            ? const _SkeletonHero()
            : EmptyStateView(icon: CupertinoIcons.book, title: l10n.novelsDetailNotFound),
      );
    }
    final platform = ref.watch(novelPlatformProvider);
    final hub = ref.watch(novelHubProvider);
    final novel = snap.novel;
    final local = _model.isLocal(snap);
    final state = novelPageStateOf(novel, snap.chapters, platform: platform, bookFiles: page.offersBookFiles, fileMissing: page.fileMissing);
    final pace = ref.watch(novelPaceProvider);
    final wpm = pace.wordsPerMinute;
    final catalog = ref.watch(novelCatalogDetailsProvider(widget.novelId));
    final details = switch (catalog) {
      DetailsStatusLinked(:final details) => details,
      _ => null,
    };
    final merged = NovelDetailsPage.merge(
      NovelEntryFields(
        description: novel.description,
        genres: [for (final g in (novel.genre ?? '').split(',')) if (g.trim().isNotEmpty) g.trim()],
        coverUrl: novel.coverUrl,
      ),
      details,
    );
    final words = page.words;
    final chapters = snap.chapters;
    final totalWords = NovelPageMath.totalWords(chapters, words, isBook: state.isBook);
    final progress = NovelPageMath.progress(chapters, totalWords: totalWords, words: words);
    final minutesPerChapter = NovelReadingMath.minutes(pace.wordsPerChapter(widget.novelId).toDouble(), wordsPerMinute: wpm);
    final exactLeft = NovelPageMath.minutes(chapters, words, total: false, isBook: state.isBook, wordsPerMinute: wpm);
    final minutesLeft = exactLeft ?? chapters.length * (1 - progress) * minutesPerChapter;
    final totalMinutes = NovelPageMath.minutes(chapters, words, total: true, isBook: state.isBook, wordsPerMinute: wpm);
    final next = NovelContinue.chapter(chapters);
    final started = NovelContinue.hasStarted(chapters);
    final finished = snap.finished;
    final layout = ref.watch(titleLayoutProvider(TitlePageKind.books));
    final webUrl = ref.watch(_pageUrlProvider(novel.id ?? -1)).value;
    final canWeb = !local && novel.sourceId != NovelIds.trackerSourceId && !state.isBook;
    final canDownload = state.chapterList && state.entry == NovelEntryKind.web && !local && chapters.isNotEmpty;
    final trackedBy = [for (final t in snap.tracks) ?TrackerId.fromId(t.trackerId)];
    final online = ref.watch(novelOnlineProvider).value ?? true;
    final offline = !online && !local;
    // Just under the bar, as the manga page (whose padding, read inside the scaffold, already covers the bar): this
    // context is outside the scaffold, so its padding is the status bar only and the bar's height is added here.
    final headerTop = MediaQuery.paddingOf(context).top + NavBarMetrics.height + 2;

    // MARK: Actions

    List<YorinMenuEntry> downloadEntries() {
      final unread = [for (final c in chapters) if (!c.read && !c.downloaded) c];
      return [
        YorinMenuAction(
          label: l10n.novelsDetailDownloadNext5,
          icon: CupertinoIcons.arrow_down_circle,
          disabled: unread.isEmpty,
          onTap: () => _model.download(unread.take(5).toList()),
        ),
        YorinMenuAction(
          label: l10n.novelsDetailDownloadAllUnread,
          icon: CupertinoIcons.arrow_down_circle_fill,
          disabled: unread.isEmpty,
          onTap: () => _model.download(unread),
        ),
        YorinMenuAction(
          label: l10n.novelsDetailRemoveDownloads,
          icon: CupertinoIcons.trash,
          destructive: true,
          disabled: !chapters.any((c) => c.downloaded),
          onTap: () => _model.removeDownloads(chapters),
        ),
      ];
    }

    String libraryLabel() {
      if (!novel.favorite) return l10n.novelsDetailAddToLibrary;
      final names = [for (final c in snap.categories) if (snap.categoryIds.contains(c.id)) c.name];
      return names.firstOrNull ?? l10n.novelsDetailInLibrary;
    }

    List<YorinMenuEntry> libraryEntries() => [
          YorinMenuAction(
            label: novel.favorite ? l10n.novelsDetailRemoveFromLibrary : l10n.novelsDetailAddToLibrary,
            icon: CupertinoIcons.bookmark,
            symbol: novel.favorite ? 'bookmark.slash' : 'bookmark',
            onTap: () => _model.setFavorite(!novel.favorite),
          ),
          if (snap.categories.isNotEmpty) ...[
            YorinMenuHeader(l10n.novelsDetailCategories),
            for (final category in snap.categories)
              YorinMenuAction(
                label: category.name,
                selected: snap.categoryIds.contains(category.id),
                onTap: () => _model.toggleCategory(category),
              ),
            const YorinMenuDivider(),
          ],
          YorinMenuAction(label: l10n.novelsDetailNewCategoryEllipsis, icon: CupertinoIcons.plus, onTap: _newCategory),
        ];

    void openTracking() {
      if (platform.canTrack) unawaited(platform.openTracking(context, novel));
    }

    final barItems = <TitleAction, TitleBarItem>{
      TitleAction.library: TitleBarItem(
        label: libraryLabel(),
        icon: novel.favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
        filled: novel.favorite,
        menu: libraryEntries,
        semanticLabel: l10n.novelsDetailLibraryLabel(libraryLabel()),
      ),
      if (platform.canTrack)
        TitleAction.tracking: TitleBarItem(
          label: trackedBy.isEmpty ? l10n.novelsDetailTracking : l10n.novelsDetailTracked,
          icon: CupertinoIcons.arrow_2_circlepath,
          filled: trackedBy.isNotEmpty,
          glyph: trackedBy.isEmpty ? null : TrackerLogo(tracker: trackedBy.first, size: 24),
          semanticLabel: trackedBy.isEmpty ? l10n.novelsDetailTracking : l10n.novelsDetailTrackedOn(trackedBy.map((t) => t.title).join(', ')),
          onTap: openTracking,
        ),
      if (canWeb)
        TitleAction.webView: TitleBarItem(
          label: l10n.novelsDetailWebView,
          icon: CupertinoIcons.globe,
          semanticLabel: l10n.novelsDetailOpenPageInWebView,
          onTap: () => _openWeb(snap),
        ),
      TitleAction.share: TitleBarItem(
        label: l10n.novelsDetailShare,
        icon: CupertinoIcons.share,
        semanticLabel: webUrl == null ? l10n.novelsDetailShare : l10n.novelsDetailShareLink,
        onTap: () => _share(snap),
      ),
      if (canDownload) TitleAction.download: TitleBarItem(label: l10n.novelsDetailDownload, icon: CupertinoIcons.arrow_down_circle, menu: downloadEntries),
    };

    List<YorinMenuEntry> moreEntries() {
      final inBar = layout.shownButtons(barItems.keys.toSet());
      final actions = <TitleAction, List<YorinMenuEntry>>{
        TitleAction.library: [
          YorinMenuAction(
            label: novel.favorite ? l10n.novelsDetailRemoveFromLibrary : l10n.novelsDetailAddToLibrary,
            icon: CupertinoIcons.bookmark,
            symbol: novel.favorite ? 'bookmark.slash' : 'bookmark',
            onTap: () => _model.setFavorite(!novel.favorite),
          ),
        ],
        if (platform.canTrack)
          TitleAction.tracking: [
            YorinMenuAction(label: l10n.novelsDetailTracking, icon: CupertinoIcons.arrow_2_circlepath, symbol: 'arrow.triangle.2.circlepath', onTap: openTracking),
          ],
        TitleAction.share: [YorinMenuAction(label: l10n.novelsDetailShare, icon: CupertinoIcons.share, onTap: () => _share(snap))],
      };
      final linked = catalog is DetailsStatusLinked;
      final entries = <String, List<YorinMenuEntry>>{
        if (canWeb) 'webView': [YorinMenuAction(label: l10n.novelsDetailOpenInWebView, icon: CupertinoIcons.globe, onTap: () => _openWeb(snap))],
        if (!local && platform.canSearch)
          'searchElsewhere': [
            YorinMenuAction(label: l10n.novelsDetailSearchElsewhere, icon: CupertinoIcons.search, onTap: () => platform.openSearch(context, novel.title)),
          ],
        'details': [
          YorinMenuAction(
            label: linked ? l10n.novelsDetailChangeMatch : l10n.novelsDetailFindDetails,
            icon: CupertinoIcons.link,
            onTap: () => showNovelMatchSheet(context, ref, novel, isLinked: linked),
          ),
          if (linked)
            YorinMenuAction(
              label: l10n.novelsDetailUnlinkDetails,
              icon: CupertinoIcons.xmark_circle,
              destructive: true,
              onTap: () => ref.read(novelCatalogDetailsProvider(widget.novelId).notifier).unlink(),
            ),
        ],
        'editCategories': [YorinMenuAction(label: l10n.novelsDetailEditCategories, icon: CupertinoIcons.folder, onTap: _editCategories)],
        if (canDownload) 'download': downloadEntries(),
        if (canWeb)
          'sourceTools': [
            if (state.updates) YorinMenuAction(label: l10n.novelsDetailRefresh, icon: CupertinoIcons.arrow_clockwise, onTap: _model.refresh),
            if (state.bookFilesAction && platform.canOpenBookFiles)
              YorinMenuAction(label: l10n.novelsDetailDownloadBook, icon: CupertinoIcons.book, onTap: () => _bookFiles(snap, readWhenDone: false)),
            YorinSubmenu(
              label: l10n.novelsDetailKind,
              trailing: novel.kind == NovelKind.light ? l10n.novelsKindLightNovel : l10n.novelsKindWebNovel,
              entries: [
                YorinMenuAction(label: l10n.novelsKindWebNovel, selected: novel.kind == NovelKind.web, onTap: () => _model.setKind(NovelKind.web)),
                YorinMenuAction(label: l10n.novelsKindLightNovel, selected: novel.kind == NovelKind.light, onTap: () => _model.setKind(NovelKind.light)),
              ],
            ),
          ],
        'markRead': [
          YorinMenuAction(
            label: l10n.novelsDetailMarkAllRead,
            icon: CupertinoIcons.checkmark_circle,
            onTap: () => _model.setRead([for (final c in chapters) ?c.id], true),
          ),
          YorinMenuAction(
            label: l10n.novelsDetailMarkAllUnread,
            icon: CupertinoIcons.circle,
            onTap: () => _model.setRead([for (final c in chapters) ?c.id], false),
          ),
        ],
      };
      return [
        for (final action in TitlePageLayout.pinned(inBar: inBar, topShare: layout.topShare)) ...?actions[action],
        for (final id in layout.menuItems(entries.keys.toList())) ...?entries[id],
        const YorinMenuDivider(),
        YorinMenuAction(
          label: l10n.novelsDetailCustomizePage,
          icon: CupertinoIcons.slider_horizontal_3,
          onTap: () => TitlePageEditorSheet.show(
            context,
            TitlePageKind.books,
            content: TitlePreviewContent(
              title: novel.title,
              details: [if (novel.author case final author?) (CupertinoIcons.person, author)],
              inLibrary: novel.favorite,
              cover: NovelCover.novel(novel, radius: 6, fallbackUrl: merged.coverFallback),
            ),
          ),
        ),
      ];
    }

    Future<void> primary() async {
      switch (state.primary) {
        case NovelPrimary.bookFiles:
          await _bookFiles(snap, readWhenDone: true);
        case NovelPrimary.readChapters || NovelPrimary.openEpub || NovelPrimary.openPdf:
          _open(finished && state.primary != NovelPrimary.openPdf ? chapters.firstOrNull : next);
        case NovelPrimary.openExternal:
          await platform.openExternal(context, novel);
        case NovelPrimary.importAgain || NovelPrimary.none:
          break;
      }
    }

    // MARK: Hero

    final meta = NovelDetailTexts.metaLine(
      details: details,
      isBook: state.isBook,
      chapterList: state.chapterList,
      chapterCount: chapters.length,
      badge: state.badge,
      totalMinutes: totalMinutes,
      minutesPerChapter: minutesPerChapter,
      l10n: l10n,
    );
    final kindLine = [state.isBook ? l10n.novelsKindBook : novel.kind.label(l10n), ?novelStatusText(novel.status, l10n)].join(' · ');
    final secondary = palette.secondaryText;

    Widget headerLabel(IconData icon, String text, {Color? color}) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 18, child: Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 14, color: color ?? secondary))),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: IosType.subheadline.copyWith(color: color ?? secondary))),
          ],
        );

    final primaryEnabled = switch (state.primary) {
      NovelPrimary.bookFiles => true,
      NovelPrimary.readChapters || NovelPrimary.openEpub || NovelPrimary.openPdf => next != null,
      _ => false,
    };
    final primaryIcon = state.primary == NovelPrimary.bookFiles
        ? CupertinoIcons.book_fill
        : (state.primary == NovelPrimary.openExternal
            ? CupertinoIcons.arrow_up_right_square
            : (finished && state.primary != NovelPrimary.openPdf ? CupertinoIcons.arrow_counterclockwise : CupertinoIcons.play_fill));
    final primaryButton = _PrimaryButton(
      label: NovelDetailTexts.primaryTitle(primary: state.primary, next: next, finished: finished, started: started, l10n: l10n),
      icon: primaryIcon,
      compact: state.primary == NovelPrimary.openExternal,
      onPressed: state.primary == NovelPrimary.openExternal ? primary : (primaryEnabled ? primary : null),
    );

    final hero = Padding(
      padding: EdgeInsets.fromLTRB(Spacing.l, headerTop, Spacing.l, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 118,
                decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 4))]),
                child: AspectRatio(aspectRatio: 2 / 3, child: NovelCover.novel(novel, radius: 8, fallbackUrl: merged.coverFallback)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    YorinContextMenu(
                      entries: () => [
                        YorinMenuAction(
                          label: l10n.novelsDetailCopyTitle,
                          icon: CupertinoIcons.doc_on_doc,
                          onTap: () => Clipboard.setData(ClipboardData(text: novel.title)),
                        ),
                      ],
                      child: Semantics(
                        header: true,
                        child: Text(novel.title, maxLines: 4, overflow: TextOverflow.ellipsis, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                      ),
                    ),
                    if (details?.series case final series?) ...[
                      const SizedBox(height: 6),
                      Text(NovelDetailsPage.seriesLine(series), style: IosType.subheadline.copyWith(color: secondary)),
                    ],
                    if ((novel.author ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Semantics(
                        button: true,
                        label: l10n.novelsDetailSearchFor(novel.author!),
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: platform.canSearch ? () => platform.openSearch(context, novel.author!) : null,
                          child: headerLabel(CupertinoIcons.person, novel.author!, color: palette.onSurface),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    headerLabel(CupertinoIcons.book, kindLine),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(meta, style: IosType.subheadline.copyWith(color: secondary)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          primaryButton,
          if (progress > 0 || started) ...[
            const SizedBox(height: 10),
            Semantics(
              container: true,
              child: Row(children: [
                Expanded(child: NovelProgressBar(value: progress, height: 4, track: palette.onSurface.withValues(alpha: 0.15))),
                const SizedBox(width: 10),
                Flexible(
                  flex: 3,
                  child: Text(
                    NovelDetailTexts.progressLine(progress: progress, minutesLeft: minutesLeft, chapters: chapters, current: next, l10n: l10n),
                    style: IosType.caption.copyWith(color: secondary, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 10),
          TitleActionBar(layout: layout, items: barItems, card: palette.card(dark: context.isDark)),
          if (state.primary == NovelPrimary.importAgain) ...[
            const SizedBox(height: 14),
            Text(l10n.novelsDetailFileGone, style: IosType.footnote.copyWith(color: secondary)),
          ] else if (state.reader == NovelReaderKind.external && state.badge != null) ...[
            const SizedBox(height: 14),
            Text(l10n.novelsDetailCantRead(state.badge!), style: IosType.footnote.copyWith(color: secondary)),
          ],
          if (page.failure case final failure?) ...[
            const SizedBox(height: 14),
            _FailureBanner(
              failure: failure,
              retry: _model.refresh,
              openWebView: (url) async {
                await openNovelWebPage(ref, url, check: true);
                if (mounted) unawaited(_model.refresh());
              },
            ),
          ],
        ],
      ),
    );

    // MARK: About and stats

    final stats = <(String, String)>[
      if (state.chapterList && chapters.isNotEmpty) ...[
        (NovelDetailTexts.grouped(chapters.length), l10n.novelsDetailStatChapters(chapters.length)),
        (l10n.novelsDetailStatMinutes(minutesPerChapter.round()), l10n.novelsDetailStatPerChapter),
      ],
      if (details?.rating case final rating? when rating > 0) ('★ ${rating.toStringAsFixed(1)}', l10n.novelsDetailStatRating),
      if (details?.year case final year?) ('$year', l10n.novelsDetailStatYear),
      if (snap.tracks.firstOrNull case final first? when first.score > 0)
        if (TrackerId.fromId(first.trackerId) case final tracker?) ('★ ${NovelDetailTexts.score(first.score)}', tracker.title),
    ];
    final about = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((merged.description ?? '').isNotEmpty || merged.genres.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(l10n.novelsDetailAboutHeader, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
                if ((merged.description ?? '').isNotEmpty) ...[const SizedBox(height: 10), MangaDescription(text: merged.description!)],
                if (merged.genres.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final (i, genre) in merged.genres.indexed) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.novelsAccent.withValues(alpha: 0.14)),
                          child: Text(genre, style: IosType.caption.copyWith(color: palette.onSurface)),
                        ),
                      ],
                    ]),
                  ),
                ],
              ]),
            ),
          if (stats.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: ShapeDecoration(
                color: palette.card(dark: context.isDark),
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Row(children: [
                for (final stat in stats.take(4))
                  Expanded(
                    child: MergeSemantics(
                      child: Column(children: [
                        Text(stat.$1, maxLines: 1, style: IosType.subheadline.bold.copyWith(color: palette.onSurface, fontFeatures: const [FontFeature.tabularFigures()])),
                        const SizedBox(height: 2),
                        Text(stat.$2, maxLines: 1, style: IosType.caption2.copyWith(color: secondary)),
                      ]),
                    ),
                  ),
              ]),
            ),
        ],
      ),
    );

    // MARK: Side cards

    Widget card(Widget child) => Container(
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: palette.card(dark: context.isDark),
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: child,
        );
    Widget readingRow(String label, String value) => MergeSemantics(
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(label, style: IosType.subheadline.copyWith(color: context.novelsMuted)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value, textAlign: TextAlign.end, style: IosType.subheadline.copyWith(color: palette.onSurface, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ]),
        );
    Widget readingButton(String label, int count, NovelReaderSheetTab tab) {
      if (count <= 0 || next?.id == null) return readingRow(label, '$count');
      return Semantics(
        button: true,
        label: '$label, $count',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(next, args: NovelReaderArgs(sheet: tab)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(children: [
              Text(label, style: IosType.subheadline.copyWith(color: context.novelsMuted)),
              const Spacer(),
              Text('$count', style: IosType.subheadline.copyWith(color: palette.onSurface, fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(width: 6),
              Icon(CupertinoIcons.chevron_right, size: 12, weight: 700, color: context.novelsMuted),
            ]),
          ),
        ),
      );
    }

    final annotations = snap.bookmarkNotes + snap.highlights;
    final sideCards = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        card(NovelDetailsBlock(
          status: catalog,
          onFind: () => showNovelMatchSheet(context, ref, novel, isLinked: false),
          onRetry: () => ref.read(novelCatalogDetailsProvider(widget.novelId).notifier).load(force: true),
        )),
        if (started || annotations > 0 || chapters.any((c) => c.bookmark))
          card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(header: true, child: Text(l10n.novelsDetailYourReading, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
            if (snap.lastReadDate case final date?) ...[
              const SizedBox(height: 8),
              readingRow(l10n.novelsDetailLastRead, RecentsLogic.timeSpan(date.millisecondsSinceEpoch)),
            ],
            const SizedBox(height: 8),
            readingRow(l10n.novelsDetailRead, l10n.novelsDetailReadOfTotal(chapters.where((c) => c.read).length, chapters.length)),
            const SizedBox(height: 8),
            readingButton(l10n.novelsDetailBookmarks, snap.bookmarkCount, NovelReaderSheetTab.bookmarks),
            const SizedBox(height: 8),
            readingButton(l10n.novelsDetailHighlights, snap.highlights, NovelReaderSheetTab.highlights),
          ])),
        card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(l10n.novelsDetailSource, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
          const SizedBox(height: 6),
          Text(hub.sourceName(novel.sourceId) + (state.badge == null ? '' : ' · ${state.badge}'), style: IosType.subheadline.copyWith(color: palette.onSurface)),
          if (local && state.isBook) ...[
            const SizedBox(height: 6),
            Text(l10n.novelsDetailStoredOnDevice, style: IosType.footnote.copyWith(color: context.novelsMuted)),
          ],
          if (canWeb) ...[
            const SizedBox(height: 6),
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openWeb(snap),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(CupertinoIcons.compass, size: 17, color: context.novelsAccentText),
                    const SizedBox(width: 6),
                    Text(l10n.novelsDetailOpenInWebViewLower, style: IosType.subheadline.semibold.copyWith(color: context.novelsAccentText)),
                  ]),
                ),
              ),
            ),
          ],
        ])),
      ]),
    );

    final Widget more = _BarIcon(icon: CupertinoIcons.ellipsis_circle, label: l10n.novelsDetailMore, menu: moreEntries, group: layout.topShare ? _barGroup : null);
    final Widget trailing = layout.topShare
        ? GlassToolbarGroup(key: _barGroup, children: [_ShareIcon(onTap: () => _share(snap)), more])
        : SizedBox.square(dimension: NavBarMetrics.button, child: LiquidGlass(shape: const CircleBorder(), child: more));

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        scrollsUnder: true,
        // iOS: the default system inline bar; it fills once the content scrolls under it (`NovelDetailView`).
        trailing: trailing,
      ),
      child: Stack(children: [
        // Behind the list, full width; it follows the header as the list scrolls (as the manga page).
        ValueListenableBuilder<double>(
          valueListenable: _offset,
          builder: (context, offset, child) => Positioned(
            left: 0,
            right: 0,
            top: headerTop - MangaHeaderBackdrop.overhang - offset,
            height: MangaHeaderBackdrop.height,
            child: child!,
          ),
          child: MangaHeaderBackdrop(url: merged.coverUrl),
        ),
        CustomScrollView(
          controller: _scroll,
          slivers: [
            CupertinoSliverRefreshControl(onRefresh: _model.refresh),
            SliverToBoxAdapter(child: hero),
            SliverToBoxAdapter(child: about),
            ..._contentsSlivers(context, snap, state, page, wpm, offline: offline, totalMinutes: totalMinutes, local: local),
            const SliverToBoxAdapter(child: SizedBox(height: 20)),
            SliverToBoxAdapter(child: sideCards),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
            const SliverBottomInset(),
          ],
        ),
      ]),
    );
  }

  List<Widget> _contentsSlivers(
    BuildContext context,
    NovelSnapshot snap,
    NovelPageState state,
    NovelPageData page,
    double wpm, {
    required bool offline,
    required double? totalMinutes,
    required bool local,
  }) {
    final shows = (state.chapterList || (state.contents == NovelContentsKind.outline && page.outline.isNotEmpty)) &&
        state.contents != NovelContentsKind.none;
    if (!shows) return const [];
    final palette = context.palette;
    final l10n = context.l10n;
    final chapters = snap.chapters;
    final byId = NovelContinue.byId(chapters);
    final continueChapter = NovelContinue.chapter(chapters);
    final started = NovelContinue.hasStarted(chapters);
    final query = _query.text;
    final List<NovelContentsRow> rows = switch (state.contents) {
      NovelContentsKind.toc => NovelContentsRows.book(page.bookTree, folded: _foldedNodes, query: query, wordsPerMinute: wpm),
      NovelContentsKind.chapters => NovelContentsRows.web(
          offline ? [for (final c in chapters) if (c.downloaded) c] : chapters,
          folded: _foldedVolumes,
          query: query,
          newestFirst: _newestFirst,
          filter: _filter,
        ),
      NovelContentsKind.outline => NovelContentsRows.outline(page.outline, query: query, currentPage: page.pdfSavedPage),
      NovelContentsKind.none => const [],
    };
    // The row of the chapter Continue opens.
    String? currentId;
    if (continueChapter?.id != null && started) {
      if (state.contents == NovelContentsKind.outline) {
        currentId = rows.where((r) => r.readState == NovelReadState.current).firstOrNull?.id;
      } else if (state.contents == NovelContentsKind.toc) {
        currentId = NovelContents.nodeFor(continueChapter!.id!, page.bookTree)?.id;
      } else {
        currentId = 'c${continueChapter!.id}';
      }
    }
    final currentIndex = currentId == null ? -1 : rows.indexWhere((r) => r.id == currentId);

    void toggleFold(NovelContentsRow row) {
      setState(() {
        final key = NovelContentsRows.volumeKey(row);
        if (key != null) {
          _foldedVolumes.contains(key) ? _foldedVolumes.remove(key) : _foldedVolumes.add(key);
        } else {
          _foldedNodes.contains(row.id) ? _foldedNodes.remove(row.id) : _foldedNodes.add(row.id);
        }
      });
    }

    void tapRow(NovelContentsRow row) {
      if (row.page != null) {
        _open(chapters.firstOrNull, args: NovelReaderArgs(pdfPage: row.page));
      } else if (row.chapterId != null) {
        _open(byId[row.chapterId]);
      } else if (row.foldable) {
        toggleFold(row);
      }
    }

    List<YorinMenuEntry> rowActions(NovelChapterRecord record) => [
          YorinMenuAction(
            label: record.bookmark ? l10n.novelsDetailUnbookmark : l10n.novelsDetailBookmark,
            icon: CupertinoIcons.bookmark,
            symbol: record.bookmark ? 'bookmark.slash' : 'bookmark',
            onTap: () => _model.setBookmark([record.id!], !record.bookmark),
          ),
          if (!local)
            YorinMenuAction(
              label: record.downloaded ? l10n.novelsDetailRemoveDownload : l10n.novelsDetailDownload,
              icon: record.downloaded ? CupertinoIcons.trash : CupertinoIcons.arrow_down_circle,
              onTap: () => record.downloaded ? _model.removeDownloads([record]) : _model.download([record]),
            ),
        ];

    // The card's lines: the search field, a placeholder or message, then the rows.
    final lines = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
        child: SizedBox(
          height: 36,
          child: ScrollQuiet(child: CupertinoSearchTextField(
            controller: _query,
            placeholder: l10n.novelsDetailSearchContents,
            autocorrect: false,
            style: IosType.body.copyWith(color: palette.onSurface),
            onChanged: (_) => setState(() {}),
            decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(10)),
          )),
        ),
      ),
      if (chapters.isEmpty)
        if (page.refreshing || page.loading)
          for (var i = 0; i < 6; i++)
            Container(
              height: 44,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              child: Container(height: 14, width: 180, decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(4))),
            )
        else if (page.failure == null)
          _message(context, state.contents == NovelContentsKind.toc ? l10n.novelsDetailNoContents : l10n.novelsDetailNoChaptersYet)
        else
          const SizedBox.shrink()
      else if (rows.isEmpty)
        _message(context, offline ? l10n.novelsDetailNoneDownloaded : l10n.novelsDetailNoMatch),
    ];
    final fixed = lines.length;
    final count = fixed + rows.length;
    final cardColor = palette.card(dark: context.isDark);
    const radius = Radius.circular(26);

    return [
      SliverToBoxAdapter(
        child: Padding(
          key: _contentsTop,
          padding: const EdgeInsets.fromLTRB(Spacing.l + Spacing.l, 20, Spacing.l, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(
                  header: true,
                  child: Text(offline ? l10n.novelsDetailOfflineContents : l10n.novelsDetailContents, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                ),
                if (chapters.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    NovelDetailTexts.contentsSummary(
                      contents: state.contents,
                      chapterCount: chapters.length,
                      outlineCount: page.outline.length,
                      totalMinutes: totalMinutes,
                      l10n: l10n,
                    ),
                    style: IosType.caption.copyWith(color: context.novelsMuted),
                  ),
                ],
              ]),
            ),
            if (currentId != null && currentIndex >= 0)
              Semantics(
                button: true,
                label: l10n.novelsDetailJumpToCurrent,
                excludeSemantics: true,
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  onPressed: () => _scrollToCurrent(fixed + currentIndex),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    // The header HStack's `.foregroundStyle(.primary)` draws Current and the filter in the label colour.
                    Icon(CupertinoIcons.scope, size: 16, color: palette.onSurface),
                    const SizedBox(width: 4),
                    Text(l10n.novelsDetailCurrent, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  ]),
                ),
              ),
            if (state.contents == NovelContentsKind.chapters)
              YorinMenuButton(
                semanticLabel: l10n.novelsDetailSortFilter(_newestFirst ? l10n.novelsDetailNewestFirstLower : l10n.novelsDetailOldestFirstLower),
                alignEnd: true,
                // Two Pickers in a Menu draw inline, each its own group with the choice checked, as the manga chapter
                // sort menu (`ChapterSectionHeader.sortMenu`).
                entries: () => [
                  YorinMenuAction(label: l10n.novelsDetailOldestFirst, selected: !_newestFirst, onTap: () => setState(() => _newestFirst = false)),
                  YorinMenuAction(label: l10n.novelsDetailNewestFirst, selected: _newestFirst, onTap: () => setState(() => _newestFirst = true)),
                  const YorinMenuDivider(),
                  for (final f in NovelChapterFilter.values)
                    YorinMenuAction(label: _filterTitle(l10n, f), selected: _filter == f, onTap: () => setState(() => _filter = f)),
                ],
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    _filter == NovelChapterFilter.all
                        ? CupertinoIcons.line_horizontal_3_decrease_circle
                        : CupertinoIcons.line_horizontal_3_decrease_circle_fill,
                    color: palette.onSurface,
                  ),
                ),
              ),
          ]),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        sliver: SliverList.builder(
          itemCount: count,
          itemBuilder: (context, index) {
            final first = index == 0;
            final last = index == count - 1;
            Widget line;
            if (index < fixed) {
              line = lines[index];
            } else {
              final row = rows[index - fixed];
              final record = row.chapterId == null ? null : byId[row.chapterId];
              final isCurrent = row.id == currentId;
              Widget content = YorinContextMenu(
                previewBackground: cardColor,
                enabled: record?.id != null,
                onTap: () => tapRow(row),
                entries: () => record?.id == null
                    ? const []
                    : [
                        YorinMenuAction(
                          label: record!.read ? l10n.novelsDetailMarkUnread : l10n.novelsDetailMarkRead,
                          icon: record.read ? CupertinoIcons.circle : CupertinoIcons.checkmark_circle,
                          onTap: () => _model.setRead([record.id!], !record.read),
                        ),
                        ...rowActions(record),
                      ],
                child: ColoredBox(
                  color: cardColor,
                  child: NovelContentsRowView(row: row, isCurrent: isCurrent, onFold: () => toggleFold(row)),
                ),
              );
              if (record?.id != null) {
                final r = record!;
                content = RowSwipeActions(
                  leading: [
                    RowSwipeAction(
                      label: r.read ? l10n.novelsDetailUnread : l10n.novelsDetailRead,
                      icon: r.read ? CupertinoIcons.circle : CupertinoIcons.checkmark_circle,
                      color: CupertinoColors.systemBlue.resolveFrom(context),
                      onTap: () => _model.setRead([r.id!], !r.read),
                    ),
                  ],
                  trailing: [
                    RowSwipeAction(
                      label: r.bookmark ? l10n.novelsDetailUnbookmark : l10n.novelsDetailBookmark,
                      icon: r.bookmark ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
                      color: CupertinoColors.systemOrange.resolveFrom(context),
                      onTap: () => _model.setBookmark([r.id!], !r.bookmark),
                    ),
                    if (!local)
                      RowSwipeAction(
                        label: r.downloaded ? l10n.novelsDetailRemoveDownload : l10n.novelsDetailDownload,
                        icon: r.downloaded ? CupertinoIcons.trash : CupertinoIcons.arrow_down_circle,
                        color: (r.downloaded ? CupertinoColors.systemRed : CupertinoColors.systemGreen).resolveFrom(context),
                        onTap: () => r.downloaded ? _model.removeDownloads([r]) : _model.download([r]),
                      ),
                  ],
                  child: content,
                );
              }
              line = KeyedSubtree(key: isCurrent ? _currentRow : null, child: content);
            }
            return ClipRRect(
              borderRadius: BorderRadius.vertical(top: first ? radius : Radius.zero, bottom: last ? radius : Radius.zero),
              child: ColoredBox(
                color: cardColor,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  line,
                  // Rows below the search field have separators; the field's is hidden.
                  if (!last && index >= fixed - 1 && index >= 1)
                    Container(height: 0.5, margin: const EdgeInsets.only(left: Spacing.l), color: palette.onSurface.withValues(alpha: 0.12)),
                ]),
              ),
            );
          },
        ),
      ),
    ];
  }

  static String _filterTitle(L10n l10n, NovelChapterFilter filter) => switch (filter) {
        NovelChapterFilter.all => l10n.novelsDetailFilterAll,
        NovelChapterFilter.unread => l10n.novelsDetailUnread,
        NovelChapterFilter.downloaded => l10n.novelsDetailFilterDownloaded,
      };

  static Widget _message(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
        child: Text(text, style: IosType.body.copyWith(color: context.novelsMuted)),
      );
}

/// The page's main button (iOS `primaryButton`): the novels accent capsule, 54 high, icon and bold headline.
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.icon, required this.onPressed, this.compact = false});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// "Open in another app": 44 high, subheadline semibold.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final style = compact ? IosType.subheadline.semibold : IosType.headline.bold;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 44 : 54),
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: context.novelsAccent, shape: const StadiumBorder()),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: compact ? 16 : 18, color: context.novelsOnAccent),
              const SizedBox(width: 8),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(color: context.novelsOnAccent))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A load failure under the hero (iOS `failureBanner`): the message, Retry and, for a browser check, Open in web view.
class _FailureBanner extends StatelessWidget {
  const _FailureBanner({required this.failure, required this.retry, required this.openWebView});
  final NovelLoadFailure failure;
  final VoidCallback retry;
  final void Function(Uri url) openWebView;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget bordered(String title, VoidCallback onTap) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          minimumSize: const Size(44, 44),
          color: palette.onSurface.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(22),
          onPressed: onTap,
          child: Text(title, style: IosType.subheadline.copyWith(color: context.novelsAccentText)),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(
        color: palette.onSurface.withValues(alpha: 0.06),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(CupertinoIcons.exclamationmark_triangle, size: 14, color: context.novelsMuted),
          const SizedBox(width: 6),
          Expanded(child: Text(failure.message, style: IosType.footnote.copyWith(color: context.novelsMuted))),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          bordered(context.l10n.commonRetry, retry),
          if (failure.challenge case final url?) bordered(context.l10n.novelsDetailOpenInWebViewLower, () => openWebView(url)),
        ]),
      ]),
    );
  }
}

/// While the novel loads (iOS `skeletonHero`): a cover block and redacted lines.
class _SkeletonHero extends StatelessWidget {
  const _SkeletonHero();

  @override
  Widget build(BuildContext context) {
    final fill = context.palette.onSurface.withValues(alpha: 0.08);
    Widget bar(double width, double height) =>
        Container(width: width, height: height, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(4)));
    return Semantics(
      label: context.l10n.novelsDetailLoading,
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 16, 16, 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 118, height: 177, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(10))),
            const SizedBox(width: 16),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              bar(90, 12),
              const SizedBox(height: 8),
              bar(180, 22),
              const SizedBox(height: 8),
              bar(120, 13),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// A top-bar icon that opens a menu (More), from its glass group as on iOS.
class _BarIcon extends StatelessWidget {
  const _BarIcon({required this.icon, required this.label, required this.menu, this.group});
  final IconData icon;
  final String label;
  final List<YorinMenuEntry> Function() menu;
  final GlobalKey? group;

  Rect? _groupRect() {
    final box = group?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) => YorinMenuButton(
        entries: menu,
        semanticLabel: label,
        alignEnd: true,
        anchor: group == null ? null : _groupRect,
        child: SizedBox(
          width: 48,
          height: NavBarMetrics.button,
          child: Center(child: Icon(icon, size: 24, color: context.palette.onSurface)),
        ),
      );
}

/// The top bar's Share (iOS `ShareLink`): the share sheet at once.
class _ShareIcon extends StatelessWidget {
  const _ShareIcon({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: context.l10n.novelsDetailShare,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: NavBarMetrics.button,
            child: Center(child: Icon(CupertinoIcons.share, size: 24, color: context.palette.onSurface)),
          ),
        ),
      );
}

class _CategorySheet extends ConsumerWidget {
  const _CategorySheet({required this.novelId, required this.addToLibrary, required this.onNew});
  final int novelId;
  final bool addToLibrary;

  /// "New category…": closes the sheet and asks for the name.
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(novelSnapshotProvider(novelId)).value;
    if (snap == null) return const SizedBox.shrink();
    final model = ref.read(novelPageProvider(novelId).notifier);
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.only(bottom: 40).plusBottomInset(context),
      children: [
        GroupedSection(children: [
          for (final category in snap.categories)
            PressableRow(
              minHeight: 44,
              onTap: () => model.toggleCategory(category),
              child: Row(children: [
                Expanded(child: Text(category.name, style: IosType.body.copyWith(color: palette.onSurface))),
                if (snap.categoryIds.contains(category.id)) Icon(CupertinoIcons.checkmark, size: 18, color: context.novelsAccent),
              ]),
            ),
          PressableRow(
            minHeight: 44,
            onTap: () {
              Navigator.of(context).pop();
              onNew();
            },
            child: Row(children: [
              Icon(CupertinoIcons.plus, size: 18, color: context.novelsAccentText),
              const SizedBox(width: 8),
              Text(context.l10n.novelsDetailNewCategoryEllipsis, style: IosType.body.copyWith(color: context.novelsAccentText)),
            ]),
          ),
        ]),
      ],
    );
  }
}
