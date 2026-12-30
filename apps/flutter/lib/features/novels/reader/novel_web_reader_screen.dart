/// The web reader screen (iOS `NovelWebReaderView`): the shared web reader fills the screen, native chrome (title and
/// Aa on top, chapter slider and prev/next below) shows with a tap in the middle. While reading only a thin progress
/// line shows.
library;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../data/db/providers.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../habits/reading_lock.dart' show ReadingLockGate;
import '../../reader/reader_platform.dart';
import '../books/book_import.dart';
import '../browse/novel_hub.dart';
import '../details/novel_downloads.dart';
import '../details/novel_pace.dart';
import '../library/novel_components.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_annotations.dart';
import 'novel_reader_bars.dart';
import 'novel_reader_chrome.dart';
import 'novel_reader_content.dart';
import 'novel_reader_host.dart';
import 'novel_reader_model.dart';
import 'novel_volume_keys.dart';
import 'novel_reader_quick_settings.dart';
import 'novel_reader_settings.dart';
import 'novel_reader_settings_sheet.dart';
import 'novel_reader_sheets.dart';
import '../../translation/translation_service.dart' show novelTranslationHostProvider;
import 'novel_reader_translation.dart';
import 'novel_reader_storage.dart';
import 'novel_speaker.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

class NovelWebReaderScreen extends ConsumerStatefulWidget {
  const NovelWebReaderScreen({
    super.key,
    required this.novelId,
    required this.chapterId,
    this.args = const NovelReaderArgs(),
  });
  final int novelId;
  final int chapterId;
  final NovelReaderArgs args;

  @override
  ConsumerState<NovelWebReaderScreen> createState() => _NovelWebReaderScreenState();
}

class _NovelWebReaderScreenState extends ConsumerState<NovelWebReaderScreen> {
  NovelReaderModel? _model;
  bool _started = false;
  bool _reduceMotion = false;
  bool _sheetShown = false;
  bool _searchShown = false;
  bool _linkAsked = false;
  int _lastTick = -1;
  Timer? _hide;
  bool? _immersive;

  /// The largest top inset seen, so the status bar showing with the menu does not move the text.
  double _stableTop = 0;
  Color? _background;

  /// The quick settings are open, on this tab.
  bool _quickOpen = false;
  NovelQuickTab _quickTab = NovelQuickTab.reading;
  bool _lastChrome = false;

  /// The chapter's page on its site, for "Open in web view"; null for a book file.
  Uri? _webUrl;
  int? _webUrlChapter;

  /// The chosen voice's name for the read-aloud panel; empty for the system voice.
  String _voiceName = '';
  String? _voiceFor;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final downloads = await ref.read(novelDownloadsProvider.future);
    if (!mounted) return;
    final store = ref.read(settingsStoreProvider).value;
    final platform = ref.read(readerPlatformProvider);
    final deps = NovelReaderDeps(
      novels: ref.read(novelRepositoryProvider),
      annotations: ref.read(novelAnnotationStoreProvider),
      storage: ref.read(novelReaderStorageProvider),
      loader: NovelContentLoader(hub: ref.read(novelHubProvider), downloads: downloads),
      host: ref.read(novelReaderHostProvider),
      platform: ref.read(novelPlatformProvider),
      pace: ref.read(novelPaceProvider),
      hub: ref.read(novelHubProvider),
      engine: ref.read(novelSpeechEngineProvider),
      incognito: store?.get(SettingKeys.incognitoMode) ?? false,
      keepScreenOn: platform.setKeepScreenOn,
      reduceMotion: () => _reduceMotion,
      restoreBook: (novel) => ref.read(bookImportProvider).restore(novel),
      translation: ref.read(novelTranslationHostProvider),
    );
    final model = NovelReaderModel(novelId: widget.novelId, chapterId: widget.chapterId, deps: deps, args: widget.args);
    model.addListener(_modelChanged);
    setState(() => _model = model);
    if (Platform.isAndroid) HardwareKeyboard.instance.addHandler(_volumeKey);
  }

  /// Android "Turn pages with volume keys": on while the setting is, with no bar open.
  bool _volumeKey(KeyEvent event) {
    final model = _model;
    if (model == null || !_started) return false;
    return NovelVolumeKeys.handle(
      event,
      enabled: model.settings.volumeKeys && !model.chromeVisible,
      turn: model.pageTurn,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    final model = _model;
    if (model != null && _started) {
      model.appearanceChanged(systemDark: context.isDark);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) HardwareKeyboard.instance.removeHandler(_volumeKey);
    _hide?.cancel();
    final model = _model;
    model?.removeListener(_modelChanged);
    model?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// The app's own light or dark (Settings › Appearance included), as iOS's `colorScheme`: "Follow system light/dark"
  /// follows it, not only the device's setting.
  bool get _systemDark => context.isDark;

  void _modelChanged() {
    final model = _model;
    if (model == null || !mounted) return;
    // Sheets and dialogs the model asks for.
    if (model.sheet != null && !_sheetShown) {
      _sheetShown = true;
      showNovelReaderSheet(context, model).whenComplete(() => _sheetShown = false);
    }
    if (model.searchOpen && !_searchShown) {
      _searchShown = true;
      showNovelSearchSheet(context, model).whenComplete(() => _searchShown = false);
    }
    if (model.pendingLink != null && !_linkAsked) {
      _linkAsked = true;
      _askLink(model);
    }
    // A tap on the page while the quick settings are open closes them and keeps the bars.
    if (model.chromeVisible != _lastChrome) {
      _lastChrome = model.chromeVisible;
      if (_quickOpen) {
        setState(() => _quickOpen = false);
        model.chromeVisible = true;
        _lastChrome = true;
      }
    }
    // The bars give way to the page again a few seconds after the last touch.
    if (model.chromeVisible && model.chromeTick != _lastTick) {
      _lastTick = model.chromeTick;
      _restartHide(model);
    }
    _chapterChanged(model);
    _voiceChanged(model);
    final immersive = !model.chromeVisible;
    if (_immersive != immersive) {
      _immersive = immersive;
      SystemChrome.setEnabledSystemUIMode(immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    }
  }

  void _restartHide(NovelReaderModel model) {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted &&
          !_sheetShown &&
          !_searchShown &&
          !_quickOpen &&
          !_settingsShown &&
          !model.searchOpen &&
          !model.finishedBook &&
          model.sheet == null) {
        model.hideChrome();
      }
    });
  }

  bool _settingsShown = false;

  /// "Open in web view" needs the chapter's page on its site, looked up when the chapter changes.
  void _chapterChanged(NovelReaderModel model) {
    final novel = model.novel;
    final chapter = model.chapter;
    if (chapter?.id == _webUrlChapter) return;
    _webUrlChapter = chapter?.id;
    _webUrl = null;
    if (novel == null || chapter == null) return;
    final id = chapter.id;
    ref.read(novelHubProvider).chapterPageUrl(novel, chapter).then((url) {
      if (mounted && _webUrlChapter == id) setState(() => _webUrl = url);
    }, onError: (_) {});
  }

  void _voiceChanged(NovelReaderModel model) {
    final voice = model.settings.ttsVoice;
    if (voice == _voiceFor) return;
    _voiceFor = voice;
    if (voice.isEmpty) {
      _voiceName = '';
      return;
    }
    model.speaker.voices().then((voices) {
      if (!mounted || _voiceFor != voice) return;
      setState(() => _voiceName = voices.where((v) => v.id == voice).map((v) => v.name).firstOrNull ?? '');
    }, onError: (_) {});
  }

  Future<void> _openWebView(NovelReaderModel model) async {
    final url = _webUrl;
    if (url == null) return;
    await openNovelWebPage(ref, url);
    if (mounted) model.retry();
  }

  Future<void> _openSettings(NovelReaderModel model) async {
    _settingsShown = true;
    await showNovelReaderSettings(context, model, systemDark: _systemDark);
    _settingsShown = false;
    if (mounted) model.chromeTick++;
  }

  void _setQuick(bool open, [NovelQuickTab? tab]) => setState(() {
    _quickOpen = open;
    if (tab != null) _quickTab = tab;
  });

  Future<void> _askLink(NovelReaderModel model) async {
    final url = model.pendingLink;
    if (url == null) {
      _linkAsked = false;
      return;
    }
    final open = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        // iOS names Safari; other systems open their own browser.
        title: Text(Platform.isIOS ? c.l10n.novelsReaderOpenLinkSafari : c.l10n.novelsReaderOpenLinkBrowser),
        message: Text(url.toString()),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(Platform.isIOS ? c.l10n.novelsReaderOpenInSafari : c.l10n.novelsReaderOpenInBrowser),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(c).pop(false),
          child: Text(c.l10n.commonCancel),
        ),
      ),
    );
    if (open == true) await model.deps.host.openLink(url);
    model.pendingLink = null;
    _linkAsked = false;
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  /// "Speed and voice": a pull-down menu from the "1×" label with two pickers, Speed and Voice, each checking the
  /// current value.
  Future<void> _speedVoice(NovelReaderModel model, BuildContext anchor) async {
    final voices = await model.speaker.voices();
    if (!mounted || !anchor.mounted) return;
    Object? choice;
    final rate = model.settings.ttsRate;
    final voice = model.settings.ttsVoice;
    final l10n = anchor.l10n;
    await showYorinMenu(anchor, [
      YorinSubmenu(
        label: l10n.novelsReaderSpeed,
        trailing: NovelReaderMenus.rateLabel(rate),
        entries: [
          for (final r in NovelReaderMenus.rates)
            YorinMenuAction(label: NovelReaderMenus.rateLabel(r), selected: r == rate, onTap: () => choice = r),
        ],
      ),
      YorinSubmenu(
        label: l10n.novelsReaderVoice,
        trailing: voice.isEmpty
            ? l10n.novelsReaderSystemDefault
            : voices.where((v) => v.id == voice).map((v) => '${v.name} (${v.language})').firstOrNull,
        entries: [
          YorinMenuAction(label: l10n.novelsReaderSystemDefault, selected: voice.isEmpty, onTap: () => choice = ''),
          for (final v in voices)
            YorinMenuAction(label: '${v.name} (${v.language})', selected: v.id == voice, onTap: () => choice = v.id),
        ],
      ),
    ]);
    final picked = choice;
    if (picked is double) {
      model.settings = model.settings.set('ttsRate', picked);
    } else if (picked is String) {
      model.settings = model.settings.set('ttsVoice', picked);
    } else {
      return;
    }
    model.settingsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    if (model == null) {
      return CupertinoPageScaffold(
        backgroundColor: context.palette.background,
        child: const Center(child: CupertinoActivityIndicator()),
      );
    }
    if (!_started) {
      _started = true;
      final dark = _systemDark;
      final palette = NovelReaderPalette(model.settings, systemDark: dark);
      model.bridge.load(background: palette.background);
      model.start(systemDark: dark);
    }
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final palette = NovelReaderPalette(model.settings, systemDark: _systemDark);
        if (_background != palette.background) {
          _background = palette.background;
          model.bridge.setBackground(palette.background);
        }
        // iOS: the reading lock covers novels too (`.readingLock(chapter: model.chapter?.id)`).
        return ReadingLockGate(
          chapter: model.chapter?.id,
          onClose: _back,
          child: CupertinoPageScaffold(
            backgroundColor: palette.background,
            child: MediaQuery.removeViewPadding(
              context: context,
              removeTop: false,
              child: _body(context, model, palette),
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, NovelReaderModel model, NovelReaderPalette palette) {
    final settings = model.settings;
    final paged = settings.paged;
    final ok = !model.loading && model.failure == null;
    final muted = palette.text.withValues(alpha: 0.65);
    final status = paged && settings.showFooter ? null : model.overlayStatus;
    // In the scroll modes the text fades out under the status lines instead of being cut off by a hard edge.
    Widget fade({required bool top}) => IgnorePointer(
      child: ExcludeSemantics(
        child: Container(
          height: 30,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: top ? Alignment.topCenter : Alignment.bottomCenter,
              end: top ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [palette.background, palette.background.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
    // The bars draw over the page: the status bar that comes with them must not push the text down, so the top inset
    // is the largest seen (it shrinks to nothing while the status bar is hidden), and the title line keeps its space.
    final top = MediaQuery.paddingOf(context).top;
    if (top > _stableTop) _stableTop = top;
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(top: _stableTop),
          child: Column(
            children: [
              if (settings.header && ok && !(paged && settings.showHeader))
                Visibility(
                  visible: !model.chromeVisible,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ExcludeSemantics(
                        child: Text(
                          model.chapter?.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.caption.copyWith(color: muted),
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: ok ? 1 : 0,
                      child: ExcludeSemantics(
                        excluding: model.failure != null,
                        child: WebViewWidget(controller: model.bridge.controller),
                      ),
                    ),
                    if (!paged && ok) ...[
                      Positioned(top: 0, left: 0, right: 0, child: fade(top: true)),
                      Positioned(bottom: 0, left: 0, right: 0, child: fade(top: false)),
                    ],
                  ],
                ),
              ),
              // iOS `statusLine`: the percent or time left, the clock and the battery, 12 apart.
              if ((status != null || settings.clock || settings.battery) && ok)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 10),
                  child: Row(
                    children: [
                      Text(status ?? '', style: IosType.caption.tabular.copyWith(color: muted)),
                      const Spacer(),
                      if (settings.clock) Text(_clock(), style: IosType.caption.tabular.copyWith(color: muted)),
                      if (settings.battery) ...[
                        if (settings.clock) const SizedBox(width: 12),
                        NovelBatteryLabel(host: model.deps.host, color: muted),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (settings.dim > 0)
          IgnorePointer(
            child: ColoredBox(color: const Color(0xFF000000).withValues(alpha: settings.dim / 100)),
          ),
        _overlay(context, model, palette),
        if (model.finishedBook && model.isBook) ...[
          const ColoredBox(color: Color(0x59000000)),
          NovelEndOfBookCard(
            model: model,
            palette: palette,
            onRate: model.deps.platform.canTrack && model.novel != null
                ? () => model.deps.platform.openTracking(context, model.novel!)
                : null,
            onBack: _back,
          ),
        ],
        _chrome(context, model, palette),
      ],
    );
  }

  /// The bars over the page: the glass top bar and bottom card when it is tapped; while the book is read aloud, the
  /// read-aloud panel instead; the quick settings over everything.
  Widget _chrome(BuildContext context, NovelReaderModel model, NovelReaderPalette palette) {
    final speaking = model.speaker.active;
    final quick = _quickOpen;
    final showBars = model.chromeVisible && !speaking && !quick;
    final duration = _reduceMotion ? Duration.zero : const Duration(milliseconds: 200);
    Widget slide(Widget? child, {required bool top}) => AnimatedSwitcher(
      duration: duration,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: Offset(0, top ? -0.4 : 0.4), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
    final Widget? topBar = showBars
        ? NovelReaderTopBar(
            key: const ValueKey('bars'),
            model: model,
            webUrl: _webUrl,
            onBack: _back,
            onWebView: () => _openWebView(model),
            onDetails: _back,
          )
        : speaking && !quick
        ? NovelReadAloudTopPill(key: const ValueKey('pill'), model: model, onBack: _back)
        : null;
    final Widget? bottom = quick
        ? NovelReaderQuickSettings(
            key: const ValueKey('quick'),
            model: model,
            tab: _quickTab,
            onTab: (tab) => setState(() => _quickTab = tab),
            onAll: () {
              _setQuick(false);
              _openSettings(model);
            },
            onClose: () => _setQuick(false),
          )
        : speaking
        ? Builder(
            key: const ValueKey('aloud'),
            builder: (anchor) => NovelReadAloudPanel(
              model: model,
              voiceName: _voiceName,
              onSpeedVoice: () => _speedVoice(model, anchor),
            ),
          )
        : showBars
        ? NovelReaderBottomBar(
            key: const ValueKey('bars'),
            model: model,
            onQuick: (tab) => _setQuick(true, tab),
            onSettings: () => _openSettings(model),
          )
        : null;
    return SafeArea(
      bottom: !quick,
      child: Padding(
        padding: EdgeInsets.only(top: 4, bottom: quick ? 0 : 20),
        child: Column(
          spacing: 8,
          children: [
            slide(topBar, top: true),
            if (model.toast != null) NovelReaderToast(text: model.toast!, palette: palette),
            if (model.translation case final t?) NovelTranslationBanner(translation: t),
            const Spacer(),
            if (model.appendFailure != null && model.continuousActive && !quick)
              _appendRetry(context, model)
            else if (model.appending && model.continuousActive && !showBars && !speaking)
              _loadingNext(context),
            if (model.searchBarVisible && !quick) NovelFindBar(model: model, palette: palette),
            slide(bottom, top: false),
          ],
        ),
      ),
    );
  }

  /// "Loading the next chapter…" while the continuous scroll fetches it.
  Widget _loadingNext(BuildContext context) => Semantics(
    liveRegion: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(100),
      child: GlassBackdrop(
        solid: context.palette.background,
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: context.palette.background.withValues(alpha: 0.7),
          child: Text(
            context.l10n.novelsReaderLoadingNext,
            style: IosType.caption.semibold.copyWith(color: context.palette.onSurface),
          ),
        ),
      ),
    ),
  );

  /// The next chapter of the continuous scroll could not be loaded.
  Widget _appendRetry(BuildContext context, NovelReaderModel model) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: GlassBackdrop(
        solid: context.palette.background,
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          color: context.palette.background.withValues(alpha: 0.8),
          child: Row(
            spacing: 10,
            children: [
              Icon(CupertinoIcons.exclamationmark_triangle, size: 18, color: context.palette.onSurface),
              Expanded(
                child: Text(
                  model.appendFailure?.message ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.footnote.copyWith(color: context.palette.onSurface),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(44, 44),
                color: context.novelsAccent,
                borderRadius: BorderRadius.circular(100),
                onPressed: model.retryAppend,
                child: Text(
                  context.l10n.commonRetry,
                  style: IosType.body.semibold.copyWith(color: context.novelsOnAccent),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  String _clock() {
    final now = DateTime.now();
    final hour = MediaQuery.alwaysUse24HourFormatOf(context) ? now.hour : (now.hour % 12 == 0 ? 12 : now.hour % 12);
    final suffix = MediaQuery.alwaysUse24HourFormatOf(context) ? '' : (now.hour < 12 ? ' AM' : ' PM');
    return '$hour:${now.minute.toString().padLeft(2, '0')}$suffix';
  }

  Widget _overlay(BuildContext context, NovelReaderModel model, NovelReaderPalette palette) {
    if (model.loading) {
      return Semantics(
        label: context.l10n.novelsReaderLoadingChapter,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoActivityIndicator(color: palette.text),
              const SizedBox(height: 12),
              Text(
                context.l10n.novelsReaderLoadingChapterEllipsis,
                style: IosType.footnote.copyWith(color: palette.text.withValues(alpha: 0.7)),
              ),
            ],
          ),
        ),
      );
    }
    final failure = model.failure;
    if (failure == null) return const SizedBox.shrink();
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            NovelErrorView(
              failure: failure,
              title: context.l10n.novelsReaderOpenChapterFailed,
              retry: model.retry,
              openWebView: (url) => model.deps.host.openLink(url),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 20).plusBottomInset(context),
              minimumSize: const Size(44, 44),
              color: palette.text.withValues(alpha: 0.12),
              onPressed: _back,
              child: Text(context.l10n.novelsReaderBack, style: IosType.body.copyWith(color: palette.text)),
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `NovelBatteryLabel`: the battery level and a charging glyph (`battery.100.bolt`, else `battery.50`), read when it
/// appears and every minute after.
class NovelBatteryLabel extends StatefulWidget {
  const NovelBatteryLabel({super.key, required this.host, required this.color});
  final NovelReaderHost host;
  final Color color;

  @override
  State<NovelBatteryLabel> createState() => _NovelBatteryLabelState();
}

class _NovelBatteryLabelState extends State<NovelBatteryLabel> {
  double? _level;
  var _charging = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final level = await widget.host.batteryLevel();
    final charging = await widget.host.batteryCharging();
    if (!mounted) return;
    setState(() {
      _level = level;
      _charging = charging;
    });
  }

  @override
  Widget build(BuildContext context) {
    final level = _level;
    final percent = level == null || level < 0 ? null : (level * 100).round();
    return Semantics(
      label: percent == null ? context.l10n.novelsReaderBattery : context.l10n.novelsReaderBatteryPercent(percent),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SfSymbol(
            _charging ? 'battery.100.bolt' : 'battery.50',
            size: 12,
            color: widget.color,
            fallback: _charging ? CupertinoIcons.battery_charging : CupertinoIcons.battery_25,
          ),
          const SizedBox(width: 4),
          Text(percent == null ? '' : '$percent %', style: IosType.caption.tabular.copyWith(color: widget.color)),
        ],
      ),
    );
  }
}

/// The reader's menus (iOS `NovelReadAloudPanel.speedMenu`), pure for tests.
abstract final class NovelReaderMenus {
  static const rates = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  /// `String(format: "%g×", rate)`.
  static String rateLabel(double rate) => '${rate == rate.roundToDouble() ? rate.toInt() : rate}×';
}
