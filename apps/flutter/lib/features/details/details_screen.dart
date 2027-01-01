import 'dart:async';
import 'dart:math' as math;

import '../../data/tracking/tracking_manager.dart' show trackingManagerProvider;
import '../library/title_aliases.dart' show titleAliasesProvider;
import '../../l10n/l10n.dart';
import '../account/sync/continuity.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import '../../app/routes.dart';
import '../../app/shell.dart' show downloadedOnlyActiveProvider;
import '../../data/db/records.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/adaptive_layout.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/refresh_control.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../data/db/scanlator_filter.dart';
import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import '../../app/social_features.dart';
import '../../data/account/account_models.dart' show SharedTitle;
import '../../data/account/cloud_row.dart' show CloudKeys;
import '../../data/settings/setting_keys.dart' show SettingKeys;
import '../account/account_controller.dart';
import '../account/friends/recommend_sheet.dart' show showRecommendSheet;
import '../browse/source_settings_page.dart';
import '../habits/personal_details_rows.dart';
import '../habits/today_views.dart' show CatchUpBanner;
import '../reader/page_bookmarks.dart';
import '../reader/reader_args.dart';
import '../settings/settings_format.dart' show formattedDate;
import '../settings/settings_providers.dart' show stringSettingProvider;
import '../tracking/tracker_read_prompt.dart';
import '../settings/settings_keys.dart';
import '../settings/title_page_layout.dart';
import '../sources/migration_screens.dart' show pushMigration;
import '../settings/title_pages_screen.dart' show TitlePageEditorSheet, TitlePreviewContent;
import '../../design/widgets/cover_image.dart' show CoverImage;
import 'chapter_flags.dart';
import 'chapter_swipe.dart';
import 'chapter_row.dart';
import 'custom_covers.dart';
import 'details_hooks.dart';
import 'details_model.dart';
import 'details_providers.dart';
import 'details_rows.dart';
import 'details_sheets.dart';
import 'duplicate_manga.dart';
import 'manga_header.dart';
import 'suggestions/suggestions_providers.dart' show SuggestionsSeries, suggestionsRowsProvider;
import 'suggestions/suggestions_section.dart';
import 'reading_pace.dart';
import 'title_action_bar.dart';
import 'chapter_scrubber.dart';
import 'chapter_scrubber_math.dart';
import 'manga_quick_row.dart';
import '../../design/widgets/tablet_title.dart';
import '../../design/widgets/yorin_page_route.dart';

part 'details_tablet.dart';

/// The sources iOS treats as `ConfigurableSource` (JSSource and the `InstalledSource` runtimes).
const configurableSourceKinds = {SourceKind.js, SourceKind.mihon, SourceKind.aidoku, SourceKind.suwayomi};

/// The trackers a title is linked to, for the bar's "Tracked" state.
final _linkedTrackersProvider = FutureProvider.autoDispose.family<List<String>, int>((ref, mangaId) async {
  final tracking = ref.watch(detailsTrackingProvider);
  final linked = tracking?.linkedTrackers;
  if (linked == null) return const [];
  return linked(mangaId);
});

/// Manga details (iOS `MangaDetailsView`): an inset-grouped page whose header (cover, details, the action bar,
/// description and genres) sits over the blurred cover backdrop reaching under the glass navigation bar, then "More
/// like this", the chapter section header with the sort menu and filter sheet, the chapters on one card (context
/// menus, swipe actions, selection with a bottom toolbar), and the floating Start / Continue reading button.
class MangaDetailsScreen extends ConsumerStatefulWidget {
  const MangaDetailsScreen({super.key, required this.sourceId, required this.manga});

  final int sourceId;
  final SourceManga? manga;

  @override
  ConsumerState<MangaDetailsScreen> createState() => _MangaDetailsScreenState();
}

class _MangaDetailsScreenState extends ConsumerState<MangaDetailsScreen> {
  final _selected = <int>{};
  bool _selecting = false;

  /// The Share and More glass group in the bar; its menus open from the whole group.
  final _barGroup = GlobalKey();

  /// The categories a just-removed title was in, while "Removed from library" offers Undo.
  Set<int>? _removedFrom;
  Timer? _undoTimer;

  /// Downloaded chapters' page counts read from their folders, once each (iOS `MangaDetailsModel.downloadedPages`).
  final Map<int, int> _downloadedPages = {};
  final Set<int> _pagesAsked = {};

  /// iOS `updateTimeEstimates`: reads the page count of each unread downloaded chapter not counted yet.
  void _countDownloadedPages(DetailsState state, Set<int>? downloadedIds) {
    final manga = state.manga;
    if (manga == null || downloadedIds == null || downloadedIds.isEmpty) return;
    final gateway = ref.read(downloadsGatewayProvider);
    for (final chapter in state.chapters) {
      final id = chapter.id;
      if (id == null || chapter.read || !downloadedIds.contains(id) || !_pagesAsked.add(id)) continue;
      unawaited(gateway.downloadedPageCount(chapter, manga).then((count) {
        if (count != null && mounted) setState(() => _downloadedPages[id] = count);
      }));
    }
  }

  /// The list's scroll offset: the backdrop behind the list follows the header with it.
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.offset);
  }

  /// Handoff: "viewing this manga" while the page is open (iOS `.mangaHandoff(manga)`).
  HandoffPublisher? _handoff;

  void _advertiseHandoff(MangaRecord? manga, MangaSource? source) {
    if (manga == null) return;
    final activity = Handoff.manga(
      sourceId: manga.source,
      url: manga.url,
      title: manga.title,
      thumbnail: manga.thumbnailUrl,
      webUrl: Handoff.webUrl(manga.url, source),
    );
    _handoff ??= ref.read(handoffPublisherProvider.notifier);
    // After the frame: a provider must not change while widgets build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _handoff?.advertise(this, activity);
    });
  }

  @override
  void dispose() {
    _handoff?.withdraw(this);
    _undoTimer?.cancel();
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  /// iOS `AdaptiveLayout.isPadRegular(sizeClass)`: a tablet (the screen's short side 600 points or more) in a window
  /// of regular width.
  static bool _isPadRegular(BuildContext context) {
    final display = View.of(context).display;
    final screen = display.size / display.devicePixelRatio;
    return screen.shortestSide >= 600 && MediaQuery.sizeOf(context).width >= 600;
  }

  MangaKey get _key => MangaKey(widget.sourceId, widget.manga!);
  DetailsNotifier get _model => ref.read(detailsModelProvider(_key).notifier);

  void _startSelecting([int? id]) => setState(() {
        _selecting = true;
        if (id != null) {
          _selected
            ..clear()
            ..add(id);
        }
      });

  void _endSelection() => setState(() {
        _selecting = false;
        _selected.clear();
      });

  void _toggleSelected(ChapterRecord chapter) {
    final id = chapter.id;
    if (id == null) return;
    setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));
  }

  /// Opens the reader on [chapter]: the series' chapters in source order (newest first) without the hidden
  /// scanlators' ones, and the reader's own resume point.
  void _open(DetailsState state, ChapterRecord chapter, {int? startPage}) {
    final manga = state.manga;
    if (manga == null) return;
    final list = [...ScanlatorFilter.visibleFor(state.allChapters, manga, keeping: chapter.id)]
      ..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder));
    final index = list.indexWhere((c) => c.id == chapter.id);
    if (index < 0) return;
    context.push(
      Routes.reader,
      extra: ReaderArgs(
        sourceId: widget.sourceId,
        manga: state.shown,
        chapters: [
          for (final c in list)
            SourceChapter(url: c.url, name: c.name, dateUpload: c.dateUpload, chapterNumber: c.chapterNumber, scanlator: c.scanlator),
        ],
        chapterIndex: index,
        mangaId: manga.id,
        startPage: startPage,
      ),
    );
  }

  // Library ---------------------------------------------------------------------------------------------------------

  List<CategoryRecord> _userCategories(DetailsState state) =>
      state.categories.where((c) => c.id != CategoryRecord.defaultId).toList();

  /// J2K's favourite tap: adds, picking categories when there are any; warns about a same-title entry first.
  Future<void> _addToLibrary(DetailsState state) async {
    if (state.manga == null || state.favorite) return;
    setState(() => _removedFrom = null);
    final warn = ref.read(boolSettingProvider(AppSettingKeys.warnDuplicatesOnAdd));
    final matches = warn ? _model.findDuplicates() : const <MangaRecord>[];
    if (matches.isNotEmpty) {
      // iOS `DuplicateCheck`: the matches with Show entry, Migrate, Add anyway and Cancel.
      final choice = await showDuplicateSheet(
        context,
        manga: state.manga!,
        source: ref.read(sourceByIdProvider(widget.sourceId)),
        matches: matches,
      );
      if (!mounted) return;
      switch (choice) {
        case DuplicateCancel() || DuplicateMigrated():
          return;
        case DuplicateShow(:final manga):
          unawaited(context.push(Routes.manga(manga.source), extra: manga.sourceManga));
          return;
        case DuplicateAddAnyway():
          break;
      }
    }
    if (_userCategories(state).isEmpty) {
      _model.setFavorite(true);
      return;
    }
    await _editCategories(state);
  }

  /// "Remove from library" from the favourite button's menu, with the undo snackbar.
  void _removeFromLibrary(DetailsState state) {
    final previous = {...state.mangaCategories};
    _model.setFavorite(false);
    _undoTimer?.cancel();
    setState(() => _removedFrom = previous);
    // iOS `UndoSnackbar`: announced to VoiceOver, whose users get 12 seconds instead of 5 to reach Undo.
    final screenReader = MediaQuery.accessibleNavigationOf(context);
    if (screenReader) {
      unawaited(SemanticsService.sendAnnouncement(View.of(context), context.l10n.detailsRemovedFromLibrary, Directionality.of(context)));
    }
    _undoTimer = Timer(Duration(seconds: screenReader ? 12 : 5), () {
      if (mounted) setState(() => _removedFrom = null);
    });
  }

  /// The category sheet: Save for a library title, Add for one that is not in the library yet.
  Future<void> _editCategories(DetailsState state) async {
    final chosen = await showCategoryPicker(
      context,
      categories: state.categories,
      chosen: state.mangaCategories,
      create: _model.createCategory,
      confirm: state.favorite ? context.l10n.commonSave : context.l10n.detailsAdd,
    );
    if (chosen == null) return;
    state.favorite ? _model.setCategories(chosen) : _model.setFavorite(true, categories: chosen);
  }

  /// "In library", or the title's category as J2K's button shows it.
  static String _libraryTitle(L10n l10n, List<String> names) => switch (names.length) {
        0 => l10n.detailsInLibrary,
        1 => names.first,
        _ => l10n.detailsCategoryAndMore(names.first, names.length - 1),
      };

  // Links -----------------------------------------------------------------------------------------------------------

  /// iOS `webURL(for:)`: the source's site plus the title's URL (most sources keep relative paths).
  Uri? _webUrl(DetailsState state) => mangaWebUrl(ref.read(sourceByIdProvider(widget.sourceId)), state.shown.url);

  Future<void> _share(DetailsState state) async {
    final url = _webUrl(state);
    final text = url == null ? state.shown.title : '${state.shown.title}\n$url';
    await ref.read(detailsPlatformProvider).share(context, text: text, subject: state.shown.title);
  }

  void _openWeb(DetailsState state) {
    final url = _webUrl(state);
    if (url != null) ref.read(detailsPlatformProvider).openWebView(context, url, title: state.shown.title);
  }

  /// The share menu's entries (`MangaShareItems`): the link (when the title has a web address), and a generated card
  /// with the cover and details.
  List<YorinMenuEntry> _shareItems(DetailsState state) => [
        if (_webUrl(state) != null)
          YorinMenuAction(label: context.l10n.detailsShareLink, icon: CupertinoIcons.link, symbol: 'link', onTap: () => _share(state)),
        YorinMenuAction(
          label: context.l10n.detailsShareAsImage,
          icon: CupertinoIcons.photo_on_rectangle,
          symbol: 'photo.on.rectangle.angled',
          onTap: () => _shareImage(state),
        ),
      ];

  void _shareImage(DetailsState state) {
    final manga = state.manga;
    if (manga == null) return;
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    showShareCardSheet(
      context,
      manga: state.shown,
      mangaId: manga.id,
      chapters: state.chapters,
      sourceName: state.sourceName,
      language: source?.lang,
      url: _webUrl(state),
      coverUrl: state.coverUrl,
      headers: source?.headers ?? const <String, String>{},
    );
  }

  // Chapters --------------------------------------------------------------------------------------------------------

  void _downloadTapped(DetailsState state, ChapterRecord chapter, ChapterDownloadStatus status) {
    final manga = state.manga;
    if (manga == null) return;
    final gateway = ref.read(downloadsGatewayProvider);
    switch (status.state) {
      case DownloadState.none || DownloadState.failed:
        gateway.enqueue([chapter], manga, sourceName: state.sourceName);
      case DownloadState.queued || DownloadState.downloading:
        gateway.cancel(chapter);
      case DownloadState.downloaded:
        gateway.delete([chapter], manga, sourceName: state.sourceName);
    }
  }

  void _setRead(ChapterRecord chapter) {
    HapticFeedback.selectionClick();
    _model.setRead([chapter], !chapter.read);
  }

  void _setBookmark(ChapterRecord chapter) {
    HapticFeedback.selectionClick();
    _model.setBookmark([chapter], !chapter.bookmark);
  }

  /// A chapter's long-press menu (iOS `chapterMenu`).
  List<YorinMenuEntry> _chapterMenu(DetailsState state, ChapterRecord chapter, ChapterDownloadStatus status, bool downloadsOn) {
    final downloaded = status.state == DownloadState.downloaded;
    return [
      YorinMenuAction(
        label: chapter.read ? context.l10n.detailsMarkAsUnread : context.l10n.detailsMarkAsRead,
        icon: chapter.read ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
        onTap: () => _setRead(chapter),
      ),
      YorinMenuAction(
        label: chapter.bookmark ? context.l10n.readerRemoveBookmark : context.l10n.readerBookmark,
        icon: CupertinoIcons.bookmark,
        symbol: chapter.bookmark ? 'bookmark.slash' : 'bookmark',
        onTap: () => _setBookmark(chapter),
      ),
      YorinMenuAction(
        label: context.l10n.detailsMarkPreviousAsRead,
        icon: CupertinoIcons.arrow_down_to_line,
        symbol: 'arrow.down.to.line',
        onTap: () => _model.markPreviousRead(chapter),
      ),
      if (downloadsOn)
        YorinMenuAction(
          label: downloaded ? context.l10n.detailsDeleteDownload : context.l10n.detailsDownload,
          icon: downloaded ? CupertinoIcons.trash : CupertinoIcons.arrow_down_circle,
          onTap: () => _downloadTapped(state, chapter, status),
        ),
      if (!_selecting && chapter.id != null) ...[
        const YorinMenuDivider(),
        YorinMenuAction(label: context.l10n.detailsSelect, icon: CupertinoIcons.checkmark_circle, onTap: () => _startSelecting(chapter.id)),
      ],
    ];
  }

  List<ChapterRecord> _selection(DetailsState state) => [for (final c in state.chapters) if (_selected.contains(c.id)) c];

  /// Unread chapters, oldest first, as J2K's download shortcuts take them.
  List<ChapterRecord> _unread(DetailsState state) =>
      [...state.chapters.where((c) => !c.read)]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));

  /// Next chapter, Next 5 chapters, Unread, All (iOS `downloadOptions`).
  List<YorinMenuEntry> _downloadOptions(DetailsState state) {
    final manga = state.manga!;
    final gateway = ref.read(downloadsGatewayProvider);
    void enqueue(List<ChapterRecord> chapters) => gateway.enqueue(chapters, manga, sourceName: state.sourceName);
    final unread = _unread(state);
    return [
      YorinMenuAction(label: context.l10n.detailsDownloadNextChapter, onTap: () => enqueue(unread.take(1).toList())),
      YorinMenuAction(label: context.l10n.detailsDownloadNextChapters(5), onTap: () => enqueue(unread.take(5).toList())),
      YorinMenuAction(label: context.l10n.detailsDownloadUnread, onTap: () => enqueue(unread)),
      YorinMenuAction(label: context.l10n.detailsDownloadAll, onTap: () => enqueue(state.chapters)),
    ];
  }

  bool _canEdit(DetailsState state) {
    final manga = state.manga;
    return manga != null && CustomCovers.canChange(favorite: manga.favorite, local: widget.sourceId == 0);
  }

  /// The bar's buttons this title offers (iOS `barAvailable` and the header's buttons).
  Map<TitleAction, TitleBarItem> _barItems(DetailsState state, List<String> trackedBy) {
    final manga = state.manga;
    final tracking = ref.read(detailsTrackingProvider);
    final platform = ref.read(detailsPlatformProvider);
    final downloadsOn = ref.read(downloadsGatewayProvider).available;
    return {
      TitleAction.library: state.favorite
          ? TitleBarItem(
              label: _libraryTitle(context.l10n, state.categoryNames),
              icon: CupertinoIcons.heart_fill,
              symbol: 'heart.fill',
              filled: true,
              menu: () => [
                YorinMenuAction(
                  label: context.l10n.detailsRemoveFromLibrary,
                  icon: CupertinoIcons.heart_slash,
                  destructive: true,
                  onTap: () => _removeFromLibrary(state),
                ),
                YorinMenuAction(label: context.l10n.detailsEditCategories, icon: CupertinoIcons.folder, onTap: () => _editCategories(state)),
              ],
            )
          : TitleBarItem(
              label: context.l10n.detailsAddToLibrary,
              icon: CupertinoIcons.heart,
              symbol: 'heart',
              onTap: () => _addToLibrary(state),
              onLongPress: () {
                HapticFeedback.mediumImpact();
                _editCategories(state);
              },
            ),
      if (tracking != null && manga != null)
        TitleAction.tracking: TitleBarItem(
          label: trackedBy.isEmpty ? context.l10n.detailsTracking : context.l10n.detailsTracked,
          icon: CupertinoIcons.arrow_2_circlepath,
          symbol: 'arrow.triangle.2.circlepath',
          filled: trackedBy.isNotEmpty,
          // iOS shows the first linked tracker's logo.
          glyph: trackedBy.isEmpty ? null : tracking.logo?.call(trackedBy.first, 24),
          semanticLabel: trackedBy.isEmpty ? context.l10n.detailsTracking : context.l10n.detailsTrackedOn(trackedBy.join(', ')),
          onTap: () async {
            await tracking.open(context, manga);
            ref.invalidate(_linkedTrackersProvider(manga.id!));
          },
        ),
      if (_webUrl(state) != null && platform.canOpenWebView)
        TitleAction.webView: TitleBarItem(label: context.l10n.detailsWebView, icon: CupertinoIcons.globe, symbol: 'globe', onTap: () => _openWeb(state)),
      TitleAction.share: TitleBarItem(label: context.l10n.detailsShare, icon: CupertinoIcons.share, symbol: 'square.and.arrow.up', menu: () => _shareItems(state)),
      if (downloadsOn && manga != null)
        TitleAction.download: TitleBarItem(label: context.l10n.detailsDownload, icon: CupertinoIcons.arrow_down_circle, menu: () => _downloadOptions(state)),
      // iOS `barAvailable` keeps Select whether or not there are chapters.
      TitleAction.selectChapters: TitleBarItem(
        label: context.l10n.detailsSelect,
        icon: CupertinoIcons.checkmark_circle,
        semanticLabel: context.l10n.detailsSelectChapters,
        onTap: _startSelecting,
      ),
      if (_canEdit(state)) TitleAction.edit: TitleBarItem(label: context.l10n.commonEdit, icon: CupertinoIcons.pencil, onTap: () => _edit(state)),
    };
  }

  /// The ⋯ menu (iOS `TitleMenu`): the actions the bar doesn't show, the page's entries as the layout orders and
  /// hides them, then "Customize page…".
  List<YorinMenuEntry> _moreMenu(DetailsState state, TitlePageLayout layout, List<String> trackedBy) {
    final manga = state.manga;
    final bar = _barItems(state, trackedBy);
    final inBar = layout.shownButtons(bar.keys.toSet());
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    final mangaRow = _model.sourceManga();
    final tracking = ref.read(detailsTrackingProvider);
    final platform = ref.read(detailsPlatformProvider);
    final downloadsOn = ref.read(downloadsGatewayProvider).available;
    final userCategories = _userCategories(state);
    final social = ref.read(socialFeaturesProvider);
    final signedIn = ref.read(accountControllerProvider).isSignedIn;
    // The menu's own version of each bar action.
    final actions = <TitleAction, YorinMenuEntry>{
      if (manga != null)
        TitleAction.library: state.favorite
            ? YorinSubmenu(label: context.l10n.detailsInLibrary, icon: CupertinoIcons.heart_fill, entries: [
                YorinMenuAction(
                  label: context.l10n.detailsRemoveFromLibrary,
                  icon: CupertinoIcons.heart_slash,
                  destructive: true,
                  onTap: () => _removeFromLibrary(state),
                ),
                if (userCategories.isEmpty)
                  YorinMenuAction(label: context.l10n.detailsEditCategories, icon: CupertinoIcons.folder, onTap: () => _editCategories(state)),
              ])
            : YorinMenuAction(label: context.l10n.detailsAddToLibrary, icon: CupertinoIcons.heart, onTap: () => _addToLibrary(state)),
      if (tracking != null && manga != null)
        TitleAction.tracking: YorinMenuAction(
          label: context.l10n.detailsTracking,
          icon: CupertinoIcons.arrow_2_circlepath,
          symbol: 'arrow.triangle.2.circlepath',
          // iOS reloads the linked trackers when the sheet closes, whichever button opened it.
          onTap: () async {
            await tracking.open(context, manga);
            ref.invalidate(_linkedTrackersProvider(manga.id!));
          },
        ),
      if (_webUrl(state) != null && platform.canOpenWebView)
        TitleAction.webView: YorinMenuAction(label: context.l10n.detailsWebView, icon: CupertinoIcons.globe, onTap: () => _openWeb(state)),
      if (manga != null)
        TitleAction.share: YorinSubmenu(label: context.l10n.detailsShare, icon: CupertinoIcons.share, entries: _shareItems(state)),
      if (downloadsOn && manga != null)
        TitleAction.download: YorinSubmenu(label: context.l10n.detailsDownload, icon: CupertinoIcons.arrow_down_circle, entries: _downloadOptions(state)),
      TitleAction.selectChapters: YorinMenuAction(label: context.l10n.detailsSelectChapters, icon: CupertinoIcons.checkmark_circle, onTap: _startSelecting),
      if (_canEdit(state)) TitleAction.edit: YorinMenuAction(label: context.l10n.commonEdit, icon: CupertinoIcons.pencil, onTap: () => _edit(state)),
    };
    // Entries by id, as the layout names them; the ones that don't apply to this title are left out.
    final entries = <String, YorinMenuEntry>{
      if (state.favorite && userCategories.isNotEmpty)
        'editCategories': YorinMenuAction(label: context.l10n.detailsEditCategories, icon: CupertinoIcons.folder, onTap: () => _editCategories(state)),
      // iOS `SourceSettingsMenuItem`: only for a `ConfigurableSource` (JSSource and every `InstalledSource`: the
      // extension runtimes, Aidoku and Suwayomi), the same sources Browse's source screen offers Settings for.
      if (source != null && configurableSourceKinds.contains(source.kind))
        'sourceSettings': YorinMenuAction(
          label: context.l10n.detailsSourceSettings,
          icon: CupertinoIcons.gear,
          symbol: 'gearshape',
          onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => SourceSettingsPage(source: source))),
        ),
      if (mangaRow != null && manga != null && manga.favorite)
        'migrate': YorinMenuAction(
          label: context.l10n.detailsDuplicateMigrate,
          icon: CupertinoIcons.arrow_right_arrow_left,
          symbol: 'arrow.left.arrow.right',
          onTap: () => pushMigration(context, ref, mangaRow),
        ),
      // The full lists of the section's two rows, each while its row is on.
      if (_suggestionsSeries(state) case final series?) ...{
        if (ref.read(suggestionsRowsProvider(widget.sourceId)).fromSource)
          'suggestions': YorinMenuAction(
            label: context.l10n.detailsSuggestions,
            icon: CupertinoIcons.square_grid_2x2,
            symbol: 'square.grid.2x2',
            onTap: () => openSuggestionsPage(context, series),
          ),
        if (ref.read(suggestionsRowsProvider(widget.sourceId)).recommended)
          'recommendations': YorinMenuAction(
            label: context.l10n.detailsSuggestionsRecommendations,
            icon: CupertinoIcons.sparkles,
            symbol: 'sparkles',
            onTap: () => openRecommendationsPage(context, series),
          ),
      },
      // Friends builds: social's entries ("Suggest to a friend").
      if (social != null)
        for (final (i, action) in social
            .mangaMenu(manga: manga, sourceName: state.sourceName, coverHeaders: source?.headers ?? const {})
            .indexed)
          i == 0 ? 'social' : 'social$i': YorinMenuAction(label: action.title, icon: action.icon, onTap: () => action.onSelected(context)),
      if (signedIn && manga != null)
        'recommend': YorinMenuAction(
          label: context.l10n.detailsRecommendToFriend,
          icon: CupertinoIcons.paperplane,
          onTap: () => showRecommendSheet(
            context,
            item: SharedTitle(
              title: manga.title,
              cover: manga.thumbnailUrl,
              itemKey: CloudKeys.manga(manga.source, manga.url),
              sourceId: manga.source,
              url: manga.url,
            ),
            kind: 'manga',
          ),
        ),
      'markAllRead': YorinMenuAction(
        label: context.l10n.detailsMarkAllAsRead,
        icon: CupertinoIcons.eye,
        onTap: () => _model.setRead(state.chapters, true, removeDownloads: ref.read(boolSettingProvider(SettingKeys.removeAfterMarkedAsRead))),
      ),
    };
    final ids = layout.menuItems([for (final item in TitleMenuItem.items(TitlePageKind.manga, social: social != null)) item.id]);
    return [
      for (final action in TitlePageLayout.pinned(inBar: inBar, topShare: layout.topShare)) ?actions[action],
      for (final id in ids) ...[
        ?entries[id],
        // Social may add more than one entry; they follow the first.
        if (id == 'social')
          for (final extra in entries.keys.where((k) => k.startsWith('social') && k != 'social')) entries[extra]!,
      ],
      const YorinMenuDivider(),
      YorinMenuAction(
        label: context.l10n.detailsCustomizePage,
        icon: CupertinoIcons.slider_horizontal_3,
        onTap: () => TitlePageEditorSheet.show(context, TitlePageKind.manga, content: _previewContent(state)),
      ),
    ];
  }

  /// What Suggestions needs to know of the series: the section and the menu's two pages.
  SuggestionsSeries? _suggestionsSeries(DetailsState state) {
    final manga = state.manga;
    final id = manga?.id;
    if (manga == null || id == null) return null;
    return (mangaId: id, sourceId: widget.sourceId, url: manga.url, title: state.shown.title);
  }

  /// The open series, for Customize page's preview (iOS `previewContent`).
  TitlePreviewContent? _previewContent(DetailsState state) {
    if (state.manga == null) return null;
    final shown = state.shown;
    final aliases = ref.read(titleAliasesProvider);
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    return TitlePreviewContent(
      title: aliases.display(shown.title),
      otherTitle: aliases.otherName(shown.title),
      details: [
        if (shown.author case final author? when author.isNotEmpty) (CupertinoIcons.person, author),
        if (shown.artist case final artist? when artist.isNotEmpty && artist != shown.author)
          (CupertinoIcons.paintbrush, artist),
        (statusIcon(shown.status), statusTitle(shown.status)),
        (CupertinoIcons.compass, state.sourceName),
      ],
      inLibrary: state.favorite,
      cover: CoverImage(url: state.customCover ?? shown.thumbnailUrl, headers: source?.headers ?? const {}),
    );
  }

  Future<void> _edit(DetailsState state) async {
    final manga = state.manga;
    final source = _model.sourceManga();
    if (manga == null || source == null) return;
    final platform = ref.read(detailsPlatformProvider);
    await showEditInfo(
      context,
      manga: manga,
      source: source,
      canPickCover: platform.canPickCover,
      canChangeCover: CustomCovers.canChange(favorite: manga.favorite, local: widget.sourceId == 0),
      hasCustomCover: state.customCover != null,
      pickCover: ({bool fromFiles = false}) => platform.pickCover(fromFiles: fromFiles),
      onSave: _model.saveEdits,
      coverUrl: state.customCover ?? source.thumbnailUrl,
      sourceCoverUrl: source.thumbnailUrl,
      headers: ref.read(sourceByIdProvider(widget.sourceId))?.headers ?? const {},
      local: widget.sourceId == 0,
    );
  }

  // Build -----------------------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final manga = widget.manga;
    if (manga == null) {
      return InlineTitlePage(
        title: '',
        child: Center(
          child: EmptyStateView(
            icon: CupertinoIcons.exclamationmark_triangle,
            title: context.l10n.detailsTitleNotFound,
            message: context.l10n.detailsTitleNotFoundMessage,
          ),
        ),
      );
    }
    final key = _key;
    final state = ref.watch(detailsModelProvider(key));
    final source = ref.watch(sourceByIdProvider(widget.sourceId));
    _advertiseHandoff(state.manga, source);
    final headers = source?.headers ?? const <String, String>{};
    final downloadsOn = ref.watch(downloadsGatewayProvider).available;
    final mangaId = state.manga?.id;
    final downloads = (downloadsOn && mangaId != null ? ref.watch(chapterDownloadsProvider(mangaId)).value : null) ?? const <int, ChapterDownloadStatus>{};
    final downloadedIds = downloadsOn ? {for (final e in downloads.entries) if (e.value.state == DownloadState.downloaded) e.key} : null;
    // Android's Downloaded only: the list and the Read button keep to what is on the device.
    final onlyDownloaded = downloadsOn && mangaId != null && ref.watch(downloadedOnlyActiveProvider) && ref.watch(chapterDownloadsProvider(mangaId)).hasValue;
    final shown = onlyDownloaded ? [for (final c in state.displayed()) if (downloadedIds!.contains(c.id)) c] : state.displayed();
    _countDownloadedPages(state, downloadedIds);
    final next = ChapterList.nextToRead(
      onlyDownloaded ? [for (final c in state.chapters) if (downloadedIds!.contains(c.id)) c] : state.chapters,
    );
    final started = ChapterList.hasStarted(state.chapters);
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    ref.watch(detailsTrackingProvider);
    final trackedBy = mangaId == null ? const <String>[] : (ref.watch(_linkedTrackersProvider(mangaId)).value ?? const <String>[]);
    final layout = ref.watch(titleLayoutProvider(TitlePageKind.manga));
    final aliases = ref.watch(titleAliasesProvider);
    
    final pace = ref.watch(readingPaceProvider).value ?? ReadingPace.fallback;
    final estimates = ReadingPace.labels(state.chapters, pace, downloaded: _downloadedPages, l10n: context.l10n);
    final locale = View.of(context).platformDispatcher.locale;
    final datePattern = ref.watch(stringSettingProvider(SettingKeys.dateFormat));
    final personalRows = ref.watch(boolSettingProvider(AppSettingKeys.personalRows));
    final seriesStats = ref.watch(boolSettingProvider(AppSettingKeys.seriesStatsRow));
    // UIKit's layout margin: 16 points, 20 on the Plus and Max iPhones.
    final margin = NavBarMetrics.edgeOf(context);

    // iOS `TitleTopRight(showShare: model.manga != nil)`: no Share until the manga is loaded.
    final Widget trailing = layout.topShare && state.manga != null
        ? GlassToolbarGroup(key: _barGroup, padding: EdgeInsets.zero, children: [
            _BarIcon(icon: CupertinoIcons.share, symbol: 'square.and.arrow.up', label: context.l10n.detailsShare, menu: () => _shareItems(state), group: _barGroup),
            // iOS 26's group: each button 44 wide at the capsule's ends, 15 between (103 in all).
            const SizedBox(width: _BarIcon.groupGap),
            _BarIcon(icon: CupertinoIcons.ellipsis_circle, symbol: 'ellipsis.circle', label: context.l10n.detailsMore, menu: () => _moreMenu(state, layout, trackedBy), group: _barGroup),
          ])
        : SizedBox.square(
            dimension: NavBarMetrics.button,
            child: LiquidGlass(
              shape: const CircleBorder(),
              child: _BarIcon(icon: CupertinoIcons.ellipsis_circle, symbol: 'ellipsis.circle', label: context.l10n.detailsMore, menu: () => _moreMenu(state, layout, trackedBy)),
            ),
          );

    // The tablet title page v2 (the approved redesign): its own header, pinned bar and back button, no bar.
    final tabletTitle = state.manga != null && AdaptiveLayout.isPadRegular(context) && MediaQuery.sizeOf(context).width >= AdaptiveLayout.titleTwoPaneWidth;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: tabletTitle ? null : YorinNavigationBar(
        scrollsUnder: true,
        // iOS: the default system inline bar, which gets the scroll-edge fill once the list scrolls under it
        // (`MangaDetailsView`).
        middle: Text(_selecting ? context.l10n.detailsSelectedCount(_selected.length) : ''),
        leading: _selecting
            ? CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 32),
                onPressed: _endSelection,
                child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
              )
            : null,
        trailing: _selecting ? null : trailing,
      ),
      child: NativeTabBarCover(
        // The selection's actions live in the bottom toolbar, which the tab bar would cover.
        active: _selecting,
        // The scaffold's padding: the top covers the status bar and the glass bar the page scrolls under.
        child: LayoutBuilder(builder: (context, constraints) {
          final padding = MediaQuery.paddingOf(context);
          // The header starts just under the bar; the backdrop reaches 240 points above it, under the bars.
          final headerTop = padding.top + 2;
          final panelMode = tabletTitle;
          final twoColumns = !panelMode && state.manga != null && _isPadRegular(context) && constraints.maxWidth >= 760;
          // iOS `.refreshable`: the spinner fills in under the bar as the page is pulled.
          Widget refresh() => YorinRefreshControl(
                topInset: padding.top,
                onRefresh: () {
                  HapticFeedback.mediumImpact();
                  return _model.refresh();
                },
              );
          // As a List: the page bounces and can be pulled even when it is shorter than the screen.
          const physics = AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics());
          final bottomSpace = SliverPadding(padding: EdgeInsets.only(bottom: padding.bottom + 96));
          final noticeRows = <Widget>[
              if (state.manga case final manga?) ...[
                              // iOS: rows in the header Section; each carries its own bottom padding, none when empty.
                              ReleaseRhythmRow(manga: manga, chapters: state.chapters),
                              // "1h 5m read · …": Yorin's own, off by default (Settings › Library) so the page is
                              // the iPhone app's.
                              if (seriesStats) SeriesStatsRow(manga: manga, chapters: state.chapters),
                            ],
                            if (state.error case final error?)
                              Padding(
                                // iOS: the banner's row insets, 8 below.
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _ErrorBanner(
                                  message: error,
                                  onOpenWebView: _webUrl(state) != null && ref.read(detailsPlatformProvider).canOpenWebView
                                      ? () => _openWeb(state)
                                      : null,
                                ),
                              ),
          ];
          final headerSlivers = <Widget>[
                SliverToBoxAdapter(
                  child: Stack(
                    children: [
                      Padding(
                        // iOS: the header carries its own 12 points below (`MangaHeader`); the rows under it are list
                        // rows of their own.
                        padding: EdgeInsets.fromLTRB(margin, headerTop, margin, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MangaHeader(
                              manga: state.shown,
                              sourceName: state.sourceName.isEmpty ? (source == null ? context.l10n.detailsSourceFallbackName(widget.sourceId) : sourceDisplayName(source)) : state.sourceName,
                              headers: headers,
                              coverUrl: state.customCover,
                              actions: panelMode ? null : TitleActionBar(layout: layout, card: card, items: _barItems(state, trackedBy)),
                              displayTitle: aliases.display(state.shown.title),
                              otherTitle: TitlePageLayout.otherTitle(
                                shown: aliases.display(state.shown.title),
                                other: aliases.otherName(state.shown.title),
                                enabled: layout.showOtherTitle,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ...noticeRows,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (mangaId != null)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
                    sliver: SliverToBoxAdapter(child: SuggestionsSection(series: (mangaId: mangaId, sourceId: widget.sourceId, url: state.manga!.url, title: state.shown.title))),
                  ),
          ];
          void showOptions() => showChapterOptions(
                context,
                read: () => ref.read(detailsModelProvider(key)),
                setFlags: _model.setFlags,
                setExcluded: _model.setExcludedScanlators,
                downloadsAvailable: downloadsOn,
                // Android: save this series' settings as the default, or take the default back.
                setAsDefault: defaultTargetPlatform == TargetPlatform.android ? _model.setFlagsAsDefault : null,
                resetToDefault: defaultTargetPlatform == TargetPlatform.android ? _model.resetFlagsToDefault : null,
              );
          final chapterSlivers = <Widget>[
                if (state.manga != null && !panelMode)
                  SliverToBoxAdapter(
                    child: _ChapterHeader(
                      total: state.chapters.length,
                      shown: shown.length,
                      unread: state.chapters.where((c) => !c.read).length,
                      // iOS counts `model.chapters`: the hidden scanlators' downloads are left out.
                      downloaded: downloadedIds == null ? 0 : state.chapters.where((c) => downloadedIds.contains(c.id)).length,
                      refreshing: state.refreshing,
                      flags: state.flags,
                      hiddenScanlators: state.hiddenScanlatorCount,
                      card: card,
                      setFlags: _model.setFlags,
                      showOptions: showOptions,
                    ),
                  ),
                ..._chapterSlivers(state, shown, downloads, next, downloadsOn, estimates, locale, datePattern, grid: panelMode),
                // iOS `extrasSection`: your score and notes under the chapters, when Settings › Library turns them on.
                if (personalRows && state.manga != null)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(margin, 20, margin, 0),
                    sliver: SliverToBoxAdapter(
                      child: _ChapterCard(
                        first: true,
                        last: true,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // iOS: a changed score goes on to the linked trackers (`personalScoreChanged`).
                              PersonalDetailsRows(
                                manga: state.manga!,
                                onScoreChanged: () => unawaited(
                                  ref.read(trackingManagerProvider.notifier).personalScoreChanged(state.manga!),
                                ),
                              ),
                              // iOS `PersonalDetailsRows.bookmarkRows`: the reader's page bookmarks.
                              PageBookmarkRows(
                                manga: state.manga!,
                                chapters: state.allChapters,
                                onOpen: (chapter, page) => _open(state, chapter, startPage: page),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ];
          return Stack(
          children: [
            // Behind the list, spanning the full width; it follows the header as the list scrolls.
            if (!panelMode)
            ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (context, offset, child) => Positioned(
                left: 0,
                right: 0,
                top: headerTop - MangaHeaderBackdrop.overhang - offset,
                height: MangaHeaderBackdrop.height,
                child: child!,
              ),
              child: MangaHeaderBackdrop(url: state.coverUrl, headers: headers),
            ),
            if (panelMode)
              _tabletManga(
                state: state,
                next: next,
                started: started,
                shown: shown,
                trackedBy: trackedBy,
                layout: layout,
                headers: headers,
                sourceName: state.sourceName.isEmpty ? (source == null ? context.l10n.detailsSourceFallbackName(widget.sourceId) : sourceDisplayName(source)) : state.sourceName,
                displayTitle: aliases.display(state.shown.title),
                notices: noticeRows,
                showOptions: showOptions,
                trailing: trailing,
                slivers: [
                  ...chapterSlivers,
                  if (mangaId != null)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(AdaptiveLayout.titleMargin, 12, AdaptiveLayout.titleMargin, 0),
                      sliver: SliverToBoxAdapter(child: SuggestionsSection(series: (mangaId: mangaId, sourceId: widget.sourceId, url: state.manga!.url, title: state.shown.title))),
                    ),
                  bottomSpace,
                ],
              )
            else if (twoColumns)
              // iOS `twoColumns`: the header and More like this beside the chapters and extras, each scrolling on
              // its own.
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: math.min(math.max(constraints.maxWidth * 0.42, 340), 480),
                    child: CustomScrollView(controller: _scroll, physics: physics, slivers: [refresh(), ...headerSlivers, bottomSpace]),
                  ),
                  Expanded(
                    child: CustomScrollView(physics: physics, slivers: [
                      refresh(),
                      SliverPadding(padding: EdgeInsets.only(top: headerTop)),
                      ...chapterSlivers,
                      bottomSpace,
                    ]),
                  ),
                ],
              )
            else
              CustomScrollView(
                controller: _scroll,
                physics: physics,
                slivers: [refresh(), ...headerSlivers, ...chapterSlivers, bottomSpace],
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: _selecting ? 0 : padding.bottom,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    child: _removedFrom == null
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: EdgeInsets.fromLTRB(margin, 0, margin, 10),
                            child: _UndoBar(
                              message: context.l10n.detailsRemovedFromLibrary,
                              onUndo: () {
                                final previous = _removedFrom!;
                                setState(() => _removedFrom = null);
                                _model.setFavorite(true, categories: previous);
                              },
                            ),
                          ),
                  ),
                  if (state.manga case final manga? when manga.id != null) ...[
                    // iOS: a tracker further along than the reads here, then (not while selecting) another device's
                    // position and the catch-up offer, above the read button.
                    GapBelow(child: TrackerReadPrompt(mangaId: manga.id!, readCount: state.chapters.where((c) => c.read).length)),
                    if (!_selecting) ...[
                      GapBelow(
                        child: ContinueFromDeviceBanner(
                          manga: manga,
                          // iOS looks the chapter up among all the series' chapters.
                          chapters: state.allChapters,
                          open: (chapter, page) => _open(state, chapter, startPage: page),
                        ),
                      ),
                      GapBelow(child: CatchUpBanner(mangaId: manga.id!, chapters: state.chapters)),
                    ],
                  ],
                  if (_selecting)
                    _SelectionToolbar(
                      // iOS: Read, Unread, Bookmark and All are always enabled.
                      enabled: true,
                      downloads: downloadsOn && state.manga != null,
                      onRead: () {
                        HapticFeedback.selectionClick();
                        _model.setRead(
                          _selection(state),
                          true,
                          removeDownloads: ref.read(boolSettingProvider(SettingKeys.removeAfterMarkedAsRead)),
                        );
                        _endSelection();
                      },
                      onUnread: () {
                        HapticFeedback.selectionClick();
                        _model.setRead(_selection(state), false);
                        _endSelection();
                      },
                      onBookmark: () {
                        HapticFeedback.selectionClick();
                        final chosen = _selection(state);
                        _model.setBookmark(chosen, !chosen.every((c) => c.bookmark));
                        _endSelection();
                      },
                      onDownload: () {
                        final manga = state.manga;
                        if (manga != null) {
                          final chosen = _selection(state);
                          HapticFeedback.selectionClick();
                          ref.read(downloadsGatewayProvider).enqueue(chosen, manga, sourceName: state.sourceName);
                          // iOS posts an announcement for VoiceOver.
                          unawaited(SemanticsService.sendAnnouncement(
                            View.of(context),
                            context.l10n.detailsDownloadingChapters(chosen.length),
                            Directionality.of(context),
                          ));
                        }
                        _endSelection();
                      },
                      onAll: () => setState(() => _selected.addAll([for (final c in shown) ?c.id])),
                      onInverse: defaultTargetPlatform == TargetPlatform.android
                          ? () => setState(() {
                                final all = {for (final c in shown) ?c.id};
                                final next = all.difference(_selected);
                                _selected
                                  ..clear()
                                  ..addAll(next);
                              })
                          : null,
                    )
                  else if (next != null && !panelMode)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.m),
                      child: ReadButton(
                        started: started,
                        chapterTitle: ChapterList.title(next, state.flags),
                        progress: ChapterList.progress(next),
                        onPressed: () => _open(state, next),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
        }),
      ),
    );
  }

  List<Widget> _chapterSlivers(
    DetailsState state,
    List<ChapterRecord> shown,
    Map<int, ChapterDownloadStatus> downloads,
    ChapterRecord? next,
    bool downloadsOn,
    Map<int, String> estimates,
    Locale locale,
    String datePattern, {
    bool grid = false,
  }) {
    if (state.manga == null || (state.allChapters.isEmpty && state.refreshing)) {
      return state.error != null && state.manga != null
          ? const []
          : const [SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Spacing.l), child: LoadingView()))];
    }
    if (shown.isEmpty) {
      final flags = state.flags;
      final filtered = flags.unreadFilter != TriFilter.all || flags.bookmarkedFilter != TriFilter.all;
      return [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: NavBarMetrics.edgeOf(context)),
          sliver: SliverToBoxAdapter(
            child: _ChapterCard(
              first: true,
              last: true,
              child: _EmptyChapters(
                filtered: filtered && state.chapters.isNotEmpty,
                clearFilters: () => _model.setFlags(flags.withUnreadFilter(TriFilter.all).withBookmarkedFilter(TriFilter.all)),
              ),
            ),
          ),
        ),
      ];
    }
    final upNext = _selecting ? null : next?.id;
    if (grid) {
      // The tablet: the chapters as cards, two to a row.
      return [
        SliverPadding(
          padding: const EdgeInsets.only(left: AdaptiveLayout.titleMargin, right: chapterScrubberGutter),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: tabletChapterColumns,
              mainAxisExtent: tabletChapterExtent,
              mainAxisSpacing: tabletChapterGap,
              crossAxisSpacing: tabletChapterGap,
            ),
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final chapter = shown[i];
              final status = downloads[chapter.id] ?? ChapterDownloadStatus.none;
              return _ChapterCard(
                first: true,
                last: true,
                child: YorinContextMenu(
                  cornerRadius: _ChapterCard.radius,
                  entries: () => _chapterMenu(state, chapter, status, downloadsOn),
                  child: ChapterRow(
                    chapter: chapter,
                    title: ChapterList.title(chapter, state.flags),
                    selecting: _selecting,
                    selected: _selected.contains(chapter.id),
                    upNext: chapter.id != null && chapter.id == upNext,
                    download: downloadsOn ? status : null,
                    estimate: estimates[chapter.id],
                    dateText: (date) => datePattern.isEmpty ? formatChapterDateFor(date, locale) : formattedDate(date, datePattern),
                    onDownload: () => _downloadTapped(state, chapter, status),
                    onTap: () => _selecting ? _toggleSelected(chapter) : _open(state, chapter),
                    onToggleRead: () => _setRead(chapter),
                    onToggleBookmark: () => _setBookmark(chapter),
                    onMarkPreviousRead: () => _model.markPreviousRead(chapter),
                  ),
                ),
              );
            },
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: NavBarMetrics.edgeOf(context)),
        sliver: SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (context, i) {
            final chapter = shown[i];
            final status = downloads[chapter.id] ?? ChapterDownloadStatus.none;
            return _ChapterCard(
              first: i == 0,
              last: i == shown.length - 1,
              // iOS: the menu stays while selecting, only without "Select".
              child: YorinContextMenu(
                cornerRadius: _ChapterCard.radius,
                entries: () => _chapterMenu(state, chapter, status, downloadsOn),
                child: ChapterRow(
                  chapter: chapter,
                  title: ChapterList.title(chapter, state.flags),
                  selecting: _selecting,
                  selected: _selected.contains(chapter.id),
                  upNext: chapter.id != null && chapter.id == upNext,
                  download: downloadsOn ? status : null,
                  estimate: estimates[chapter.id],
                  // Settings › General's date format (iOS `preferences.dateFormat`), else the abbreviated date.
                  dateText: (date) => datePattern.isEmpty ? formatChapterDateFor(date, locale) : formattedDate(date, datePattern),
                  onDownload: () => _downloadTapped(state, chapter, status),
                  onTap: () => _selecting ? _toggleSelected(chapter) : _open(state, chapter),
                  onToggleRead: () => _setRead(chapter),
                  onToggleBookmark: () => _setBookmark(chapter),
                  onMarkPreviousRead: () => _model.markPreviousRead(chapter),
                  swipeRight: ref.watch(chapterSwipeRightProvider),
                  swipeLeft: ref.watch(chapterSwipeLeftProvider),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }
}

/// One row's piece of the inset-grouped chapter card: rounded at the ends, a hairline between rows.
class _ChapterCard extends StatelessWidget {
  const _ChapterCard({required this.first, required this.last, required this.child});
  final bool first;
  final bool last;
  final Widget child;

  /// The iOS 26 inset-grouped corner (a continuous curve, as `List` draws it).
  static const radius = 14.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const r = Radius.circular(radius);
    return ClipRSuperellipse(
      borderRadius: BorderRadius.vertical(top: first ? r : Radius.zero, bottom: last ? r : Radius.zero),
      child: ColoredBox(
        color: palette.card(dark: context.isDark),
        child: Stack(
          children: [
            child,
            if (!last)
              Positioned(
                left: NavBarMetrics.edgeOf(context),
                right: 15,
                bottom: 0,
                child: IgnorePointer(child: Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.12))),
              ),
          ],
        ),
      ),
    );
  }
}

/// No chapters, or none that match the filters (with Clear filters), inside the card.
class _EmptyChapters extends StatelessWidget {
  const _EmptyChapters({required this.filtered, required this.clearFilters});
  final bool filtered;
  final VoidCallback clearFilters;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16 + 11, horizontal: Spacing.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // SF `book.closed` at `.title2` (no Cupertino glyph for it): drawn, 19 by 23 points on a 28-point line.
          filtered
              ? Icon(CupertinoIcons.line_horizontal_3_decrease_circle, size: 26, color: palette.secondaryText)
              : SizedBox(
                  width: 28,
                  height: 28,
                  child: Align(alignment: Alignment.bottomCenter, child: CustomPaint(size: const Size(19, 23), painter: _ClosedBookPainter(palette.secondaryText))),
                ),
          const SizedBox(height: 8),
          Text(filtered ? context.l10n.detailsNoChaptersFiltered : context.l10n.detailsNoChapters,
              textAlign: TextAlign.center, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
          const SizedBox(height: 8),
          if (filtered)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 22),
              onPressed: clearFilters,
              child: Text(context.l10n.detailsClearFilters, style: IosType.subheadline.copyWith(color: palette.primary)),
            )
          else
            Text(context.l10n.detailsNoChaptersMessage,
                textAlign: TextAlign.center, style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// SF Symbols' `book.closed`: a rounded cover, the spine down its left, the page block along its foot.
class _ClosedBookPainter extends CustomPainter {
  const _ClosedBookPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.7;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final r = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), paint);
    final spine = r.left + 4.2;
    final pages = r.bottom - 4.2;
    // The spine, then the pages' top edge curving out of it to the cover's right side.
    canvas.drawLine(Offset(spine, r.top), Offset(spine, pages - 2.5), paint);
    final path = Path()
      ..moveTo(r.right, pages)
      ..lineTo(spine + 2.5, pages)
      ..quadraticBezierTo(spine, pages, spine, pages + 2.1)
      ..quadraticBezierTo(spine, r.bottom, spine + 2.5, r.bottom);
    canvas.drawPath(path, paint);
    final pagesTop = Path()
      ..moveTo(spine, pages - 2.5)
      ..quadraticBezierTo(spine, pages, spine + 2.5, pages);
    canvas.drawPath(pagesTop, paint);
  }

  @override
  bool shouldRepaint(_ClosedBookPainter old) => old.color != color;
}

/// An icon of the top right's glass group that opens a menu.
class _BarIcon extends StatelessWidget {
  const _BarIcon({required this.icon, required this.label, required this.menu, this.group, this.symbol});
  final IconData icon;

  /// The SF Symbol the iPhone app's toolbar shows; [icon] where iOS can't draw it.
  final String? symbol;

  /// The toolbar symbols' point size: `ellipsis.circle` 21 points across, `square.and.arrow.up` 23 tall, as on the
  /// iPhone.
  static const symbolSize = 22.0;

  /// The space between two buttons in a glass group.
  static const groupGap = 15.0;
  final String label;
  final List<YorinMenuEntry> Function() menu;

  /// The glass group the button sits in: iOS opens a toolbar item's menu from the whole group, its trailing edge
  /// on the group's, covering the group's other buttons.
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
          width: NavBarMetrics.button,
          height: NavBarMetrics.button,
          child: Center(
            child: symbol == null
                ? Icon(icon, size: 24, color: context.palette.onSurface)
                : SfSymbol(
                    symbol!,
                    size: symbolSize,
                    color: context.palette.onSurface,
                    placeholder: Icon(icon, size: 24, color: context.palette.onSurface),
                  ),
          ),
        ),
      );
}

/// "12 chapters", the unread count, and the sort menu and filter buttons (iOS `ChapterSectionHeader`).
class _ChapterHeader extends StatelessWidget {
  const _ChapterHeader({
    required this.total,
    required this.shown,
    required this.unread,
    required this.downloaded,
    required this.refreshing,
    required this.flags,
    required this.hiddenScanlators,
    required this.card,
    required this.setFlags,
    required this.showOptions,
  });

  final int total;
  final int shown;
  final int unread;
  final int downloaded;
  final bool refreshing;
  final ChapterFlags flags;
  final int hiddenScanlators;
  final Color card;
  final ValueChanged<ChapterFlags> setFlags;
  final VoidCallback showOptions;

  bool get _filtered => flags.unreadFilter != TriFilter.all || flags.bookmarkedFilter != TriFilter.all || hiddenScanlators > 0;

  String _summary(L10n l10n) {
    final parts = [
      if (total > 0) unread == 0 ? l10n.detailsAllRead : l10n.detailsUnreadCount(unread),
      if (downloaded > 0) l10n.detailsDownloadedCount(downloaded),
      if (hiddenScanlators > 0) l10n.detailsScanlatorsHidden(hiddenScanlators),
    ];
    return parts.join(' · ');
  }

  /// iOS `circleIcon`: the symbol at 14 points semibold in a 32-point circle.
  Widget _circle(BuildContext context, IconData icon, String symbol, {required bool active}) {
    final palette = context.palette;
    final color = active ? palette.onPrimary : palette.readableAccent(card);
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: active ? palette.primary : card, shape: BoxShape.circle),
      child: SfSymbol(
        symbol,
        size: 14,
        weight: FontWeight.w600,
        color: color,
        placeholder: Icon(icon, size: 14, weight: 600, color: color),
      ),
    );
  }

  /// The quick sort menu: two inline pickers (iOS `sortMenu`).
  List<YorinMenuEntry> _sortMenu(L10n l10n) => [
        for (final (s, label, icon, symbol) in [
          (ChapterSorting.source, l10n.detailsSortBySource, CupertinoIcons.list_number, 'list.number'),
          (ChapterSorting.number, l10n.detailsSortByNumber, CupertinoIcons.number, 'number'),
          (ChapterSorting.uploadDate, l10n.detailsSortByUploadDate, CupertinoIcons.calendar, 'calendar'),
        ])
          YorinMenuAction(label: label, icon: icon, symbol: symbol, selected: flags.sorting == s, onTap: () => setFlags(flags.withSorting(s))),
        const YorinMenuDivider(),
        YorinMenuAction(
          label: l10n.detailsSortNewestFirst,
          icon: CupertinoIcons.arrow_down,
          selected: flags.sortDescending,
          onTap: () => setFlags(flags.withSortDescending(true)),
        ),
        YorinMenuAction(
          label: l10n.detailsSortOldestFirst,
          icon: CupertinoIcons.arrow_up,
          selected: !flags.sortDescending,
          onTap: () => setFlags(flags.withSortDescending(false)),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      // The section's margin and the rows' inset: 32 on most iPhones, 40 on the large ones.
      padding: EdgeInsets.fromLTRB(2 * NavBarMetrics.edgeOf(context), 16, 2 * NavBarMetrics.edgeOf(context), 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    shown == total ? context.l10n.detailsChaptersCount(total) : context.l10n.detailsChaptersShownOf(shown, total),
                    style: IosType.title3.bold.copyWith(color: palette.onSurface, height: 25 / 20),
                  ),
                ),
                if (total > 0 || hiddenScanlators > 0) ...[
                  const SizedBox(height: 2),
                  Text(_summary(context.l10n), style: IosType.footnote.copyWith(color: palette.secondaryText, height: 18 / 13)),
                ],
              ],
            ),
          ),
          if (refreshing) const Padding(padding: EdgeInsets.only(right: 10), child: CupertinoActivityIndicator(radius: 8)),
          YorinMenuButton(
            entries: () => _sortMenu(context.l10n),
            semanticLabel: context.l10n.detailsSortChapters,
            child: _circle(context, CupertinoIcons.arrow_up_arrow_down, 'arrow.up.arrow.down', active: false),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: _filtered ? context.l10n.detailsSortFilterFiltered : context.l10n.detailsSortFilter,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: showOptions,
              child: _circle(context, CupertinoIcons.line_horizontal_3_decrease, 'line.3.horizontal.decrease', active: _filtered),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bottom toolbar while chapters are selected (iOS `.bottomBar`): Read, Unread, Bookmark, Download, All, spread
/// over one glass capsule.
class _SelectionToolbar extends StatelessWidget {
  const _SelectionToolbar({
    required this.enabled,
    required this.downloads,
    required this.onRead,
    required this.onUnread,
    required this.onBookmark,
    required this.onDownload,
    required this.onAll,
    this.onInverse,
  });
  final bool enabled;
  final bool downloads;
  final VoidCallback onRead;
  final VoidCallback onUnread;
  final VoidCallback onBookmark;
  final VoidCallback onDownload;
  final VoidCallback onAll;

  /// Android's "Select inverse" (Mihon `action_select_inverse`); null elsewhere.
  final VoidCallback? onInverse;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bottom = View.of(context).viewPadding.bottom / View.of(context).devicePixelRatio;
    Widget item(IconData icon, String label, VoidCallback onPressed, {bool always = false}) {
      final on = enabled || always;
      return Semantics(
        button: true,
        label: label,
        enabled: on,
        excludeSemantics: true,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(48, 48),
          onPressed: on ? onPressed : null,
          child: Icon(icon, size: 22, color: on ? palette.onSurface : palette.onSurface.withValues(alpha: 0.3)),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(21, 0, 21, bottom > 0 ? bottom - 12 : 12),
      child: SizedBox(
        height: 52,
        child: LiquidGlass(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                item(CupertinoIcons.eye, context.l10n.detailsSwipeRead, onRead),
                item(CupertinoIcons.eye_slash, context.l10n.detailsSwipeUnread, onUnread),
                item(CupertinoIcons.bookmark, context.l10n.readerBookmark, onBookmark),
                if (downloads) item(CupertinoIcons.arrow_down_circle, context.l10n.detailsDownload, onDownload),
                item(CupertinoIcons.checkmark_alt_circle, context.l10n.detailsSelectAll, onAll, always: true),
                if (onInverse != null) item(CupertinoIcons.arrow_2_squarepath, context.l10n.librarySelectInverse, onInverse!, always: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Removed from library", with Undo (iOS `UndoSnackbar`): on glass with 12-point corners.
class _UndoBar extends StatelessWidget {
  const _UndoBar({required this.message, required this.onUndo});
  final String message;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return LiquidGlass(
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(child: Text(message, style: IosType.subheadline.copyWith(color: palette.onSurface))),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 12),
              minimumSize: const Size(44, 44),
              onPressed: onUndo,
              child: Text(context.l10n.detailsUndo, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A failed refresh (iOS `errorBanner`): a red warning glyph and the message on a faint red card, with "Open in
/// WebView" when the title has a page.
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onOpenWebView});
  final String message;
  final VoidCallback? onOpenWebView;

  static const _red = Color(0xFFFF3B30);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Spacing.m),
        decoration: ShapeDecoration(
          color: _red.withValues(alpha: 0.1),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(CupertinoIcons.exclamationmark_triangle_fill, color: _red, size: 17),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message, style: IosType.footnote.copyWith(color: context.palette.onSurface)),
                  if (onOpenWebView != null)
                    CupertinoButton(
                      padding: const EdgeInsets.only(top: 6),
                      minimumSize: const Size(44, 24),
                      onPressed: onOpenWebView,
                      child: Text(context.l10n.readerOpenInWebView, style: IosType.footnote.semibold.copyWith(color: context.palette.primary)),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}
