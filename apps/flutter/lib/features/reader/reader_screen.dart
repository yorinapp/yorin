import 'dart:async';
import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart' hide TapRegion;
import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../design/haptics.dart';
import '../../design/system_bars.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../details/custom_covers.dart';
import '../details/details_hooks.dart';
import '../../app/social_features.dart';
import '../details/reading_pace.dart';
import '../habits/personal_store.dart';
import '../library/library_logic.dart' show localSourceId;
import '../library/title_aliases.dart' show titleAliasesProvider;
import 'auto_scroll.dart';
import 'page_bookmarks.dart';
import 'image_export.dart';
import 'long_capture.dart';
import 'page_loader.dart';
import 'page_width.dart';
import 'paged_viewer.dart';
import 'panel_detection.dart';
import 'reader_args.dart';
import 'reader_capture.dart';
import 'reader_chrome.dart';
import 'reader_controller.dart';
import 'reader_filters.dart';
import 'reader_hooks.dart';
import 'reader_items.dart';
import 'reader_minimal.dart';
import 'reader_platform.dart';
import 'reader_quick_settings.dart';
import 'reader_settings.dart';
import 'reader_settings_sheet.dart';
import 'reader_side_panel.dart';
import 'reader_sheets.dart';
import 'reader_transitions.dart';
import 'reader_translation.dart';
import '../translation/translation_service.dart' show mangaTranslationHostProvider;
import 'reading_mode.dart';
import 'sleep_timer.dart';
import 'stylised_shot.dart';
import 'reader_android_options.dart';
import 'reader_android_overlays.dart';
import 'tap_navigation.dart';
import 'viewer_handle.dart';
import 'reader_page_image.dart' show StripFit;
import 'webtoon_viewer.dart';

const _white = Color(0xFFFFFFFF);

/// How long a press on a page waits before the page actions (iOS `pageLongPress`, 0.45 s).
const _pageLongPress = Duration(milliseconds: 450);

/// The reader (iOS `ReaderView`): the viewer for the reading mode on the chosen background under the filters,
/// J2K's tap zones (shown when the reader opens, with their inversion and pan-before-turn), double tap zoom, long
/// press page actions, the menu in the Regular style (top bar with the chapter, bookmarks, capture and chapter
/// list; the page slider between the chapter buttons, at the bottom or docked on a side; the reading mode menu,
/// web page, auto-scroll, quick settings and Settings) or the Minimal one, the quick settings panel, the page number
/// while the menu is hidden, toasts, the sleep timer's "Still reading?" and keyboard keys. The system bars hide with
/// the menu.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.args});
  final ReaderArgs args;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> with TickerProviderStateMixin {
  /// The title the bars show (iOS `manga.displayTitle`): the English one when "English titles" is on.
  String get _displayTitle => ref.watch(titleAliasesProvider).display(widget.args.manga.title);

  /// Each chapter's strip starts at its own top (or end), never at an offset restored from page storage.
  final _strip = ScrollController(keepScrollOffset: false);
  final _viewer = ReaderViewerController();
  late final _auto = ReaderAutoScroll(vsync: this);
  final _focus = FocusNode(debugLabel: 'reader');

  /// The slider's page while it is held; pages follow when it is let go.
  int? _sliding;
  Offset _doubleTapAt = Offset.zero;
  Timer? _sleepTimer;
  Timer? _toastTimer;
  Timer? _tapZonesTimer;
  bool _autoWasRunning = false;
  bool _quickSettings = false;

  /// The whole reader's width, pages and side panel, for the panel's limits; the panel's width as dragged (iOS
  /// `totalWidth`, `panelWidth`).
  double _totalWidth = 0;
  double? _panelWidth;

  /// The side panel is built while it shows and while it slides away; once hidden it is removed, as iOS removes its
  /// views (no hidden quick settings, chapter list or VoiceOver elements behind the pages).
  bool _panelBuilt = false;

  /// While a screenshot is being stitched (iOS `capture.working`).
  bool _capturing = false;
  bool _tapZones = false;
  bool _started = false;
  Timer? _menuDebounce;

  /// What the pages were doing when the touch began: a tap that stops a scroll does nothing else.
  bool _wasScrolling = false;
  Offset? _downAt;
  Offset _swipe = Offset.zero;

  /// The Reading plan's nudge card, while it shows.
  Widget Function(BuildContext context, VoidCallback dismiss, VoidCallback closeReader)? _nudge;
  AppLifecycleListener? _lifecycle;
  final _panelCache = PanelCache();

  /// The settings sheet's tab, kept while the reader is open (iOS `settingsTab`).
  ReaderSettingsTab _settingsTab = ReaderSettingsTab.reading;
  late final ReaderPlatform _platform = ref.read(readerPlatformProvider);

  /// Page translation: the page in view and a few ahead, lettered in place (Translate in the capture-side menu).
  late final ReaderTranslation _translation = ReaderTranslation(host: ref.read(mangaTranslationHostProvider));

  /// The Translate button of whichever layout shows, for the one-time tip that points at it.
  final _translateKey = GlobalKey(debugLabel: 'reader.translate');

  ReaderNotifier get _notifier => ref.read(readerProvider(widget.args).notifier);

  @override
  void initState() {
    super.initState();
    _systemBars(visible: false);
    _translation.addListener(_translationChanged);
    _auto
      ..strip = _strip
      ..level = (() => ref.read(readerSettingsProvider).autoScrollSpeedFor(ref.read(readerProvider(widget.args)).mangaId))
      ..interval = (() => ref.read(readerSettingsProvider).autoPageInterval)
      ..moreToCome = _moreToCome
      ..zoom = (() => _viewer.handle?.stripZoom ?? 1)
      ..turnPage = (() => _move(1));
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPlatform());
    _lifecycle = AppLifecycleListener(onStateChange: _lifecycleChanged);
  }

  void _translationChanged() {
    if (mounted) setState(() {});
  }

  /// iOS `ReaderSession`: going away saves history and progress, gives the screen its brightness back and pauses
  /// auto-scroll; coming back puts the reader's brightness and rotation lock back.
  ///
  /// Leaving the active state for any other (inactive too: Control Center, Notification Centre, the app switcher, a
  /// call) saves the history and progress and stops the reading clock once, on the step away from active.
  void _lifecycleChanged(AppLifecycleState phase) {
    final old = _phase;
    _phase = phase;
    if (!mounted) return;
    if (phase == AppLifecycleState.resumed) {
      _applyPlatform();
      _notifier.foreground();
    } else {
      unawaited(_platform.setScreenBrightness(null));
      _auto.pause();
      if (old == AppLifecycleState.resumed) _notifier.background();
    }
  }

  /// The last app state heard, for [_lifecycleChanged]'s step away from active.
  AppLifecycleState? _phase = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;

  /// At the end of the strip: whether a next chapter is still to be added (loading, or about to be), rather than
  /// the last chapter or one that failed to load (iOS `ReaderSession.moreToCome`).
  bool _moreToCome() {
    final state = ref.read(readerProvider(widget.args));
    final last = state.items.lastOrNull;
    return last is TransitionItem && last.to != null && !state.chapterErrors.containsKey(last.to);
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _toastTimer?.cancel();
    _tapZonesTimer?.cancel();
    _menuDebounce?.cancel();
    _lifecycle?.dispose();
    _translation.dispose();
    _auto.dispose();
    _strip.dispose();
    _focus.dispose();
    _systemBars(visible: true);
    unawaited(_platform.restoreOrientation());
    unawaited(_platform.setKeepScreenOn(false));
    unawaited(_platform.setScreenBrightness(null));
    super.dispose();
  }

  /// iOS `.statusBarHidden(!menuVisible)` and `.persistentSystemOverlays(menuVisible ? .automatic : .hidden)`: on
  /// iOS the engine hides the status bar for any mode but edge to edge and posts
  /// `FlutterViewControllerHideHomeIndicator`, so the home indicator auto-hides too (`prefersHomeIndicatorAutoHidden`).
  ///
  /// Android's "Fullscreen" off (`fullscreen`) keeps the bars on screen with the menu hidden too.
  void _systemBars({required bool visible}) => SystemChrome.setEnabledSystemUIMode(
        visible || !_fullscreen() ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
      );

  bool _fullscreen() => !Platform.isAndroid || ref.read(readerAndroidOptionsProvider).fullscreen;

  /// Rotation, wake lock and brightness for the current settings.
  void _applyPlatform() {
    if (!mounted) return;
    final settings = ref.read(readerSettingsProvider);
    final state = ref.read(readerProvider(widget.args));
    final size = MediaQuery.sizeOf(context);
    unawaited(_platform.applyOrientation(
      settings.orientationFor(state.series),
      currentIsLandscape: size.width > size.height,
      isPad: isPadDevice(),
    ));
    // iOS `ReaderSleepTimer.sleep()` lets the screen sleep once "Still reading?" shows; only "Keep reading" or
    // "Turn off timer" give it back (coming back to the app does not, iOS `ReaderSession` scenePhase `.active`).
    final asleep = ref.read(sleepTimerProvider).fired;
    unawaited(_platform.setKeepScreenOn(settings.keepScreenOn && !asleep));
    unawaited(_platform.setScreenBrightness(settings.filtersFor(state.mangaId).screenBrightness));
  }

  void _close() => context.canPop() ? context.pop() : context.go(Routes.browse);


  // Menu ------------------------------------------------------------------------------------------------------------

  /// Shows or hides the menu; a change within 0.3 s of the last is dropped, so one tap never shows it and hides it
  /// again (iOS `setMenu`, `ReaderTapDecision.debounce`). [force] is for drags and buttons.
  void _setMenu(bool visible, {bool force = false}) {
    final state = ref.read(readerProvider(widget.args));
    if (state.menuVisible == visible) return;
    if (!force && (_menuDebounce?.isActive ?? false)) return;
    _menuDebounce?.cancel();
    _menuDebounce = Timer(const Duration(milliseconds: 300), () {});
    _notifier.setMenu(visible);
  }

  void _openQuickSettings() {
    _notifier.setMenu(false);
    _auto.pause();
    setState(() => _quickSettings = true);
  }

  void _closeQuickSettings() => setState(() => _quickSettings = false);

  // Side panel (iPad) -------------------------------------------------------------------------------------------------

  bool _panelAvailable(ReaderSettings settings) =>
      ReaderPanelLayout.available(enabled: settings.sidePanel, pad: isPadDevice(), total: _totalWidth);

  bool _showsPanel(ReaderSettings settings) => ReaderPanelLayout.shows(
        enabled: settings.sidePanel,
        pad: isPadDevice(),
        open: settings.sidePanelOpen,
        total: _totalWidth,
      );

  /// iOS `togglePanel`: opening the panel hides the menu and the quick settings.
  void _togglePanel() {
    final notifier = ref.read(readerSettingsProvider.notifier);
    notifier.update((s) => s.copyWith(sidePanelOpen: !s.sidePanelOpen));
    if (_showsPanel(ref.read(readerSettingsProvider))) {
      _setMenu(false, force: true);
      if (_quickSettings) _closeQuickSettings();
    }
  }

  /// The pages with the side panel beside them when it shows (iOS `ReaderView.body`'s `HStack`).
  Widget _withSidePanel(Widget pages, ReaderState state, ReaderSettings settings) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth != _totalWidth) {
          _totalWidth = box.maxWidth;
          // The top bar's panel button depends on the width, and was built before this layout: build it again.
          WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() {}) : null);
        }
        final shows = _showsPanel(settings);
        if (shows) _panelBuilt = true;
        final width = ReaderPanelLayout.clampedWidth(_panelWidth ?? settings.sidePanelWidth, _totalWidth);
        return Row(children: [
          Expanded(child: pages),
          // iOS `.transition(.move(edge: .trailing))` under `.animation(.easeInOut(duration: 0.25), value: showsPanel)`.
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            width: shows ? width + 12 : 0,
            clipBehavior: Clip.hardEdge,
            decoration: const BoxDecoration(),
            onEnd: () {
              if (!_showsPanel(ref.read(readerSettingsProvider)) && _panelBuilt && mounted) setState(() => _panelBuilt = false);
            },
            // iOS removes the hidden panel's views: VoiceOver does not find its divider or tabs.
            child: !_panelBuilt ? null : ExcludeSemantics(
              excluding: !shows,
              child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: width + 12,
              maxWidth: width + 12,
              child: Row(children: [
                ReaderPanelDivider(
                  width: width,
                  total: _totalWidth,
                  onResize: (w) => setState(() => _panelWidth = w),
                  onCommit: () {
                    final w = _panelWidth;
                    if (w != null) ref.read(readerSettingsProvider.notifier).update((s) => s.copyWith(sidePanelWidth: w));
                  },
                ),
                SizedBox(
                  width: width,
                  child: ReaderSidePanel(
                    args: widget.args,
                    autoScroll: _auto,
                    currentChapter: state.chapterIndex,
                    onAllSettings: _openSettings,
                    onOpenChapter: _notifier.openChapter,
                    onClose: _togglePanel,
                  ),
                ),
              ]),
            ),
            ),
          ),
        ]);
      });

  void _openSettings({ReaderSettingsTab? tab}) {
    _auto.pause();
    if (tab != null) _settingsTab = tab;
    unawaited(showReaderSettingsSheet(context, args: widget.args, tab: _settingsTab, onTab: (t) => _settingsTab = t));
  }

  // Taps ------------------------------------------------------------------------------------------------------------

  /// The tap zones last laid out and their inversion, to show them again when either changes.
  (TapNavigation, String)? _shownZones;

  TapNavigation _navigation(ReaderState state, ReaderSettings settings) => TapNavigation.fromCode(
        state.mode.isWebtoon ? settings.webtoonNavigation : settings.pagerNavigation,
        state.mode,
      );

  /// The tap zone inversion for the mode shown: on Android the long strip has its own (`reader_tapping_inverted_webtoon`).
  String _tapInversion(ReaderState state, ReaderSettings settings) => Platform.isAndroid
      ? ref.read(readerAndroidOptionsProvider).tapInversionFor(state.mode, settings.invertTapping)
      : settings.invertTapping;

  /// iOS `handleTap` and `ReaderTapDecision`: any tap hides the tap zones; a tap that began while the pages were
  /// moving only stops them; with the quick settings open it closes them; the centre zone shows or hides the menu
  /// and the others turn pages (the long strip scrolls three quarters of a screen), even with the menu open.
  void _tap(Offset position, Size size, ReaderState state, ReaderSettings settings) {
    if (state.items.isEmpty) return;
    if (_tapZones) _hideTapZones();
    final region = _navigation(state, settings)
        .regionAt(position.dx / size.width, position.dy / size.height, invert: _tapInversion(state, settings));
    final step = TapNavigation.step(region, state.mode);
    if (_wasScrolling) return;
    if (_quickSettings) {
      _closeQuickSettings();
      return;
    }
    if (step == 0) {
      _setMenu(!state.menuVisible);
      return;
    }
    _go(step);
  }

  /// A tap zone or key going on (+1) or back (-1): the long strip scrolls, the paged viewers turn the page.
  void _go(int step) {
    final state = ref.read(readerProvider(widget.args));
    if (state.items.isEmpty || _quickSettings) return;
    if (state.mode.isWebtoon && (_viewer.handle?.scrollBy(step * WebtoonViewer.tapFraction) ?? false)) return;
    _move(step);
  }

  /// iOS `move(by:)`: panel by panel zooms to the page's next panel first, "navigate to pan" pans a page wider than
  /// the screen, then the next spread shows. Nothing happens past either end (there is no previous chapter).
  bool _move(int step) {
    final handle = _viewer.handle;
    if (handle == null) return false;
    final state = ref.read(readerProvider(widget.args));
    final settings = ref.read(readerSettingsProvider);
    if (state.series.panelByPanel && !state.mode.isWebtoon && handle.stepPanel(forward: step > 0)) return true;
    if (settings.navigateToPan && handle.tryPan(forward: step > 0)) return true;
    return handle.step(step);
  }

  /// The previous or next chapter from the chapter buttons and keys (iOS `openAdjacentChapter`).
  void _openAdjacent(int step) => step > 0 ? _notifier.nextChapter() : _notifier.previousChapter();

  /// iOS `ReaderKeyAction`: the arrow keys the way they point on screen, Space and Page Down on, Shift-Space and
  /// Page Up back, ] and [ the next and previous chapter, Escape closes.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final rtl = ref.read(readerProvider(widget.args)).mode == ReadingMode.rightToLeft;
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final android = ref.read(readerAndroidOptionsProvider);
    if (Platform.isAndroid && android.volumeKeys && (key == LogicalKeyboardKey.audioVolumeUp || key == LogicalKeyboardKey.audioVolumeDown)) {
      // Volume up turns back, down forward; "invert" swaps them (Android `reader_volume_keys(_inverted)`).
      final up = key == LogicalKeyboardKey.audioVolumeUp;
      _go(up != android.volumeKeysInverted ? -1 : 1);
    } else if (ctrl && key == LogicalKeyboardKey.arrowRight) {
      // Samsung S Pen remote actions (native `s_pen_actions.xml`): Ctrl+Right is "next page", Ctrl+Left "previous page",
      // whatever the reading direction, N and P the next and previous chapter.
      _go(1);
    } else if (ctrl && key == LogicalKeyboardKey.arrowLeft) {
      _go(-1);
    } else if (key == LogicalKeyboardKey.keyN) {
      _openAdjacent(1);
    } else if (key == LogicalKeyboardKey.keyP) {
      _openAdjacent(-1);
    } else if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp) {
      _go(-1);
    } else if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.pageDown) {
      _go(1);
    } else if (key == LogicalKeyboardKey.space) {
      _go(shift ? -1 : 1);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _go(rtl ? 1 : -1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _go(rtl ? -1 : 1);
    } else if (key == LogicalKeyboardKey.bracketRight) {
      _openAdjacent(1);
    } else if (key == LogicalKeyboardKey.bracketLeft) {
      _openAdjacent(-1);
    } else if (key == LogicalKeyboardKey.escape) {
      _close();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // Tap zones overlay ---------------------------------------------------------------------------------------------

  /// On opening: when the setting is on, or once for a new reader per viewer kind, as J2K.
  void _showTapZonesOnOpen(ReaderState state) {
    final settings = ref.read(readerSettingsProvider);
    var show = settings.showTapZonesOnOpen;
    final update = ref.read(readerSettingsProvider.notifier).update;
    if (state.mode.isWebtoon) {
      if (settings.overlayNewUserWebtoon) {
        update((s) => s.copyWith(overlayNewUserWebtoon: false));
        show = true;
      }
    } else if (settings.overlayNewUser) {
      update((s) => s.copyWith(overlayNewUser: false));
      show = true;
    }
    if (show) _showTapZones();
  }

  void _showTapZones() {
    final state = ref.read(readerProvider(widget.args));
    if (_navigation(state, ref.read(readerSettingsProvider)) == TapNavigation.disabled) return;
    _tapZonesTimer?.cancel();
    setState(() => _tapZones = true);
    _tapZonesTimer = Timer(const Duration(milliseconds: 1500), _hideTapZones);
  }

  void _hideTapZones() {
    _tapZonesTimer?.cancel();
    if (mounted && _tapZones) setState(() => _tapZones = false);
  }

  // Actions ---------------------------------------------------------------------------------------------------------

  void _setReadingMode(ReaderState state, ReadingMode mode) =>
      // J2K's reading mode picker in the reader sets the series' own mode.
      unawaited(_notifier.setSeries(state.series.copyWith(readingMode: mode)));

  Future<void> _pickChapter(int current) async {
    final index = await showChapterListSheet(context, widget.args, current);
    // iOS `model.open(chapter)`: any row, the current chapter too, opens it from its first page.
    if (index != null && mounted) _notifier.openChapter(index);
  }

  PageBookmark? _bookmarkOf(ReaderState state) {
    if (state.pages == null || state.pages!.isEmpty) return null;
    final page = _shownPage(state);
    if (page == null) return null;
    return ref.read(pageBookmarksProvider.notifier).find(_series, widget.args.chapters[page.chapter].url, page.index);
  }

  SeriesKey get _series => SeriesKey.of(widget.args.sourceId, widget.args.manga.url);

  /// The item the slider is on while it is held.
  int? _slidingPosition(ReaderState state) {
    final sliding = _sliding;
    return sliding == null ? null : ReaderItems.positionOf(state.items, state.chapterIndex, sliding);
  }

  /// The page shown, or null on a transition.
  PageItem? _shownPage(ReaderState state) => switch (state.item) {
        final PageItem page => page,
        _ => null,
      };

  /// The top bar's page bookmark button (iOS `PageBookmarkControl`): removes the page's bookmark, or asks for a note
  /// and bookmarks it.
  Future<void> _togglePageBookmark(ReaderState state) async {
    final page = _shownPage(state);
    if (page == null) return;
    Haptics.play(HapticEvent.toggle);
    final existing = _bookmarkOf(state);
    if (existing != null) {
      await ref.read(pageBookmarksProvider.notifier).remove(existing.id);
      return;
    }
    await _bookmarkPage(page);
  }

  /// iOS `PageBookmarkLayer`: asks for the optional note, then saves the bookmark with a success haptic and a toast.
  Future<void> _bookmarkPage(PageItem page) async {
    final note = await showBookmarkNoteDialog(context, page: page.index);
    if (note == null || !mounted) return;
    final chapter = widget.args.chapters[page.chapter];
    await ref.read(pageBookmarksProvider.notifier).add(PageBookmark(
      id: newUuid(),
      series: _series,
      chapterUrl: chapter.url,
      chapterName: chapter.name,
      page: page.index,
      note: note.length > PageBookmark.noteLimit ? note.substring(0, PageBookmark.noteLimit) : note,
      created: DateTime.now().millisecondsSinceEpoch,
    ));
    Haptics.play(HapticEvent.success);
    if (mounted) _notifier.showToast(context.l10n.readerToastPageBookmarked);
  }

  /// The page's bytes, fetched when they are not here yet.
  Future<LoadedPage?> _bytesOf(PageItem page, PageLoader? loader) async {
    if (loader == null) return null;
    try {
      return loader.peek(page.page) ?? await loader.load(page.page);
    } catch (_) {
      return null;
    }
  }

  /// iOS `ReaderCapture.share`: the decoded page, encoded as `ImageExport` does (PNG, JPEG when huge), named
  /// "`title` - `chapter` pN".
  Future<void> _sharePage(PageItem? page, PageLoader? loader) async {
    if (page == null) return;
    final loaded = await _bytesOf(page, loader);
    if (loaded == null || !mounted) return;
    final encoded = await ImageExport.encoded(loaded.bytes);
    if (encoded == null || !mounted) return;
    final chapter = widget.args.chapters[ref.read(readerProvider(widget.args)).chapterIndex];
    final name = ImageExport.fileName(widget.args.manga.title, suffix: '${chapter.name} p${page.index + 1}');
    final shared = await _platform.sharePage(bytes: encoded.data, name: '$name.${encoded.extension}');
    if (!shared && mounted) _notifier.showToast(context.l10n.readerToastSharingUnavailable);
  }

  /// iOS `ReaderCapture.save`: the page into Photos, with a toast either way (the error's own words when it fails);
  /// nothing when the page cannot be had.
  Future<void> _savePage(PageItem? page, PageLoader? loader) async {
    if (page == null) return;
    final loaded = await _bytesOf(page, loader);
    if (loaded == null || !mounted) return;
    // The decoded image, encoded again (iOS saves `fullImage` through `ImageExport.encoded`).
    final encoded = await ImageExport.encoded(loaded.bytes);
    if (!mounted) return;
    if (encoded == null) return _notifier.showToast(context.l10n.readerToastEncodeFailed);
    final android = ref.read(readerAndroidOptionsProvider);
    final title = widget.args.manga.title;
    final chapterName = widget.args.chapters[ref.read(readerProvider(widget.args)).chapterIndex].name;
    // Android: Pictures/Yorin, in a folder per manga when asked, named "<manga> - <chapter> - <page>".
    final suffix = ' - ${page.index + 1}';
    final error = Platform.isAndroid
        ? await _platform.savePageNamed(
            encoded.data,
            name: ReaderAndroidOptions.validFilename('$title - $chapterName', disallowNonAscii: android.disallowNonAscii, maxBytes: 240 - suffix.length) + suffix,
            extension: encoded.extension,
            folder: android.folderPerManga ? ReaderAndroidOptions.validFilename(title, disallowNonAscii: android.disallowNonAscii) : null,
          )
        : await _platform.savePage(encoded.data);
    if (mounted) {
      _notifier.showToast(switch (error) {
        null => context.l10n.readerToastSavedToPhotos,
        ReaderPlatform.saveUnavailable => context.l10n.readerToastSaveFailed,
        _ => error,
      });
    }
  }

  /// iOS `ReaderCapture.setCover`: the page becomes the series' custom cover (J2K's "Set as cover").
  Future<void> _setCover(PageItem page, PageLoader? loader) async {
    final mangaId = ref.read(readerProvider(widget.args)).mangaId;
    if (mangaId == null) return;
    final loaded = await _bytesOf(page, loader);
    if (!mounted) return;
    if (loaded == null) return _notifier.showToast(context.l10n.readerToastPageUnreadable);
    try {
      await ref.read(customCoversProvider).set(loaded.bytes, mangaId);
      if (mounted) _notifier.showToast(context.l10n.readerToastCoverUpdated);
    } catch (error) {
      if (mounted) _notifier.showToast(describeError(error));
    }
  }

  /// J2K's long tap: the actions for the page pressed (the later page of a spread, the page under the finger in the
  /// long strip).
  Future<void> _pageActions(Offset global, PageLoader? loader) async {
    final page = _viewer.handle?.pageAt(global);
    if (page == null) return;
    _auto.pause();
    Haptics.play(HapticEvent.press);
    final webtoon = ref.read(readerProvider(widget.args)).mode.isWebtoon;
    final action = await showPageActionsSheet(
      context,
      page: page.index,
      webtoon: webtoon,
      socialTitle: _socialAction?.title,
    );
    if (!mounted) return;
    switch (action) {
      case 'text':
        await _selectText(page, loader);
      case 'stylise':
        await _stylise(loader, page: page);
      case 'social':
        await _makeCard(loader, page: page);
      case 'long':
        _startLongCapture(loader, from: page);
      case 'bookmark':
        await _bookmarkPage(page);
      case 'share':
        await _sharePage(page, loader);
      case 'save':
        await _savePage(page, loader);
      case 'cover':
        await _setCover(page, loader);
    }
  }

  /// iOS `ReaderModel.webURL(chapterURL:baseURL:)`: chapter URLs are usually relative to the source's site, as J2K's
  /// `getChapterUrl`.
  Uri? _webUrl(ReaderState state) {
    final source = ref.read(sourceByIdProvider(widget.args.sourceId));
    return chapterWebUrl(widget.args.chapters[state.chapterIndex].url, source is WebsiteSource ? (source! as WebsiteSource).baseUrl : null);
  }

  void _toggleAuto(ReaderState state) {
    _auto.toggle(webtoon: state.mode.isWebtoon);
    if (_auto.isRunning) _setMenu(false, force: true);
  }

  void _toggleCrop(ReaderState state, ReaderSettings settings) {
    final on = !settings.displayFor(state.series, state.mode).cropBorders;
    final update = ref.read(readerSettingsProvider.notifier).update;
    if (state.series.isCustomized) {
      unawaited(_notifier.setSeries(state.series.copyWith(cropBorders: on)));
    } else if (state.mode.isWebtoon) {
      update((s) => s.copyWith(cropBordersWebtoon: on));
    } else {
      update((s) => s.copyWith(cropBorders: on));
    }
    _notifier.showToast(on ? context.l10n.readerToastCropOn : context.l10n.readerToastCropOff);
  }

  bool _rotationLocked(ReaderState state, ReaderSettings settings) => switch (settings.orientationFor(state.series)) {
        ReaderOrientation.lockedPortrait || ReaderOrientation.lockedLandscape || ReaderOrientation.lockedCurrent => true,
        _ => false,
      };

  /// iOS `shortcutAvailable`: whether [action] applies now.
  bool _available(ShortcutAction action, ReaderState state) =>
      action.isAvailable(longStrip: state.mode.isWebtoon, hasPage: _shownPage(state) != null);

  /// iOS `runShortcut`: runs a shortcut on the reader's features (Reading mode and Sleep timer open their page of the
  /// shortcuts menu, in [ReaderMinimalOverlay]).
  void _runShortcut(ShortcutAction action, ReaderState state, ReaderSettings settings, PageLoader? loader) {
    if (!_available(action, state)) return;
    final page = _shownPage(state);
    switch (action) {
      case ShortcutAction.stylisedScreenshot:
        _setMenu(false, force: true);
        unawaited(_stylise(loader));
      case ShortcutAction.longScreenshot:
        _setMenu(false, force: true);
        _startLongCapture(loader);
      case ShortcutAction.selectText:
        if (page != null) unawaited(_selectText(page, loader));
      case ShortcutAction.autoScroll:
        _toggleAuto(state);
      case ShortcutAction.sharePage:
        unawaited(_sharePage(_shownPage(state), loader));
      case ShortcutAction.savePage:
        unawaited(_savePage(_shownPage(state), loader));
      case ShortcutAction.nextChapter:
        if (_notifier.hasNextChapter) {
          HapticFeedback.lightImpact();
          _notifier.nextChapter();
        } else {
          _notifier.showToast(context.l10n.readerHandoffNoNext);
        }
      case ShortcutAction.previousChapter:
        if (_notifier.hasPreviousChapter) {
          HapticFeedback.lightImpact();
          _notifier.previousChapter();
        } else {
          _notifier.showToast(context.l10n.readerToastNoPreviousChapter);
        }
      case ShortcutAction.bookmarkPage:
        if (page == null) return;
        Haptics.play(HapticEvent.toggle);
        final existing = _bookmarkOf(state);
        if (existing != null) {
          unawaited(ref.read(pageBookmarksProvider.notifier).remove(existing.id));
          _notifier.showToast(context.l10n.readerToastPageBookmarkRemoved);
        } else {
          unawaited(_bookmarkPage(page));
        }
      case ShortcutAction.cropBorders:
        _toggleCrop(state, settings);
      case ShortcutAction.chapters:
        unawaited(_pickChapter(state.chapterIndex));
      default:
        break;
    }
  }

  // Captures --------------------------------------------------------------------------------------------------------

  /// The social action on captures ("Make a card", Friends builds).
  SocialAction? get _socialAction => ref.read(socialFeaturesProvider)?.captureAction;

  /// The current chapter's page items, in order.
  List<PageItem> _chapterPages(ReaderState state) => [
        for (final item in state.items)
          if (item is PageItem && item.chapter == state.chapterIndex) item,
      ];

  /// iOS `ReaderCapture.region`: the current chapter's pages and the part of them on screen in the long strip, or
  /// from a long-pressed page's top (the strip) or the whole page (paged modes, or a given page).
  ({List<ReaderPage> pages, StripSelection selection})? _region({PageItem? from}) {
    final state = ref.read(readerProvider(widget.args));
    final chapter = _chapterPages(state);
    if (from == null && state.mode.isWebtoon) {
      final view = _viewer.handle?.stripView;
      if (view == null || chapter.isEmpty) return null;
      final indices = [for (final p in chapter) state.items.indexOf(p)];
      if (indices.any((i) => i < 0 || i + 1 >= view.offsets.length)) return null;
      final base = view.offsets[indices.first];
      final layout = StripLayout([for (final i in indices) view.heightOf(i)], gap: view.gap);
      return (pages: [for (final p in chapter) p.page], selection: layout.selection(view.top - base, view.bottom - base));
    }
    final page = from ?? _shownPage(state);
    if (page == null) return null;
    if (state.mode.isWebtoon) {
      final index = chapter.indexWhere((p) => p.chapter == page.chapter && p.index == page.index);
      if (index >= 0) return (pages: [for (final p in chapter) p.page], selection: StripSelection.page(index));
    }
    return (pages: [page.page], selection: StripSelection.page(0));
  }

  ShotInfo _shotInfo({List<ReaderPage> pages = const [], StitchPlan? plan}) {
    final state = ref.read(readerProvider(widget.args));
    final source = ref.read(sourceByIdProvider(widget.args.sourceId));
    final shown = plan?.slices.map((s) => s.page) ?? Iterable<int>.generate(pages.length);
    final numbers = [for (final i in shown) if (i >= 0 && i < pages.length) pages[i].index + 1];
    return ShotInfo(
      title: widget.args.manga.title,
      chapter: widget.args.chapters[state.chapterIndex].name,
      pages: numbers.isEmpty
          ? ''
          : ShotInfo.pagesLabel(numbers.reduce((a, b) => a < b ? a : b), numbers.reduce((a, b) => a > b ? a : b), state.pageCount),
      source: source?.name ?? '',
      coverUrl: widget.args.manga.thumbnailUrl,
      headers: source?.headers ?? const {},
    );
  }

  ShotSeries _shotSeries() {
    final state = ref.read(readerProvider(widget.args));
    final chapter = widget.args.chapters[state.chapterIndex];
    final manga = widget.args.manga;
    return ShotSeries(
      sourceId: widget.args.sourceId,
      mangaUrl: manga.url,
      title: manga.title,
      sourceName: ref.read(sourceByIdProvider(widget.args.sourceId))?.name ?? '',
      chapterName: chapter.name,
      chapterNumber: chapter.chapterNumber >= 0 ? chapter.chapterNumber : null,
      genre: manga.genres.isEmpty ? null : manga.genres.join(', '),
    );
  }

  /// iOS `startLongCapture`: the long screenshot screen over what is on screen (from [from]'s top when given).
  void _startLongCapture(PageLoader? loader, {PageItem? from}) {
    final region = _region(from: from);
    if (region == null || loader == null) {
      _notifier.showToast(context.l10n.readerToastNoPageForScreenshot);
      return;
    }
    _auto.pause();
    unawaited(showLongCapture(
      context,
      loader: loader,
      request: LongCaptureRequest(
        pages: region.pages,
        selection: region.selection,
        scrollTo: region.selection.top,
        info: _shotInfo(),
        series: _socialAction == null ? null : _shotSeries(),
        total: ref.read(readerProvider(widget.args)).pageCount,
      ),
    ));
  }

  /// Stitches what is on screen (or [page], whole) while the spinner shows; null with a toast when it cannot.
  Future<(ReaderShot, List<ReaderPage>)?> _shot(PageLoader? loader, {PageItem? page, required String noPage}) async {
    final region = _region(from: page);
    if (region == null || loader == null) {
      _notifier.showToast(noPage);
      return null;
    }
    setState(() => _capturing = true);
    try {
      final shot = await ReaderShot.stitch(region.pages, region.selection, loader);
      if (shot == null && mounted) _notifier.showToast(context.l10n.readerToastPageNotLoaded);
      return shot == null ? null : (shot, region.pages);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// iOS `styliseVisible`: the stylised screenshot of what is on screen (or of [page], whole).
  Future<void> _stylise(PageLoader? loader, {PageItem? page}) async {
    final result = await _shot(loader, page: page, noPage: context.l10n.readerToastNoPageForScreenshot);
    if (result == null || !mounted) return;
    final (shot, pages) = result;
    await showStylisedShotSheet(
      context,
      image: shot.image,
      png: shot.png,
      info: _shotInfo(pages: pages, plan: shot.plan),
      series: _socialAction == null ? null : _shotSeries(),
    );
  }

  /// iOS `makeCard`: the social action's sheet (the card maker) over what is on screen (or [page], whole).
  Future<void> _makeCard(PageLoader? loader, {PageItem? page}) async {
    final social = ref.read(socialFeaturesProvider);
    if (social == null) return;
    final result = await _shot(loader, page: page, noPage: context.l10n.readerToastNoPageForCard);
    if (result == null || !mounted) return;
    await social.openCaptureSheet(context, image: result.$1.png, series: _shotSeries());
  }

  /// iOS `capture.liveText`: the page on its own with Live Text.
  Future<void> _selectText(PageItem page, PageLoader? loader) async {
    _auto.pause();
    final loaded = await _bytesOf(page, loader);
    if (!mounted) return;
    if (loaded == null) return _notifier.showToast(context.l10n.readerToastPageNotLoaded);
    final shown = await _platform.showLiveText(loaded.bytes, title: context.l10n.readerPageLabel(page.index + 1));
    if (!shown && mounted) _notifier.showToast(context.l10n.readerToastLiveTextUnavailable);
  }

  // Finishing a chapter ---------------------------------------------------------------------------------------------

  /// Chapters the trackers were told about while the reader is open (iOS `syncedChapters`).
  final _syncedChapters = <int>{};

  /// The trackers' update per chapter while it runs, so the finish hook speaks after them.
  final _tracking = <int, Future<void>>{};

  /// iOS `saveProgress` at the last page: every time, sync and delete after reading; once per chapter (again after a
  /// failure, never in incognito) the trackers, whose line shows as the toast with a success or failure haptic.
  void _lastPageReached(int? chapter) {
    final mangaId = ref.read(readerProvider(widget.args)).mangaId;
    final hook = ref.read(readerHooksProvider).lastPageReached;
    if (chapter == null || mangaId == null || hook == null) return;
    final track = !_notifier.incognito && !_syncedChapters.contains(chapter);
    if (track) _syncedChapters.add(chapter);
    final run = () async {
      final outcome = await hook(ref, mangaId: mangaId, chapter: widget.args.chapters[chapter], track: track);
      if (!track) return;
      if (outcome.failures > 0) _syncedChapters.remove(chapter);
      if (!mounted) return;
      if (outcome.message case final message?) {
        Haptics.play(Haptics.eventForSyncFailures(outcome.failures));
        _notifier.showToast(message);
      }
    }();
    if (track) _tracking[chapter] = run.whenComplete(() => _tracking.remove(chapter));
  }

  // Sleep timer -----------------------------------------------------------------------------------------------------

  void _armSleepTimer(SleepTimerState timer) {
    _sleepTimer?.cancel();
    final deadline = timer.deadline;
    if (deadline == null || timer.fired) return;
    _sleepTimer = Timer(deadline.difference(DateTime.now()).isNegative ? Duration.zero : deadline.difference(DateTime.now()), () {
      if (mounted && ref.read(sleepTimerProvider.notifier).fireIfDue()) _sleep();
    });
  }

  void _sleep() {
    _autoWasRunning = _auto.isRunning;
    _auto.pause();
    unawaited(_platform.setKeepScreenOn(false));
  }

  void _keepReading() {
    ref.read(sleepTimerProvider.notifier).resume();
    unawaited(_platform.setKeepScreenOn(ref.read(readerSettingsProvider).keepScreenOn));
    if (_autoWasRunning) {
      _autoWasRunning = false;
      _auto.start(webtoon: ref.read(readerProvider(widget.args)).mode.isWebtoon);
    }
  }

  // Build -----------------------------------------------------------------------------------------------------------

  /// iOS `ReaderView.background`: white, gray (white at 20%), or black (the smart backgrounds use black until pages
  /// are colour-detected).
  Color _background(ReaderSettings settings) => switch (settings.background) {
        0 => _white,
        4 => const Color(0xFF333333),
        _ => const Color(0xFF000000),
      };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(readerProvider(widget.args));
    final settings = ref.watch(readerSettingsProvider);
    final loader = ref.watch(pageLoaderProvider(widget.args.sourceId));
    final sleep = ref.watch(sleepTimerProvider);
    // The translation follows the reader: the page shown and the pages after it.
    final reading = ref.read(readerProvider(widget.args));
    _translation.pageShown(loader: loader, items: reading.items, position: reading.position, readingMode: reading.mode);
    ref.listen(readerProvider(widget.args).select((s) => (s.position, s.items.length, s.mode)), (_, _) {
      final now = ref.read(readerProvider(widget.args));
      _translation.pageShown(loader: loader, items: now.items, position: now.position, readingMode: now.mode);
    });
    ref.listen(readerProvider(widget.args).select((s) => s.menuVisible), (_, visible) {
      _systemBars(visible: visible);
      if (visible) _auto.pause();
    });
    ref.listen(readerAndroidOptionsProvider.select((o) => o.fullscreen), (_, _) {
      _systemBars(visible: ref.read(readerProvider(widget.args)).menuVisible);
    });
    ref.listen(readerProvider(widget.args).select((s) => (s.series.orientation, s.mangaId)), (_, _) => _applyPlatform());
    ref.listen(readerSettingsProvider.select((s) => (s.orientation, s.keepScreenOn, s.filtersFor(state.mangaId).screenBrightness)), (_, _) => _applyPlatform());
    // J2K shows the tap zones again whenever their layout changes (iOS `onChange(of: navigation)`): the zones resolved
    // for the reading mode, so changing the mode can change them too, and the inversion.
    final zones = (_navigation(state, settings), _tapInversion(state, settings));
    if (zones != _shownZones) {
      final changed = _shownZones != null;
      _shownZones = zones;
      if (changed && _started) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _showTapZones() : null);
    }
    ref.listen(readerProvider(widget.args).select((s) => s.page), (_, _) => _auto.pageShown());
    ref.listen(readerProvider(widget.args).select((s) => s.lastPageReached), (_, reached) => _lastPageReached(reached?.chapter));
    ref.listen(readerProvider(widget.args).select((s) => s.finishedChapter), (_, index) async {
      // Reading goals and the Reading plan (readerHooksProvider) once the trackers have spoken: their line shows as
      // the toast, and the plan's nudge card over the bottom of the reader.
      final mangaId = ref.read(readerProvider(widget.args)).mangaId;
      final finished = ref.read(readerHooksProvider).chapterFinished;
      if (index == null || index < 0 || mangaId == null || finished == null) return;
      await _tracking[index];
      if (!mounted) return;
      final result = await finished(
        ref,
        mangaId: mangaId,
        chapter: widget.args.chapters[index],
        wantsToast: ref.read(readerProvider(widget.args)).toast == null,
      );
      if (!mounted) return;
      if (result.toast case final toast?) _notifier.showToast(toast);
      if (result.nudge != null) setState(() => _nudge = result.nudge);
    });
    ref.listen(readerProvider(widget.args).select((s) => s.chapterEnds), (_, _) {
      if (ref.read(sleepTimerProvider.notifier).fireAtChapterEnd()) _sleep();
    });
    ref.listen(readerProvider(widget.args).select((s) => s.pages == null), (_, loading) {
      if (!loading && !_started) {
        _started = true;
        final opened = ref.read(readerProvider(widget.args));
        if (opened.items.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _showTapZonesOnOpen(opened) : null);
        // Android `pref_show_reading_mode`: the mode's name once, as a chapter opens.
        if (Platform.isAndroid && ref.read(readerAndroidOptionsProvider).showReadingMode) _notifier.showToast(opened.mode.label(context.l10n));
      }
    });
    ref.listen(readerProvider(widget.args).select((s) => s.toast), (_, toast) {
      _toastTimer?.cancel();
      if (toast == null) return;
      // Announced, and kept 5 s with VoiceOver (iOS `AccessibilityNotification.Announcement`).
      final screenReader = MediaQuery.accessibleNavigationOf(context);
      if (screenReader) SemanticsService.sendAnnouncement(View.of(context), toast, Directionality.of(context));
      _toastTimer = Timer(Duration(milliseconds: screenReader ? 5000 : 2500), () => mounted ? _notifier.clearToast() : null);
    });
    // Another chapter opened from scratch, or another viewer: auto-scroll stops.
    ref.listen(readerProvider(widget.args).select((s) => (s.session, s.mode)), (_, _) => _auto.pause());
    ref.listen(sleepTimerProvider, (_, next) => _armSleepTimer(next));
    _auto.displayScale = MediaQuery.devicePixelRatioOf(context);

    final android = ref.watch(readerAndroidOptionsProvider);
    final onAndroid = Platform.isAndroid;
    final notifier = _notifier;
    final chapter = widget.args.chapters[state.chapterIndex];
    final filters = settings.filtersFor(state.mangaId);
    final display = settings.displayFor(state.series, state.mode);
    ref.watch(pageBookmarksProvider);
    final minimal = settings.overlayStyle == ReaderOverlayStyle.minimal;
    final padding = MediaQuery.paddingOf(context);
    final items = state.items;
    final hooks = ref.read(readerHooksProvider);
    final pace = ref.watch(readingPaceProvider).value ?? ReadingPace.fallback;

    TransitionStatus status(TransitionItem item) {
      final to = item.to;
      if (to == null) return const TransitionStatus();
      final counts = [for (final c in {for (final i in items) if (i is PageItem) i.chapter}) state.pageCountOf(c)!.toDouble()];
      final pages = state.pageCountOf(to) ?? ReadingPace.median(counts)?.round();
      final seconds = pace.seconds(pages);
      return TransitionStatus(
        downloaded: state.downloadedChapters.contains(to),
        onDevice: widget.args.sourceId == localSourceId,
        loaded: state.isLoaded(to),
        error: state.chapterErrors[to],
        pages: state.pageCountOf(to),
        estimate: seconds == null ? null : ReadingPace.label(seconds, l10n: context.l10n),
        onRetry: () => notifier.retryChapter(to),
      );
    }

    Widget? queueOffer(TransitionItem item) {
      final manga = notifier.mangaRecord;
      return item.to == null && manga != null ? hooks.queueOffer?.call(context, manga) : null;
    }

    Widget pagedTransition(BuildContext context, TransitionItem item) {
      final next = item.to == null ? null : widget.args.chapters[item.to!];
      final from = widget.args.chapters[item.from];
      return ChapterTransitionPage(
        key: ValueKey(item.id),
        finished: from,
        next: next,
        status: status(item),
        celebrate: () => notifier.celebrateFinishing(item.from),
        missing: next == null ? 0 : missingChapters(from: from, to: next),
        queueOffer: queueOffer(item),
      );
    }

    Widget stripTransition(BuildContext context, TransitionItem item) {
      final next = item.to == null ? null : widget.args.chapters[item.to!];
      final from = widget.args.chapters[item.from];
      return StripTransitionCard(
        key: ValueKey(item.id),
        finished: from,
        next: next,
        status: status(item),
        celebrate: () => notifier.celebrateFinishing(item.from),
        missing: next == null ? 0 : missingChapters(from: from, to: next),
        queueOffer: queueOffer(item),
      );
    }

    final reader = CupertinoPageScaffold(
      backgroundColor: _background(settings),
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: Stack(
            fit: StackFit.expand,
            children: [
              if (items.isNotEmpty && loader != null)
                _pageTouch(ReaderFilterLayer(
                  config: filters,
                  child: LayoutBuilder(
                    builder: (context, box) => Semantics(
                      // The tap zones as VoiceOver actions: the menu and turning pages.
                      customSemanticsActions: {
                        CustomSemanticsAction(label: state.menuVisible ? context.l10n.readerHideMenu : context.l10n.readerShowMenu): () => _setMenu(!state.menuVisible),
                        CustomSemanticsAction(label: context.l10n.readerNextPage): () => _go(1),
                        CustomSemanticsAction(label: context.l10n.readerPreviousPage): () => _go(-1),
                        // iOS `ReaderCaptureLayer` clears `pressedPage` at once when "Long tap for page actions" is off.
                        CustomSemanticsAction(label: context.l10n.readerPageActions): () {
                          if (!ref.read(readerSettingsProvider).longTapActions) return;
                          final box = context.findRenderObject() as RenderBox?;
                          if (box != null && box.hasSize) _pageActions(box.localToGlobal(box.size.center(Offset.zero)), loader);
                        },
                      },
                      // iOS `LongPressGesture(minimumDuration: 0.45)`, shorter than Flutter's default 500 ms.
                      child: RawGestureDetector(
                        gestures: {
                          if (settings.longTapActions)
                            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                              () => LongPressGestureRecognizer(duration: _pageLongPress),
                              (r) => r.onLongPressStart = (details) => _pageActions(details.globalPosition, loader),
                            ),
                        },
                        child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) => _tap(details.localPosition, box.biggest, state, settings),
                        onDoubleTapDown: settings.doubleTapZoom && !(onAndroid && state.mode.isWebtoon && !android.webtoonDoubleTapZoom) ? (details) => _doubleTapAt = details.globalPosition : null,
                        onDoubleTap: settings.doubleTapZoom && !(onAndroid && state.mode.isWebtoon && !android.webtoonDoubleTapZoom) ? () => _viewer.handle?.toggleZoom(_doubleTapAt) : null,
                        child: state.mode.isWebtoon
                            ? WebtoonViewer(
                                key: ValueKey(('strip', state.session)),
                                items: items,
                                loader: loader,
                                controller: _strip,
                                position: _slidingPosition(state) ?? state.position,
                                onShown: notifier.didShow,
                                transition: stripTransition,
                                stopsFling: (t) => t.to != null && !state.isLoaded(t.to!),
                                display: display,
                                gap: settings.stripGap(state.mode),
                                sidePaddingPercent: PageWidth.stripSidePadding(
                                  percent: settings.pageWidth,
                                  phonePadding: settings.webtoonSidePadding,
                                  width: box.maxWidth,
                                  height: box.maxHeight,
                                  pad: isPadDevice(),
                                ),
                                enhance: settings.enhancePages,
                                doubleTapDuration: settings.doubleTapSpeed.duration,
                                handle: _viewer,
                                fit: onAndroid ? android.stripFit : StripFit.none,
                                allowZoomOut: onAndroid && !android.webtoonDisableZoomOut,
                              )
                            : PagedViewer(
                                key: ValueKey((state.mode, state.session)),
                                items: items,
                                loader: loader,
                                mode: state.mode,
                                position: _slidingPosition(state) ?? state.position,
                                onShown: notifier.didShow,
                                transition: pagedTransition,
                                display: display,
                                settings: settings,
                                controller: _viewer,
                                widthFactor: PageWidth.factor(
                                  percent: settings.pageWidth,
                                  width: box.maxWidth,
                                  height: box.maxHeight,
                                  pad: isPadDevice(),
                                ),
                                panels: state.series.panelByPanel ? panelFinder(loader, _panelCache) : null,
                                animated: _sliding == null && (!onAndroid || android.pageTransitions),
                                splitWide: onAndroid && android.pagedSplits,
                                splitInvert: android.dualPageInvert,
                                rotateQuarterTurns: onAndroid ? android.pagedRotation : 0,
                                landscapeZoom: onAndroid && android.landscapeZoom,
                              ),
                      ),
                      ),
                    ),
                  ),
                ))
              else
                _Status(state: state, onClose: _close),
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _tapZones ? 1 : 0,
                    duration: Duration(milliseconds: _tapZones ? 200 : 1000),
                    curve: _tapZones ? Curves.easeIn : Curves.easeOut,
                    child: TapZonesOverlay(navigation: _navigation(state, settings), mode: state.mode, invert: _tapInversion(state, settings)),
                  ),
                ),
              if (onAndroid && state.pageCount > 0 && android.navigatorShows(state.mode))
                Positioned.fill(
                  child: ReaderVerticalNavigator(
                    page: _sliding ?? state.page,
                    count: state.pageCount,
                    options: android,
                    onPage: notifier.setPage,
                  ),
                ),
              if (onAndroid && android.flash) Positioned.fill(child: ReaderFlash(page: state.position, options: android)),
              if (!state.menuVisible && state.pageCount > 0 && (settings.showPageNumber || (onAndroid && android.showPagePill)))
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: padding.bottom + 8,
                  child: IgnorePointer(
                    child: Center(
                      child: PageNumberPill(
                        page: _sliding ?? state.page,
                        count: state.pageCount,
                        chapter: widget.args.chapters.elementAtOrNull(state.chapterIndex)?.name ?? '',
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: _MenuTransition(
                  visible: state.menuVisible,
                  child: minimal
                      ? _minimalMenu(state, settings, loader)
                      : _regularMenu(state, settings, loader),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: padding.top + (state.menuVisible ? 64 : 12),
                child: ListenableBuilder(
                  listenable: _translation,
                  builder: (context, _) => ReaderTranslationBanner(translation: _translation),
                ),
              ),
              if (_showsBarTip(state, settings))
                Positioned.fill(
                  child: ReaderBarTip(
                    anchorKey: _translateKey,
                    onDismiss: _dismissBarTip,
                    onCustomise: () {
                      _dismissBarTip();
                      _openSettings(tab: ReaderSettingsTab.interface);
                    },
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(animation), child: child),
                  ),
                  child: _quickSettings
                      ? ReaderQuickSettings(
                          key: const ValueKey('quick'),
                          args: widget.args,
                          autoScroll: _auto,
                          onAllSettings: () {
                            _closeQuickSettings();
                            _openSettings();
                          },
                          onClose: _closeQuickSettings,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: padding.bottom + (state.menuVisible && !minimal ? 150 : 44),
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: state.toast == null ? const SizedBox.shrink() : ReaderToast(key: ValueKey(state.toast), message: state.toast!),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(animation), child: child),
                  ),
                  child: _nudge == null
                      ? const SizedBox.shrink()
                      : SafeArea(
                          key: const ValueKey('nudge'),
                          top: false,
                          child: Center(child: _nudge!(context, () => setState(() => _nudge = null), _close)),
                        ),
                ),
              ),
              Center(
                child: IgnorePointer(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: _capturing
                        ? Semantics(
                            key: const ValueKey('capturing'),
                            label: context.l10n.readerMakingScreenshot,
                            child: const SizedBox.square(
                              dimension: 84,
                              child: ReaderBar(child: Center(child: CupertinoActivityIndicator(color: _white, radius: 14))),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
              // iOS `.transition(.opacity)` with `.animation(.easeInOut(duration: 0.6), value: fired)`.
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 600),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  child: sleep.fired
                      ? _StillReading(
                          key: const ValueKey('sleep-overlay'),
                          minutes: sleep.minutes,
                          onResume: _keepReading,
                          // iOS `ReaderSleepGuard`: turning the timer off only gives the screen back its keep-awake
                          // setting; auto-scroll that was paused stays paused (only "Keep reading" restarts it).
                          onTurnOff: () {
                            ref.read(sleepTimerProvider.notifier).set(0);
                            _autoWasRunning = false;
                            unawaited(_platform.setKeepScreenOn(ref.read(readerSettingsProvider).keepScreenOn));
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
      ),
    );
    // Android `cutout_short` off: the pages stay clear of the sides a camera cutout takes in landscape.
    // Android `fullscreen` off: the pages stay clear of the bars too.
    final inset = onAndroid && !android.fullscreen
        ? Padding(padding: EdgeInsets.fromLTRB(padding.left, padding.top, padding.right, padding.bottom), child: reader)
        : onAndroid && !android.drawUnderCutout
            ? Padding(padding: EdgeInsets.only(left: padding.left, right: padding.right), child: reader)
            : reader;
    final panelled = _withSidePanel(inset, state, settings);
    // The reading lock (habits) covers the reader when today's limit is reached.
    // The status bar shows with the menu, in light content over the reader as on iOS (its menus are dark).
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarStyle(lightIcons: true),
      child: ref.read(readerHooksProvider).wrap?.call(context, panelled, chapter: chapter.url, close: _close) ?? panelled,
    );
  }

  /// iOS `ReaderTouchState` watches only the pages' scroll view: a touch on the pages stops auto-scroll, a tap that
  /// only stops the pages moving does nothing else, and dragging the pages more than 10 points hides the menu
  /// (`wireTouch` → `ReaderTapDecision.dragHidesMenu`). Touches on the menu (sliders, the Minimal shortcuts button)
  /// never reach this listener, so dragging them leaves the menu open.
  Widget _pageTouch(Widget child) => Listener(
        onPointerDown: (event) {
          _auto.pause();
          _wasScrolling = _viewer.handle?.scrolling ?? false;
          _downAt = event.position;
        },
        onPointerMove: (event) {
          final down = _downAt;
          if (down == null || (event.position - down).distance <= ref.read(readerAndroidOptionsProvider).hideDrag) return;
          _downAt = null;
          final now = ref.read(readerProvider(widget.args));
          if (now.menuVisible && ref.read(readerSettingsProvider).hideControlsWhenScrolling) _setMenu(false, force: true);
        },
        onPointerUp: (_) => _downAt = null,
        onPointerCancel: (_) => _downAt = null,
        child: child,
      );

  // Regular menu ----------------------------------------------------------------------------------------------------

  Widget _regularMenu(ReaderState state, ReaderSettings settings, PageLoader? loader) {
    final hasPage = _shownPage(state) != null;
    final chapter = widget.args.chapters[state.chapterIndex];
    final bookmark = _bookmarkOf(state);
    final placement = settings.sliderPlacement;
    final slides = settings.showPageSlider && state.pageCount > 1;
    final hasSlider = slides || settings.showChapterButtons;
    final web = settings.showWebButton ? _webUrl(state) : null;
    final details = ref.read(detailsPlatformProvider);
    ReaderSliderRow sliderRow({required bool vertical}) => ReaderSliderRow(
          page: _sliding ?? state.page,
          pageCount: state.pageCount,
          showSlider: settings.showPageSlider,
          showChapterButtons: settings.showChapterButtons,
          rightToLeft: state.mode == ReadingMode.rightToLeft,
          vertical: vertical,
          // J2K moves the pages as the slider is dragged, not only on release.
          onSlide: (page) => setState(() => _sliding = page),
          onSlideEnd: (page) {
            setState(() => _sliding = null);
            _notifier.setPage(page);
          },
          onPreviousChapter: _notifier.hasPreviousChapter ? _notifier.previousChapter : null,
          onNextChapter: _notifier.hasNextChapter ? _notifier.nextChapter : null,
        );
    final top = ReaderTopBar(
      title: _displayTitle,
      chapterName: chapter.name,
      onClose: _close,
      actions: [
        ReaderControl(
          icon: state.bookmarked ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
          label: state.bookmarked ? context.l10n.readerRemoveBookmark : context.l10n.readerBookmark,
          highlighted: state.bookmarked,
          onPressed: () {
            HapticFeedback.lightImpact();
            _notifier.toggleChapterBookmark();
          },
        ),
        ReaderControl(
          glyph: bookmark == null ? ReaderGlyph.bookmarkSquare : ReaderGlyph.bookmarkSquareFill,
          label: bookmark == null ? context.l10n.readerShortcutBookmarkPage : context.l10n.readerRemovePageBookmark,
          highlighted: bookmark != null,
          onPressed: hasPage ? () => _togglePageBookmark(state) : null,
        ),
        ReaderMenuControl(
          icon: CupertinoIcons.camera_viewfinder,
          label: context.l10n.readerCapture,
          entries: () => [
            // iOS `ReaderCaptureMenu`: the menu hides first, so none of the reader's controls show.
            YorinMenuAction(
              label: context.l10n.readerShortcutLongScreenshot,
              icon: CupertinoIcons.rectangle_expand_vertical,
              symbol: 'rectangle.portrait.arrowtriangle.2.outward',
              onTap: () {
                _setMenu(false, force: true);
                _startLongCapture(loader);
              },
            ),
            YorinMenuAction(
              label: context.l10n.readerShortcutStylisedScreenshot,
              icon: CupertinoIcons.sparkles,
              symbol: 'sparkles.rectangle.stack',
              onTap: () {
                _setMenu(false, force: true);
                unawaited(_stylise(loader));
              },
            ),
            if (_socialAction case final social?)
              YorinMenuAction(
                label: social.title,
                icon: social.icon,
                onTap: () {
                  _setMenu(false, force: true);
                  unawaited(_makeCard(loader));
                },
              ),
            if (hasPage) ...[
              const YorinMenuDivider(),
              YorinMenuAction(
                label: context.l10n.readerShortcutSelectText,
                icon: CupertinoIcons.doc_text_viewfinder,
                symbol: 'text.viewfinder',
                onTap: () => _selectText(_shownPage(state)!, loader),
              ),
              YorinMenuAction(
                label: context.l10n.readerShortcutSharePage,
                icon: CupertinoIcons.share,
                symbol: 'square.and.arrow.up',
                onTap: () => _sharePage(_shownPage(state), loader),
              ),
              YorinMenuAction(
                label: context.l10n.readerShortcutSavePage,
                icon: CupertinoIcons.arrow_down_to_line,
                symbol: 'arrow.down.to.line',
                onTap: () => _savePage(_shownPage(state), loader),
              ),
            ],
          ],
        ),
        ReaderControl(icon: CupertinoIcons.list_bullet, label: context.l10n.readerShortcutChapters, onPressed: () => _pickChapter(state.chapterIndex)),
        if (_panelAvailable(settings))
          ReaderControl(
            icon: CupertinoIcons.sidebar_right,
            label: _showsPanel(settings) ? context.l10n.readerPanelHide : context.l10n.readerPanelShow,
            highlighted: _showsPanel(settings),
            onPressed: _togglePanel,
          ),
      ],
    );
    final bottom = GestureDetector(
      // J2K's reader sheet: swiping the bottom bar up opens the quick settings (iOS: a drag of at least 24 points
      // that ends more than 40 up, more up than sideways).
      onPanStart: (_) => _swipe = Offset.zero,
      onPanUpdate: (d) => _swipe += d.delta,
      onPanEnd: (_) {
        if (_swipe.distance >= 24 && -_swipe.dy > 40 && _swipe.dy.abs() > _swipe.dx.abs()) _openQuickSettings();
        _swipe = Offset.zero;
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([_auto, _translation]),
        builder: (context, _) => ReaderBottomBar(
          sliderRow: !placement.isVertical && hasSlider ? sliderRow(vertical: false) : null,
          items: _barItems(
            state,
            settings,
            onWebPage: web == null || !details.canOpenWebView ? null : () => details.openWebView(context, web, title: chapter.name),
          ),
        ),
      ),
    );
    return SafeArea(
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: top),
        const Spacer(),
        if (placement.isVertical && hasSlider) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Align(
              alignment: placement == ReaderSliderPlacement.right ? Alignment.centerRight : Alignment.centerLeft,
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.55,
                child: ReaderBar(padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4), child: sliderRow(vertical: true)),
              ),
            ),
          ),
          const Spacer(),
        ],
        Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 4), child: bottom),
      ]),
    );
  }

  /// The bottom bar's buttons (iOS `bottomButtons`): the ones chosen in Settings › Reader in their order, the web
  /// page after Translate (or at the end), then Settings.
  List<ReaderBarItem> _barItems(ReaderState state, ReaderSettings settings, {VoidCallback? onWebPage}) {
    final l10n = context.l10n;
    final mode = readingModeSymbol(state.mode);
    final items = <ReaderBarItem>[
      for (final button in settings.barButtons)
        switch (button) {
          ReaderBarButton.readingMode => ReaderBarItem(
              icon: mode.icon,
              glyph: mode.glyph,
              title: state.mode.label(l10n),
              caption: state.mode == ReadingMode.continuousVertical ? l10n.readerBarCaptionContinuous : null,
              semanticLabel: l10n.readerShortcutReadingMode,
              semanticValue: state.mode.label(l10n),
              capsule: true,
              menu: () => readingModeMenuEntries(l10n, (m) => _setReadingMode(state, m)),
            ),
          ReaderBarButton.translate => _translateBarItem(),
          ReaderBarButton.autoScroll => ReaderBarItem(
              icon: _auto.isRunning ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              title: _auto.isRunning ? l10n.readerPauseAutoScroll : l10n.readerQuickAutoScroll,
              caption: _auto.isRunning ? l10n.readerBarCaptionPause : l10n.readerQuickAutoScroll,
              onTap: () => _toggleAuto(state),
            ),
          ReaderBarButton.quickSettings => ReaderBarItem(
              icon: CupertinoIcons.slider_horizontal_3,
              title: l10n.readerQuickSettingsTitle,
              caption: l10n.readerBarCaptionPage,
              onTap: _openQuickSettings,
            ),
        },
    ];
    if (onWebPage != null) {
      final translate = settings.barButtons.indexOf(ReaderBarButton.translate);
      items.insert(
        translate < 0 ? items.length : translate + 1,
        ReaderBarItem(icon: CupertinoIcons.globe, title: l10n.readerOpenInWebView, caption: l10n.readerBarCaptionWeb, onTap: onWebPage),
      );
    }
    items.add(ReaderBarItem(icon: CupertinoIcons.gear_solid, title: l10n.readerSettingsButton, capsule: true, onTap: _openSettings));
    return items;
  }

  /// Translate (iOS `translateMenu`): always "Translate"; the first tap opens the sheet, and once on, the menu (Original
  /// or Translated, Retranslate, settings, Stop). The page shown translated is the filled icon in the accent.
  ReaderBarItem _translateBarItem() {
    final l10n = context.l10n;
    final t = _translation;
    return ReaderBarItem(
      icon: t.enabled ? CupertinoIcons.chat_bubble_text_fill : CupertinoIcons.chat_bubble_text,
      title: l10n.translationTranslate,
      semanticValue: t.enabled ? (t.showingTranslation ? l10n.readerBarTranslated : l10n.readerBarOriginal) : null,
      capsule: true,
      highlighted: t.enabled && t.showingTranslation,
      anchorKey: _translateKey,
      onTap: t.enabled ? null : () => unawaited(t.openSheet(context)),
      menu: t.enabled ? () => t.menuEntries(context, l10n) : null,
    );
  }

  /// Whether the one-time Translate tip shows: the menu is up with a Translate button, and it was never dismissed.
  bool _showsBarTip(ReaderState state, ReaderSettings settings) =>
      state.menuVisible && !_quickSettings && !settings.barTipSeen && settings.barButtons.contains(ReaderBarButton.translate);

  void _dismissBarTip() => unawaited(ref.read(readerSettingsProvider.notifier).update((s) => s.copyWith(barTipSeen: true)));

  // Minimal menu ----------------------------------------------------------------------------------------------------

  Widget _minimalMenu(ReaderState state, ReaderSettings settings, PageLoader? loader) {
    final hasPage = _shownPage(state) != null;
    final chapter = widget.args.chapters[state.chapterIndex];
    final sleep = ref.watch(sleepTimerProvider);
    final bookmark = _bookmarkOf(state);
    final number = chapter.chapterNumber;
    final subtitle = number >= 0 ? context.l10n.readerMinimalSubtitle(minimalChapterNumber(number), chapter.name) : chapter.name;
    final buttons = <MinimalButtonSpec>[
      for (final b in settings.minimalButtons)
        ?_minimalButton(b, state, settings, loader, hasPage, bookmark != null, sleep.isOn),
    ];
    // Translate sits under the gear while it is one of the bottom bar's buttons (iOS `minimalTranslateButton`): the
    // same sheet, menu and accent as the bar's.
    final translate = settings.barButtons.contains(ReaderBarButton.translate) ? _translateBarItem() : null;
    final rows = [
      for (final action in ShortcutAction.menuActions)
        if (_available(action, state))
          ShortcutRowSpec(
            action: action,
            title: action == ShortcutAction.autoScroll && _auto.isRunning ? context.l10n.readerPauseAutoScroll : action.label(context.l10n),
            icon: action == ShortcutAction.autoScroll && _auto.isRunning ? CupertinoIcons.pause_fill : shortcutSymbol(action).icon,
            glyph: shortcutSymbol(action).glyph,
            hint: ShortcutGesture.values.where((g) => settings.shortcut(g) == action).firstOrNull?.label(context.l10n),
          ),
    ];
    return ReaderMinimalOverlay(
      settings: settings,
      title: _displayTitle,
      subtitle: subtitle,
      onClose: _close,
      onInfo: () => context.push(Routes.manga(widget.args.sourceId), extra: widget.args.manga),
      page: _sliding ?? state.page,
      pageCount: state.pageCount,
      rightToLeft: state.mode == ReadingMode.rightToLeft,
      onSlide: (page) => setState(() => _sliding = page),
      onSlideEnd: (page) {
        setState(() => _sliding = null);
        _notifier.setPage(page);
      },
      onPreviousChapter: _notifier.hasPreviousChapter ? _notifier.previousChapter : null,
      onNextChapter: _notifier.hasNextChapter ? _notifier.nextChapter : null,
      // iOS: the gear opens the sheet on its Reading tab.
      onSettings: () => _openSettings(tab: ReaderSettingsTab.reading),
      buttons: buttons,
      translate: translate == null
          ? null
          : MinimalButtonSpec(
              icon: translate.icon,
              label: translate.title,
              semanticValue: translate.semanticValue,
              highlighted: translate.highlighted,
              onTap: translate.onTap,
              menu: translate.menu,
              anchorKey: translate.anchorKey,
            ),
      shortcutRows: rows,
      runShortcut: (action) => _runShortcut(action, state, settings, loader),
      mode: state.mode,
      onMode: (mode) => _setReadingMode(state, mode),
      sleepMinutes: sleep.minutes,
      onSleep: (m) => ref.read(sleepTimerProvider.notifier).set(m),
      onEditShortcuts: () => _openSettings(tab: ReaderSettingsTab.interface),
    );
  }

  MinimalButtonSpec? _minimalButton(
    MinimalButtonKind button,
    ReaderState state,
    ReaderSettings settings,
    PageLoader? loader,
    bool hasPage,
    bool pageBookmarked,
    bool sleeping,
  ) {
    switch (button) {
      case MinimalButtonKind.rotationLock:
        // iOS hides it where rotation cannot be locked (an iPad in a resizable window).
        if (!orientationLockSupported(context)) return null;
        final on = _rotationLocked(state, settings);
        return MinimalButtonSpec(
          icon: on ? CupertinoIcons.lock_rotation : CupertinoIcons.lock_rotation_open,
          label: on ? context.l10n.readerUnlockRotation : context.l10n.readerLockRotation,
          highlighted: on,
          onTap: () {
            Haptics.play(HapticEvent.toggle);
            unawaited(_notifier.setSeries(state.series.copyWith(orientation: on ? ReaderOrientation.free : ReaderOrientation.lockedCurrent)));
            _notifier.showToast(on ? context.l10n.readerToastRotationUnlocked : context.l10n.readerToastRotationLocked);
          },
        );
      case MinimalButtonKind.cropBorders:
        final on = settings.displayFor(state.series, state.mode).cropBorders;
        return MinimalButtonSpec(
          icon: CupertinoIcons.crop,
          label: on ? context.l10n.readerCropBordersOnLabel : context.l10n.readerCropBordersOffLabel,
          highlighted: on,
          onTap: () {
            // iOS `runMinimalButton`: the crop button plays the toggle haptic before toggling.
            Haptics.play(HapticEvent.toggle);
            _toggleCrop(state, settings);
          },
        );
      case MinimalButtonKind.bookmarkChapter:
        final on = state.bookmarked;
        return MinimalButtonSpec(
          icon: on ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
          label: on ? context.l10n.readerRemoveChapterBookmark : context.l10n.readerMinimalButtonBookmarkChapter,
          highlighted: on,
          onTap: () async {
            Haptics.play(HapticEvent.toggle);
            await _notifier.toggleChapterBookmark();
            if (!mounted) return;
            _notifier.showToast(ref.read(readerProvider(widget.args)).bookmarked
                ? context.l10n.readerToastChapterBookmarked
                : context.l10n.readerToastChapterBookmarkRemoved);
          },
        );
      case MinimalButtonKind.bookmarkPage:
        if (!hasPage) return null;
        return MinimalButtonSpec(
          glyph: pageBookmarked ? ReaderGlyph.bookmarkSquareFill : ReaderGlyph.bookmarkSquare,
          label: pageBookmarked ? context.l10n.readerRemovePageBookmark : context.l10n.readerShortcutBookmarkPage,
          highlighted: pageBookmarked,
          // iOS `runMinimalButton(.bookmarkPage)` → `runShortcut(.bookmarkPage)`: removing says "Page bookmark removed".
          shortcut: ShortcutAction.bookmarkPage,
        );
      case MinimalButtonKind.autoScroll:
        final on = _auto.isRunning;
        return MinimalButtonSpec(
          icon: on ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
          label: on ? context.l10n.readerPauseAutoScroll : context.l10n.readerQuickAutoScroll,
          highlighted: on,
          onTap: () => _toggleAuto(state),
        );
      case MinimalButtonKind.sleepTimer:
        return MinimalButtonSpec(
          icon: CupertinoIcons.moon_zzz,
          label: context.l10n.readerShortcutSleepTimer,
          highlighted: sleeping,
          shortcut: ShortcutAction.sleepTimer,
        );
      case MinimalButtonKind.readingMode:
        return MinimalButtonSpec(
          icon: CupertinoIcons.book,
          label: context.l10n.readerShortcutReadingMode,
          shortcut: ShortcutAction.readingMode,
        );
      case MinimalButtonKind.chapters ||
            MinimalButtonKind.sharePage ||
            MinimalButtonKind.savePage ||
            MinimalButtonKind.stylisedScreenshot ||
            MinimalButtonKind.longScreenshot:
        final action = button.action!;
        // Hidden where it does not apply (iOS `minimalButtonLook`).
        if (!_available(action, state)) return null;
        return MinimalButtonSpec(
          icon: shortcutSymbol(action).icon,
          label: action.label(context.l10n),
          onTap: () => _runShortcut(action, state, settings, loader),
        );
    }
  }
}

/// The menu's appearance (iOS `.transition(.opacity.combined(with: .offset(y: 8)))`, 0.18 s ease out).
class _MenuTransition extends StatefulWidget {
  const _MenuTransition({required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  State<_MenuTransition> createState() => _MenuTransitionState();
}

/// Once the bars have faded out they are neither painted nor animated (iOS removes the menu's views while it is
/// hidden): the title marquee stops instead of redrawing the hidden bars every frame for the whole session.
class _MenuTransitionState extends State<_MenuTransition> {
  late bool _gone = !widget.visible;

  @override
  void didUpdateWidget(_MenuTransition old) {
    super.didUpdateWidget(old);
    if (widget.visible) _gone = false;
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.visible;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduce ? 120 : 180);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        curve: Curves.easeOut,
        onEnd: () {
          if (!widget.visible && !_gone && mounted) setState(() => _gone = true);
        },
        child: AnimatedSlide(
          offset: visible || reduce ? Offset.zero : const Offset(0, 8 / 874),
          duration: duration,
          curve: Curves.easeOut,
          child: TickerMode(
            enabled: !_gone,
            child: Offstage(offstage: _gone, child: visible ? widget.child : ExcludeSemantics(child: widget.child)),
          ),
        ),
      ),
    );
  }
}

/// The sleep timer's dimmed screen with its small question (iOS `StillReadingOverlay`): tapping anywhere carries on.
class _StillReading extends StatelessWidget {
  const _StillReading({super.key, required this.minutes, required this.onResume, required this.onTurnOff});
  final int minutes;
  final VoidCallback onResume;
  final VoidCallback onTurnOff;

  @override
  Widget build(BuildContext context) {
    Widget button(String title, VoidCallback onTap, {required bool prominent}) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          minimumSize: Size.zero,
          // `.borderedProminent` in the app's tint; `.bordered` a light fill on the dark glass.
          color: prominent ? context.palette.primary : _white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(100),
          onPressed: onTap,
          child: Text(title, style: IosType.subheadline.medium.copyWith(color: _white)),
        );
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onResume,
              child: ColoredBox(color: const Color(0xFF000000).withValues(alpha: 0.75)),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: ReaderGlass(
                radius: BorderRadius.circular(22),
                tint: 0.5,
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    Icon(CupertinoIcons.moon_zzz_fill, color: _white.withValues(alpha: 0.8), size: 24),
                    Text(context.l10n.readerSleepStillReading, style: IosType.headline.copyWith(color: _white)),
                    Text(
                      minutes == SleepTimerState.chapterEnd
                          ? context.l10n.readerSleepChapterEndMessage
                          : context.l10n.readerSleepRestartMessage(minutes),
                      textAlign: TextAlign.center,
                      style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.65)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                        button(context.l10n.readerSleepKeepReading, onResume, prominent: true),
                        button(context.l10n.readerSleepTurnOff, onTurnOff, prominent: false),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Loading (a white spinner), or a first chapter that failed (iOS: a triangle, the message and a bordered Close).
class _Status extends StatelessWidget {
  const _Status({required this.state, required this.onClose});
  final ReaderState state;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final error = state.error;
    if (error == null) return const Center(child: CupertinoActivityIndicator(color: _white, radius: 10));
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            const Icon(CupertinoIcons.exclamationmark_triangle, color: _white, size: 34),
            Text(describeError(error), textAlign: TextAlign.center, style: IosType.body.copyWith(color: _white)),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              minimumSize: Size.zero,
              color: _white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(100),
              onPressed: onClose,
              child: Text(context.l10n.commonClose, style: IosType.subheadline.medium.copyWith(color: _white)),
            ),
          ],
        ),
      ),
    );
  }
}
