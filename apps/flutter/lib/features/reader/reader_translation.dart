/// Translating comic and manga pages in the reader (docs/translation-engine.md, Manga and comics): the page in view
/// and a few ahead, covered and lettered, with an Original / Translated switch, "Blur until translated", and
/// Retranslate for a page or the chapter that reuses the recognised text.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../data/translation/manga_translation.dart';
import '../../data/translation/translation_engines.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../domain/translation/layout.dart';
import '../../l10n/l10n.dart';
import '../translation/translate_sheet.dart';
import '../translation/translation_ui.dart';
import 'page_loader.dart';
import 'reader_items.dart';
import 'reading_mode.dart';

enum ReaderTranslationStatus { idle, running, partial }

TranslationReadingMode translationModeFor(ReadingMode mode) => switch (mode) {
  ReadingMode.rightToLeft => TranslationReadingMode.manga,
  ReadingMode.leftToRight || ReadingMode.vertical => TranslationReadingMode.comic,
  _ => TranslationReadingMode.webtoon,
};

class ReaderTranslation extends ChangeNotifier {
  ReaderTranslation({required this.host});

  final MangaTranslationHost host;

  ReaderTranslationStatus status = ReaderTranslationStatus.idle;

  /// Translating pages as the reader moves (after the first "Translate this page").
  bool enabled = false;
  String from = 'auto';
  String to = 'en';
  String mode = 'online';
  TranslationException? error;

  /// The page (counted from 1 in its chapter) the translation stopped at, for "Translated up to page N"; null when
  /// it stopped before any page (the engine could not start).
  int? stoppedAt;

  /// The page (counted from 1 in its chapter) being translated, for "Translating page N…"; set before the engine
  /// starts, so the pill also covers loading a model.
  int? workingPage;

  /// A page with no text found, shown once.
  String? notice;
  int _run = 0;
  bool _disposed = false;
  final _done = <String>{};
  PageLoader? _loader;
  List<ReaderItem> _items = const [];
  int _position = 0;
  ReadingMode _readingMode = ReadingMode.rightToLeft;

  bool get running => status == ReaderTranslationStatus.running;
  bool get showingTranslation => _loader?.showTranslated ?? true;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Called as the reader moves: keeps the translation a few pages ahead of the reader.
  void pageShown({
    required PageLoader? loader,
    required List<ReaderItem> items,
    required int position,
    required ReadingMode readingMode,
  }) {
    _loader = loader;
    _items = items;
    _position = position;
    _readingMode = readingMode;
    if (!enabled || loader == null || running) return;
    final targets = _pagesFrom(position, host.ahead() + 1).where((p) => !_done.contains(loader.keyOf(p.page))).toList();
    if (targets.isNotEmpty) unawaited(_translate(targets, reuseResult: true));
  }

  List<PageItem> _pagesFrom(int position, int count) => [
    for (var i = position; i < _items.length && i < position + count + 8; i++)
      if (_items[i] case final PageItem p) p,
  ].take(count).toList();

  PageItem? get _current => _position >= 0 && _position < _items.length && _items[_position] is PageItem ? _items[_position] as PageItem : null;

  Future<void> openSheet(BuildContext context) async {
    final choice = await showTranslateSheet(context, title: context.l10n.translationTranslate, manga: true);
    if (choice == null) return;
    from = choice.source;
    to = choice.target;
    mode = choice.mode;
    enabled = true;
    _loader?.showTranslated = true;
    _done.clear();
    if (choice.chapter) {
      await translateChapter();
    } else {
      final page = _current;
      if (page != null) await _translate(_pagesFrom(_position, host.ahead() + 1), reuseResult: true);
    }
  }

  Future<void> translateChapter({bool retranslate = false}) async {
    final c = _current?.chapter;
    if (c == null) return;
    enabled = true;
    final pages = [
      for (final item in _items)
        if (item is PageItem && item.chapter == c) item,
    ];
    // From the page in view to the end, then what is before it.
    final here = pages.indexWhere((p) => p.index == _current!.index);
    await _translate([...pages.skip(here < 0 ? 0 : here), ...pages.take(here < 0 ? 0 : here)], reuseResult: !retranslate, reuseOcr: true);
  }

  Future<void> retranslatePage() async {
    final page = _current;
    if (page == null) return;
    _done.remove(_loader?.keyOf(page.page));
    await _translate([page], reuseResult: false, reuseOcr: true);
  }

  Future<void> retry() async {
    final page = _current;
    if (page == null) return;
    await _translate(_pagesFrom(_position, host.ahead() + 1), reuseResult: true);
  }

  Future<void> _translate(List<PageItem> pages, {required bool reuseResult, bool reuseOcr = true}) async {
    final loader = _loader;
    if (loader == null || pages.isEmpty) return;
    final run = ++_run;
    status = ReaderTranslationStatus.running;
    error = null;
    stoppedAt = null;
    notice = null;
    workingPage = pages.first.index + 1;
    loader.blurUntilTranslated = host.blur();
    _notify();
    TranslationEngine engine;
    try {
      engine = await host.engineFor(mode);
    } on TranslationException catch (e) {
      if (run != _run) return;
      error = e;
      stoppedAt = null;
      status = ReaderTranslationStatus.partial;
      _notify();
      return;
    }
    final readingMode = translationModeFor(_readingMode);
    for (final item in pages) {
      if (run != _run) return;
      final key = loader.keyOf(item.page);
      if (loader.hasTranslation(item.page) && reuseResult && _done.contains(key)) continue;
      if (workingPage != item.index + 1) {
        workingPage = item.index + 1;
        _notify();
      }
      loader.setTranslating(item.page, true);
      try {
        final loaded = loader.peek(item.page) ?? await loader.load(item.page);
        final outcome = await host.pages.translatePage(
          pageId: key,
          bytes: Uint8List.fromList(loaded.bytes),
          engine: engine,
          source: from,
          target: to,
          mode: readingMode,
          style: host.style(),
          minConfidence: host.minConfidence(),
          fastOcr: host.fastOcr(),
          reuseOcr: reuseOcr,
          reuseResult: reuseResult,
          isCancelled: () => run != _run,
        );
        if (run != _run) return;
        if (outcome.png != null) {
          loader.setTranslated(item.page, outcome.png);
          _done.add(key);
        } else if (outcome.noText) {
          _done.add(key);
          notice = item.index == _current?.index ? 'noText' : notice;
        } else if (outcome.error != null) {
          error = outcome.error;
          stoppedAt = item.index + 1;
          status = ReaderTranslationStatus.partial;
          _notify();
          return;
        }
      } on Object {
        if (run != _run) return;
        error = const TranslationException(TranslationErrorKind.other, 'The page could not be read');
        stoppedAt = item.index + 1;
        status = ReaderTranslationStatus.partial;
        _notify();
        return;
      } finally {
        loader.setTranslating(item.page, false);
      }
      _notify();
    }
    if (run == _run) {
      status = ReaderTranslationStatus.idle;
      _notify();
    }
  }

  void stop() {
    _run++;
    enabled = false;
    status = ReaderTranslationStatus.idle;
    _loader?.clearTranslations();
    _notify();
  }

  void setShowTranslated(bool value) {
    _loader?.showTranslated = value;
    _loader?.translationVersion.value++;
    _notify();
  }

  void setBlur(bool value) {
    host.setBlur(value);
    _loader?.blurUntilTranslated = value;
    _notify();
  }

  void dismissNotice() {
    notice = null;
    _notify();
  }

  /// The globe menu in the reader's top bar.
  /// The Translate button's menu once translating is on (iOS `translateMenuItems`), shared by the bottom bar and the
  /// Minimal button: Original or Translated, Retranslate, Blur until translated, the sheet, and Stop.
  List<YorinMenuEntry> menuEntries(BuildContext context, L10n l10n) => [
    YorinMenuAction(
      label: showingTranslation ? l10n.translationShowOriginalRow : l10n.translationShowTranslation,
      icon: CupertinoIcons.arrow_left_right,
      onTap: () => setShowTranslated(!showingTranslation),
    ),
    if (_current != null) YorinMenuAction(label: l10n.translationRetranslatePage, icon: CupertinoIcons.arrow_clockwise, onTap: retranslatePage),
    YorinMenuAction(
      label: l10n.translationRetranslateChapter,
      icon: CupertinoIcons.arrow_2_circlepath,
      onTap: () => translateChapter(retranslate: true),
    ),
    YorinMenuAction(
      label: l10n.translationMangaBlur,
      icon: CupertinoIcons.eye_slash,
      selected: _loader?.blurUntilTranslated ?? false,
      onTap: () => setBlur(!(_loader?.blurUntilTranslated ?? false)),
    ),
    YorinMenuAction(label: l10n.translationSettingsMenu, icon: CupertinoIcons.slider_horizontal_3, onTap: () => openSheet(context)),
    const YorinMenuDivider(),
    YorinMenuAction(label: l10n.translationStopTranslating, icon: CupertinoIcons.stop_circle, destructive: true, onTap: stop),
  ];

  @override
  void dispose() {
    _disposed = true;
    _run++;
    host.release();
    super.dispose();
  }
}

/// What the pill over the manga reader says (iOS `MangaTranslationBanner`): nothing, "Translating page N…", a
/// failure, or "No text found on this page".
sealed class ReaderTranslationPill {
  const ReaderTranslationPill();

  static ReaderTranslationPill? of(ReaderTranslation t) =>
      from(status: t.status, stoppedAt: t.stoppedAt, error: t.error, workingPage: t.workingPage, notice: t.notice);

  static ReaderTranslationPill? from({
    required ReaderTranslationStatus status,
    int? stoppedAt,
    TranslationException? error,
    int? workingPage,
    String? notice,
  }) {
    if (status == ReaderTranslationStatus.partial) {
      return ReaderTranslationFailedPill(upToPage: stoppedAt != null && stoppedAt > 1 ? stoppedAt - 1 : null, error: error);
    }
    if (status == ReaderTranslationStatus.running) return ReaderTranslationWorkingPill(workingPage);
    if (notice == 'noText') return const ReaderTranslationNoTextPill();
    return null;
  }
}

class ReaderTranslationWorkingPill extends ReaderTranslationPill {
  const ReaderTranslationWorkingPill(this.page);

  /// Counted from 1; null before the first page is known.
  final int? page;
}

class ReaderTranslationFailedPill extends ReaderTranslationPill {
  const ReaderTranslationFailedPill({required this.upToPage, required this.error});

  /// The last page translated before the failure, or null when none was ("Not translated").
  final int? upToPage;
  final TranslationException? error;
}

class ReaderTranslationNoTextPill extends ReaderTranslationPill {
  const ReaderTranslationNoTextPill();
}

/// The capsule over the reader while pages translate: a spinner and "Translating page N…", or "Translated up to page
/// N" (or "Not translated") with the reason, Retry and Stop; it fades in and out (iOS `MangaTranslationBanner`).
class ReaderTranslationBanner extends StatelessWidget {
  const ReaderTranslationBanner({super.key, required this.translation});

  final ReaderTranslation translation;

  static const _white = Color(0xFFFFFFFF);
  static const _text = TextStyle(color: _white, fontSize: 13, decoration: TextDecoration.none, fontWeight: FontWeight.w400);

  @override
  Widget build(BuildContext context) {
    final t = translation;
    final l10n = context.l10n;
    final pill = ReaderTranslationPill.of(t);
    final Widget child = switch (pill) {
      null => const SizedBox.shrink(key: ValueKey('none')),
      ReaderTranslationWorkingPill(:final page) => _capsule(
        key: const ValueKey('working'),
        children: [
          const CupertinoActivityIndicator(color: _white, radius: 8),
          Flexible(child: Text(page == null ? l10n.translationTranslating : l10n.translationTranslatingPage(page), style: _text)),
        ],
      ),
      ReaderTranslationFailedPill(:final upToPage, :final error) => _capsule(
        key: const ValueKey('failed'),
        children: [
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  upToPage == null ? l10n.translationNotTranslated : l10n.translationUpToPage(upToPage),
                  style: _text.copyWith(fontWeight: FontWeight.w600),
                ),
                if (error != null)
                  Text(
                    translationErrorText(l10n, error),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _text.copyWith(fontSize: 12, color: _white.withValues(alpha: 0.8)),
                  ),
              ],
            ),
          ),
          _button(l10n.commonRetry, t.retry, bold: true),
          _button(l10n.translationStop, t.stop),
        ],
      ),
      ReaderTranslationNoTextPill() => _capsule(
        key: const ValueKey('noText'),
        children: [
          Flexible(child: Text(l10n.translationNoTextFound, style: _text)),
          _button(l10n.commonOk, t.dismissNotice, bold: true),
        ],
      ),
    };
    return Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: child,
      ),
    );
  }

  static Widget _capsule({required Key key, required List<Widget> children}) => ConstrainedBox(
    key: key,
    constraints: const BoxConstraints(maxWidth: 440),
    child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const ShapeDecoration(color: Color(0xE6202024), shape: StadiumBorder()),
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: children),
    ),
  );

  static Widget _button(String title, VoidCallback onTap, {bool bold = false}) => CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(32, 32),
    onPressed: onTap,
    child: Text(title, style: _text.copyWith(fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
  );
}
