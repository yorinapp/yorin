/// The reader's state and the bridge protocol (iOS `NovelReaderModel` and `NovelReaderModel+Book`;
/// shared/novel-reader/README.md): it opens chapters in the web reader, saves the position, moves between chapters,
/// decides when a chapter counts as read, and keeps annotations, search and the whole-book scrubber.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/repositories/novel_repository.dart';
import '../../../domain/novels/epub.dart';
import '../../../domain/novels/novel_book_search.dart';
import '../../../domain/novels/novel_contents.dart';
import '../../../domain/novels/novel_continuous.dart';
import '../../../domain/novels/novel_reading.dart';
import '../../../domain/novels/novel_scrub.dart';
import '../browse/novel_hub.dart';
import '../details/novel_contents_rows.dart';
import '../details/novel_pace.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_annotations.dart';
import 'novel_reader_content.dart';
import 'novel_reader_host.dart';
import 'novel_reader_settings.dart';
import 'novel_reader_storage.dart';
import '../../../data/translation/book_translation.dart' show NovelTranslationHost;
import 'novel_reader_translation.dart';
import 'novel_reader_web.dart';
import 'novel_selection_menu.dart';
import 'novel_sleep_timer.dart';
import 'novel_speaker.dart';
import '../../../l10n/l10n.dart';

/// Everything the model reads or writes outside itself, gathered by the screen from the providers.
class NovelReaderDeps {
  const NovelReaderDeps({
    required this.novels,
    required this.annotations,
    required this.storage,
    required this.loader,
    required this.host,
    required this.platform,
    required this.pace,
    required this.hub,
    required this.engine,
    required this.incognito,
    required this.keepScreenOn,
    required this.reduceMotion,
    this.restoreBook,
    this.translation,
  });

  final NovelRepository novels;
  final NovelAnnotationStore annotations;
  final NovelReaderStorage storage;
  final NovelContentLoader loader;
  final NovelReaderHost host;
  final NovelPlatform platform;
  final NovelPace pace;
  final NovelHub hub;
  final NovelSpeechEngine engine;
  final bool incognito;
  final Future<void> Function(bool on) keepScreenOn;
  final bool Function() reduceMotion;

  /// Gets a book's file back from its catalog when it is gone (Project Gutenberg); true when it did.
  final Future<bool> Function(NovelRecord novel)? restoreBook;

  /// Translates the chapter on view; null leaves the reader without "Translate chapter".
  final NovelTranslationHost? translation;
}

/// Where the next `open` lands: a saved place, a position in the chapter, or a search match to step to.
class NovelReaderPending {
  Map<String, dynamic>? locator;
  double? progression;
  ({String query, int ordinal})? search;
}

/// How the page moves (iOS `NovelReadingMode`, the quick settings' "Mode"): one page at a time, a scroll within the
/// chapter, or an endless scroll that runs on into the next chapters.
enum NovelReadingMode {
  paged('book'),
  scroll('rectangle.portrait.arrowtriangle.2.outward'),
  continuous('square.stack');

  const NovelReadingMode(this.symbol);
  final String symbol;

  /// The mode's name and explanation in the device's language; widgets use [titleIn] and [explanationIn].
  String get title => titleIn(currentL10n());
  String get explanation => explanationIn(currentL10n());

  String titleIn(L10n l10n) => switch (this) {
        paged => l10n.novelsModePaged,
        scroll => l10n.novelsModeScroll,
        continuous => l10n.novelsModeContinuous,
      };

  String explanationIn(L10n l10n) => switch (this) {
        paged => l10n.novelsModePagedExplanation,
        scroll => l10n.novelsModeScrollExplanation,
        continuous => l10n.novelsModeContinuousExplanation,
      };
}

/// The tabs of the reader's sheet.
enum NovelReaderTab {
  contents,
  bookmarks,
  highlights;

  String title(L10n l10n) => switch (this) {
        contents => l10n.novelsReaderContents,
        bookmarks => l10n.novelsReaderBookmarks,
        highlights => l10n.novelsReaderHighlights,
      };
}

/// A chapter's matches for the search sheet.
class NovelSearchResults {
  NovelSearchResults(this.chapterId, this.name, this.hits);
  final int chapterId;
  final String name;
  final List<NovelSearchHit> hits;
}

class NovelReaderModel extends ChangeNotifier {
  /// The reader that was opened last: integration tests drive the page's messages (a tap in the middle) through it,
  /// because the web view eats synthetic device taps.
  @visibleForTesting
  static NovelReaderModel? debugCurrent;

  NovelReaderModel({required this.novelId, required this.chapterId, required this.deps, this.args = const NovelReaderArgs()}) {
    debugCurrent = this;
    bridge = NovelReaderBridge()..onMessage = _handle;
    final host = deps.translation;
    translation = host == null ? null : NovelReaderTranslation(host: host, bridge: bridge)
      ?..addListener(_changed);
    speaker = NovelSpeaker(deps.engine);
    speaker.onHighlight = (id) => bridge.send({'type': 'tts', 'action': 'highlight', 'id': id});
    speaker.onChapterFinished = _speechChapterFinished;
    speaker.addListener(_speakerChanged);
    sleepTimer = NovelSleepTimer()
      ..onFire = () {
        speaker.stop();
        _keepAwakeChanged();
        _changed();
      };
    sleepTimer.addListener(_changed);
    continuousOn = deps.storage.continuousOn;
    NovelSelectionMenu.attach(highlight: highlightSelection, readAloud: readAloudSelection);
    final override = deps.storage.override(novelId);
    settings = override ?? deps.storage.global();
    perTitle = override != null;
    profiles = deps.storage.profiles();
    speaker
      ..rate = settings.ttsRate
      ..voiceId = settings.ttsVoice;
  }

  final int novelId;
  final int chapterId;
  final NovelReaderDeps deps;
  final NovelReaderArgs args;
  late final NovelReaderBridge bridge;

  /// "Translate chapter" and its state; null when the build has no translation.
  late final NovelReaderTranslation? translation;
  late final NovelSpeaker speaker;

  /// The read-aloud sleep timer.
  late final NovelSleepTimer sleepTimer;

  NovelRecord? novel;
  List<NovelChapterRecord> chapters = [];
  int index = 0;
  bool loading = true;
  NovelLoadFailure? failure;
  bool finishedBook = false;
  bool _chromeVisible = false;
  double progression = 0;
  int page = 0;
  int pages = 0;
  int chapterWords = NovelReadingMath.fallbackChapterWords;
  late NovelReaderSettings settings;
  late bool perTitle;
  late List<NovelReaderProfile> profiles;
  bool autoRunning = false;
  int? minutesLeft;
  Uri? pendingLink;
  EpubBook? book;
  int chromeTick = 0;

  /// Continuous scroll (Reading mode "Continuous"): the next chapters are appended below the open one. This device's
  /// choice, on top of `settings.mode == scroll`.
  late bool continuousOn;

  /// The next chapter is being fetched for the scroll, or it could not be (Retry shows).
  bool appending = false;
  NovelLoadFailure? appendFailure;

  /// Continuous scroll: the chapters on the page in order, and the words of each, for the divider.
  List<int> loadedIds = [];
  final Map<int, int> loadedWords = {};
  int _appendToken = 0;
  bool _prepending = false;

  // Annotations, sheet, search and the whole-book words.
  List<NovelAnnotation> annotations = [];
  bool bookmarked = false;
  int? bookPage;
  int? bookPages;
  Map<int, int> words = {};
  NovelReaderTab? sheet;
  String? toast;
  bool searchOpen = false;
  bool searchBarVisible = false;
  String query = '';
  List<NovelSearchResults> results = [];
  int searchDone = 0;
  int searchTotal = 0;
  bool searching = false;
  int searchFailed = 0;
  int matchCount = 0;
  int matchAt = -1;

  final NovelReaderPending pending = NovelReaderPending();
  bool ready = false;
  bool startAtEnd = false;
  NovelChapterContent? content;
  bool _systemDark = false;
  bool _disposed = false;
  bool _started = false;
  DateTime? _lastSave;
  double _lastProgression = 0;
  String? _lastLocatorJson;
  int? _lastChapterId;
  ({int id, NovelChapterContent content})? _prefetched;
  int? _prefetching;
  int _loadToken = 0;
  int _searchToken = 0;
  int? _targetOrdinal;
  int? _speakFrom;
  Timer? _toastTimer;
  double? _battery;
  List<Map<String, String>> _faces = const [];
  NovelCustomFont? _customFont;

  /// The bars over the page: the reader hears of it (`chrome`), so its running header and footer step aside.
  bool get chromeVisible => _chromeVisible;
  set chromeVisible(bool value) {
    if (_chromeVisible == value) return;
    _chromeVisible = value;
    if (ready && !_disposed) bridge.send({'type': 'chrome', 'on': value});
  }

  NovelChapterRecord? get chapter => index >= 0 && index < chapters.length ? chapters[index] : null;
  NovelChapterRecord? get previousChapter => index > 0 ? chapters[index - 1] : null;
  NovelChapterRecord? get nextChapter => index + 1 < chapters.length ? chapters[index + 1] : null;
  bool get isBook => book != null;

  /// What the reader decides `dropCap`, `align` and `smartQuotes` `auto` by: `book` for EPUBs, `web` otherwise.
  String get kind => isBook ? 'book' : 'web';

  double get wordsPerMinute => deps.pace.wordsPerMinute;

  String? get site => novel == null ? null : deps.hub.effectiveSite(novel!.sourceId, known: [novel!.url]);

  /// "Ch. 48", or the chapter's own name when it has no number.
  String label(NovelChapterRecord? c) {
    if (c == null) return '';
    final isFile = novel != null && deps.platform.fileFormat(novel!) != null;
    if (c.number < 0 || isFile) return c.name;
    return currentL10n().novelsReaderChapterShort(NovelContentsRows.numberText(c.number));
  }

  /// The reading status the settings ask for: `percent`, `page` (x of y) or `timeLeft`; null when it is `none`.
  String? get overlayStatus => switch (settings.status) {
        'percent' => _percentStatus,
        'page' => pages > 0 ? currentL10n().novelsReaderPageOf(page + 1, pages) : null,
        'timeLeft' => minutesLeft == null
            ? null
            : (minutesLeft! < 1 ? currentL10n().novelsReaderUnderOneMinLeft : currentL10n().novelsReaderMinLeft(minutesLeft!)),
        _ => null,
      };

  /// "Ch. 13 · 2%": the chapter and how far in it.
  String get _percentStatus {
    final percent = '${(progression * 100).round()}%';
    final name = label(chapter);
    return name.isEmpty ? percent : '$name · $percent';
  }

  String get statusLine => NovelReadingMath.chapterStatus(
        progression: progression,
        chapterWords: chapterWords,
        wordsPerMinute: wordsPerMinute,
      );

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void hideChrome() {
    chromeVisible = false;
    _changed();
  }

  void openSheet(NovelReaderTab tab) {
    sheet = tab;
    _changed();
  }

  void closeSheet() {
    sheet = null;
    _changed();
  }

  void openSearch() {
    searchOpen = true;
    _changed();
  }

  /// The sheet's Done: the find bar stays when a search is on.
  void closeSearchSheet() {
    searchOpen = false;
    searchBarVisible = NovelBookSearch.isValid(query);
    _changed();
  }

  // MARK: Lifecycle

  Future<void> start({required bool systemDark}) async {
    if (_started) return;
    _started = true;
    _systemDark = systemDark;
    final repo = deps.novels;
    novel = repo.byId(novelId);
    chapters = repo.chaptersOf(novelId);
    final record = novel;
    var wantedUrl = '';
    if (record != null && _isFileBook(record)) {
      book = await deps.host.epub(record);
      if (book == null) {
        // The file is gone: a Project Gutenberg book is fetched again from its catalog, as adding it was.
        wantedUrl = chapters.where((c) => c.id == chapterId).firstOrNull?.url ?? '';
        final restore = deps.restoreBook;
        if (restore != null && await restore(record)) {
          if (_disposed) return;
          novel = repo.byId(novelId);
          chapters = repo.chaptersOf(novelId);
          book = novel == null ? null : await deps.host.epub(novel!);
        }
      }
    }
    if (_disposed) return;
    index = chapters.indexWhere((c) => c.id == chapterId);
    if (index < 0 && wantedUrl.isNotEmpty) index = chapters.indexWhere((c) => c.url == wantedUrl);
    if (index < 0) index = 0;
    if (chapter == null) {
      loading = false;
      failure = NovelLoadFailure(currentL10n().novelsReaderChapterMissing);
      _changed();
      return;
    }
    sheet = switch (args.sheet) {
      NovelReaderSheetTab.bookmarks => NovelReaderTab.bookmarks,
      NovelReaderSheetTab.highlights => NovelReaderTab.highlights,
      null => null,
    };
    _customFont = await deps.host.customFont();
    await _refreshFaces();
    _loadBattery();
    _keepAwakeChanged();
    _loadCurrent();
    _loadBookData();
  }

  /// A whole book on this device (or one that came from a file or a catalog), whatever its url: its chapters are
  /// read from the file, never from a plugin.
  bool _isFileBook(NovelRecord record) => deps.hub.isFileBook(record, firstChapterUrl: chapters.firstOrNull?.url);

  /// Called once the screen is gone: saves the position and lets the device go back to normal.
  void stop() {
    if (_disposed) return;
    _loadToken++;
    _searchToken++;
    _appendToken++;
    sleepTimer.set(null);
    speaker.stop();
    deps.keepScreenOn(false);
    _saveNow();
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    _toastTimer?.cancel();
    speaker.removeListener(_speakerChanged);
    speaker.dispose();
    sleepTimer.removeListener(_changed);
    sleepTimer.dispose();
    translation?.removeListener(_changed);
    translation?.dispose();
    NovelSelectionMenu.detach(highlightSelection);
    bridge.dispose();
    super.dispose();
  }

  void _speakerChanged() {
    _keepAwakeChanged();
    _changed();
  }

  void _keepAwakeChanged() => deps.keepScreenOn(settings.keepAwake || speaker.active);

  void keepAwakeChanged() => _keepAwakeChanged();

  void appearanceChanged({required bool systemDark}) {
    _systemDark = systemDark;
    sendSettings();
  }

  void retry() => _loadCurrent();

  Future<void> _loadBattery() async {
    if (!settings.battery) return;
    _battery = await deps.host.batteryLevel();
    sendSettings();
  }

  Future<void> _refreshFaces() async {
    _faces = await NovelReaderAssets.bundledFaces(settings.font);
    if (settings.font == 'custom' && _customFont != null) {
      _faces = [
        ..._faces,
        {'family': _customFont!.family, 'url': _customFont!.dataUrl, 'weight': '400'},
      ];
    }
  }

  /// A font was imported or removed in the settings sheet.
  Future<void> customFontChanged(NovelCustomFont? font) async {
    _customFont = font;
    if (font != null) {
      settings = settings.applying({'font': 'custom', 'customFontName': font.family});
    } else if (settings.font == 'custom') {
      settings = settings.applying({'font': 'newsreader'});
    }
    await settingsChanged();
  }

  NovelCustomFont? get customFont => _customFont;

  // MARK: Chapters

  void _loadCurrent() {
    final record = novel;
    final target = chapter;
    if (record == null || target == null) return;
    final token = ++_loadToken;
    _appendToken++;
    loading = true;
    failure = null;
    content = null;
    progression = target.read ? 0 : target.progress;
    _changed();
    () async {
      try {
        final cached = _prefetched;
        final loaded = cached != null && cached.id == target.id
            ? cached.content
            : await deps.loader.load(
                novel: record,
                chapter: target,
                book: book,
                isFileBook: _isFileBook(record),
              );
        if (token != _loadToken || _disposed) return;
        content = loaded;
        chapterWords = loaded.words;
        if (target.id case final id?) loadedWords[id] = loaded.words;
        deps.pace.recordChapter(novelId, loaded.words);
        loading = false;
        _changed();
        _openIfReady();
      } catch (error) {
        if (token != _loadToken || _disposed) return;
        loading = false;
        failure = NovelLoadFailure.from(error, site: site);
        _changed();
      }
    }();
  }

  /// The page finished loading and sent `ready`, or the chapter arrived: whichever comes last opens it.
  void _openIfReady() {
    final loaded = content;
    final target = chapter;
    final id = target?.id;
    if (!ready || loaded == null || target == null || id == null) return;
    final opening = NovelChapterOpening.of(
      name: target.name,
      number: target.number >= 0 ? target.number : null,
      isBook: isBook,
    );
    final message = <String, Object?>{
      'type': 'open',
      'html': loaded.html,
      'baseUrl': loaded.baseUrl,
      'chapter': id,
      'title': opening.title,
      'settings': _bridgeSettings(),
      if (opening.kicker.isNotEmpty) 'kicker': opening.kicker,
      if (novel?.title != null) 'book': novel!.title,
      'next': continuousActive ? null : _nextCard(),
    };
    final w = _chapterWordsPayload();
    message['chapters'] = w.words;
    message['chapterIndex'] = index;
    message['chaptersEstimated'] = w.estimated;
    if (loaded.css != null && loaded.css!.isNotEmpty) message['css'] = loaded.css;
    final locator = pending.locator;
    if (locator != null) {
      message['locator'] = locator;
    } else if (!startAtEnd && pending.progression == null && !target.read && target.locator != null) {
      try {
        final saved = jsonDecode(target.locator!);
        if (saved is Map<String, dynamic>) message['locator'] = saved;
      } catch (_) {}
    }
    _lastSave = DateTime.now();
    _lastProgression = target.read ? 0 : target.progress;
    bridge.send(message);
    loadedIds = [id];
    translation?.chapterOpened();
    _appendToken++;
    appending = false;
    appendFailure = null;
    if (NovelSelectionMenu.available) bridge.send({'type': 'hostSelection', 'on': true});
    bridge.send({'type': 'continuous', 'on': continuousActive});
    bridge.send({'type': 'chrome', 'on': chromeVisible});
    appendNextIfNeeded();
    prependPreviousIfNeeded();
    if (speaker.active) _requestSentences(0);
    final jump = startAtEnd ? 1.0 : pending.progression;
    if (jump != null) {
      // The reader lays the chapter out when it opens; a moment later the position can be asked for.
      Future<void>.delayed(const Duration(milliseconds: 250), () => bridge.send({'type': 'goto', 'progression': jump}));
    }
    startAtEnd = false;
    pending.locator = null;
    pending.progression = null;
    sendAnnotations();
    _openedChapter();
  }

  void open(int newIndex, {bool atEnd = false, Map<String, dynamic>? locator, double? progression}) {
    if (newIndex < 0 || newIndex >= chapters.length) return;
    _saveNow();
    speaker.chapterChanged();
    index = newIndex;
    startAtEnd = atEnd;
    pending.locator = locator;
    pending.progression = progression;
    this.progression = progression ?? 0;
    page = 0;
    pages = 0;
    _loadCurrent();
  }

  void openNext() => open(index + 1);
  void openPrevious() => open(index - 1, atEnd: true);

  /// A chapter by its zip path, for links inside an EPUB.
  bool openChapterByHref(String href) {
    final hash = href.indexOf('#');
    final path = hash < 0 ? href : href.substring(0, hash);
    final target = chapters.indexWhere((c) => c.url == path);
    if (target < 0) return false;
    open(target);
    return true;
  }

  void seek(double value) => bridge.send({'type': 'goto', 'progression': value.clamp(0.0, 1.0)});

  // MARK: Settings

  Map<String, Object?> _bridgeSettings() {
    final out = novelBridgeSettings(
        settings,
        systemDark: _systemDark,
        reduceMotion: deps.reduceMotion(),
        wpm: deps.storage.wpm,
        kind: kind,
        autoScroll: autoRunning ? settings.autoScroll : 0,
        batteryLevel: settings.battery ? _battery : null,
        fontFaces: _faces,
        customFamily: settings.font == 'custom' ? _customFont?.family : null,
      );
    if (settings.mode == 'scroll') {
      // The scroll modes show the status line natively (chapter and percent, clock, battery), not in the page.
      out['showHeader'] = false;
      out['showFooter'] = false;
    }
    return out;
  }

  void sendSettings() {
    if (!ready) return;
    bridge.send({'type': 'settings', 'settings': _bridgeSettings()});
  }

  /// The sheet changed [settings], [perTitle] or [profiles]: save them and tell the reader.
  Future<void> settingsChanged() async {
    deps.storage.save(settings, novelId: novelId, perTitle: perTitle);
    if (!perTitle) deps.storage.clearOverride(novelId);
    if (autoRunning && settings.autoScroll == 0) autoRunning = false;
    final voiceChanged = speaker.rate != settings.ttsRate || speaker.voiceId != settings.ttsVoice;
    speaker
      ..rate = settings.ttsRate
      ..voiceId = settings.ttsVoice;
    if (voiceChanged) speaker.restartFromCurrent();
    _keepAwakeChanged();
    await _refreshFaces();
    if (settings.battery && _battery == null) _loadBattery();
    sendSettings();
    _changed();
  }

  void profilesChanged() => deps.storage.saveProfiles(profiles);

  /// Auto-scroll (or the page turn every `autoPageSeconds`) on or off; on starts at speed 3 when the speed is 0.
  void toggleAuto() {
    if (autoRunning) {
      autoRunning = false;
    } else {
      settings = settings.set('autoScroll', NovelAutoScroll.startStep(settings.autoScroll));
      autoRunning = true;
      deps.storage.save(settings, novelId: novelId, perTitle: perTitle);
    }
    sendSettings();
    _changed();
  }

  // MARK: Bridge

  void _handle(Map<String, dynamic> message) {
    if (_disposed) return;
    switch (message['type']) {
      case 'ready':
        ready = true;
        _openIfReady();
      case 'position':
        _position(message);
      case 'chapterEnd':
        _finishChapter();
      case 'ttsSentences':
        _speechSentences(message);
      case 'nearEnd':
        appendNextIfNeeded();
      case 'chapterActive':
        if ((message['chapter'] as num?)?.toInt() case final id?) activeChapterChanged(id);
      case 'chapterStart':
        if (previousChapter != null) openPrevious();
      case 'tapCentre':
        chromeVisible = !chromeVisible;
        chromeTick++;
        _changed();
      case 'annotate':
        _annotate(message);
      case 'bookmark':
        _bookmark(message);
      case 'searchResult':
        _searchResult(message);
      case 'readAloudHere':
        _readAloudHere(message);
      case 'linkTapped':
        _link(message);
    }
  }

  /// A page turn from outside the page (the volume keys): the page's own next and previous.
  void pageTurn({required bool forward}) => bridge.send({'type': forward ? 'next' : 'prev'});

  void _position(Map<String, dynamic> message) {
    final locator = message['locator'];
    if (locator is! Map<String, dynamic>) return;
    final progress = (locator['progression'] as num?)?.toDouble();
    if (progress == null || (locator['chapter'] as num?)?.toInt() != chapter?.id) return;
    progression = progress.clamp(0.0, 1.0);
    page = (message['page'] as num?)?.toInt() ?? 0;
    pages = (message['pages'] as num?)?.toInt() ?? 0;
    minutesLeft = (message['minutesLeft'] as num?)?.round();
    bookmarked = message['bookmarked'] == true;
    bookPage = (message['bookPage'] as num?)?.toInt();
    bookPages = (message['bookPages'] as num?)?.toInt();
    final measured = (message['wpm'] as num?)?.round();
    if (measured != null && measured >= 50 && measured <= 1500) deps.storage.wpm = measured;
    final atEnd = (pages > 0 && page >= pages - 1 && progression > 0.9) || progression >= 0.985;
    // While the page shows a translation, its text offsets are not the book's: the place is kept by progression.
    _save(locator: translation?.replacesText ?? false ? null : locator, markRead: atEnd);
    if (continuousActive) {
      if (nextChapter == null && progression >= 0.985 && !finishedBook) _finishChapter();
    } else if (progression > 0.6) {
      _prefetchNext();
    }
    _changed();
  }

  void _finishChapter() {
    _save(locator: null, markRead: true, forceProgress: 1);
    if (nextChapter != null) {
      openNext();
    } else {
      reachedEnd();
    }
  }

  void _link(Map<String, dynamic> message) {
    final href = message['href'];
    final url = href is String ? Uri.tryParse(href) : null;
    if (url == null) return;
    if (message['external'] == true) {
      if (const ['http', 'https', 'mailto'].contains(url.scheme.toLowerCase())) {
        pendingLink = url;
        _changed();
      }
    } else {
      final parsed = NovelContentLoader.parseBookUrl(href as String);
      if (parsed != null && parsed.$1 == novelId) openChapterByHref(parsed.$2);
    }
  }

  // MARK: Saving

  void _save({required Map<String, dynamic>? locator, required bool markRead, double? forceProgress}) {
    final target = chapter;
    final id = target?.id;
    if (id == null) return;
    final now = DateTime.now();
    final elapsed = _lastSave == null ? 0 : now.difference(_lastSave!).inMilliseconds.clamp(0, 30000);
    _lastSave = now;
    final delta = progression - _lastProgression;
    if (delta > 0 && delta < 0.2) deps.pace.recordReading(delta * chapterWords, elapsed);
    _lastProgression = progression;
    if (locator != null) _lastLocatorJson = jsonEncode(locator);
    _lastChapterId = id;
    if (deps.incognito) return;
    final newlyRead = markRead && !target!.read;
    final stored = forceProgress ?? progression;
    chapters[index] = target!.copyWith(
      read: target.read || markRead,
      progress: stored,
      locator: markRead ? null : _lastLocatorJson,
      clearLocator: markRead,
    );
    try {
      deps.novels.saveProgress(
        id,
        NovelProgress(locator: markRead ? null : _lastLocatorJson, progress: stored, markRead: markRead, readMs: elapsed),
      );
    } catch (_) {}
    if (newlyRead) deps.platform.chaptersRead(novelId, [target.number]);
  }

  /// Flushes the position when the reader closes or the chapter changes.
  void _saveNow() {
    if (deps.incognito || !_started || _lastChapterId != chapter?.id || _lastLocatorJson == null) return;
    try {
      final locator = jsonDecode(_lastLocatorJson!);
      if (locator is Map<String, dynamic>) _save(locator: locator, markRead: progression >= 0.985);
    } catch (_) {}
  }

  void _prefetchNext() {
    final record = novel;
    final next = nextChapter;
    final id = next?.id;
    if (record == null || next == null || id == null || _prefetched?.id == id || _prefetching == id) return;
    _prefetching = id;
    deps.loader
        .load(
          novel: record,
          chapter: next,
          book: book,
          isFileBook: _isFileBook(record),
        )
        .then<void>((loaded) => _prefetched = (id: id, content: loaded), onError: (_) {})
        .whenComplete(() => _prefetching = null);
  }

  // MARK: Reading mode and continuous scroll (iOS `NovelReaderModel+Continuous`)

  /// The mode is the saved scroll/paged setting plus this device's continuous choice.
  NovelReadingMode get readingMode =>
      settings.paged ? NovelReadingMode.paged : (continuousOn ? NovelReadingMode.continuous : NovelReadingMode.scroll);

  void setReadingMode(NovelReadingMode mode) {
    final wasContinuous = continuousActive;
    continuousOn = mode == NovelReadingMode.continuous;
    deps.storage.continuousOn = continuousOn;
    settings = settings.set('mode', mode == NovelReadingMode.paged ? 'paged' : 'scroll');
    if (mode == NovelReadingMode.paged) autoRunning = false;
    // Appended chapters come or go with the mode: the open chapter starts over at the same place.
    final reopen = wasContinuous != continuousActive && chapter != null && ready && !loading;
    settingsChanged();
    if (reopen) open(index, progression: progression);
  }

  /// Continuous scroll is on for what is open.
  bool get continuousActive => continuousOn && settings.mode == 'scroll';

  /// Auto-scroll has a meaning in the scroll modes only.
  bool get autoScrollAvailable => settings.mode == 'scroll';

  List<int> get _chapterIds => [for (final c in chapters) if (c.id != null) c.id!];

  Future<NovelChapterContent> _loadChapter(NovelRecord record, NovelChapterRecord item) => deps.loader.load(
        novel: record,
        chapter: item,
        book: book,
        isFileBook: _isFileBook(record),
      );

  /// Keeps the next chapter on the page below the last one, one ahead of the reading line.
  void appendNextIfNeeded() {
    final record = novel;
    final ids = _chapterIds;
    if (!continuousActive || !ready || loading || appending || appendFailure != null || record == null) return;
    final next = NovelContinuous.nextToAppend(ids, loadedIds);
    if (next == null) return;
    final item = chapters.where((c) => c.id == ids[next]).firstOrNull;
    if (item == null) return;
    appending = true;
    final token = ++_appendToken;
    _changed();
    _loadChapter(record, item).then<void>(
      (loaded) {
        if (token != _appendToken || _disposed) return;
        _appended(item, loaded);
      },
      onError: (Object error) {
        if (token != _appendToken || _disposed) return;
        appending = false;
        appendFailure = NovelLoadFailure.from(error, site: site);
        _changed();
      },
    );
  }

  void _appended(NovelChapterRecord item, NovelChapterContent loaded) {
    appending = false;
    final ids = _chapterIds;
    final id = item.id;
    final next = NovelContinuous.nextToAppend(ids, loadedIds);
    if (!continuousActive || id == null || next == null || ids[next] != id) {
      _changed();
      return;
    }
    bridge.send(appendMessage(item, loaded, before: false));
    loadedIds = [...loadedIds, id];
    loadedWords[id] = loaded.words;
    // The previous chapter goes in once the one below it is in (the page settles first).
    prependPreviousIfNeeded();
    _changed();
  }

  /// The `append` message for a chapter: its opening (kicker, title) and a line with its reading time.
  Map<String, Object?> appendMessage(NovelChapterRecord item, NovelChapterContent loaded, {required bool before}) {
    final opening = NovelChapterOpening.of(name: item.name, number: item.number >= 0 ? item.number : null, isBook: isBook);
    final at = chapters.indexWhere((c) => c.id == item.id);
    final detail = NovelContinuous.dividerDetail(loaded.words, wordsPerMinute);
    return {
      'type': 'append',
      'html': loaded.html,
      'chapter': item.id ?? 0,
      'baseUrl': loaded.baseUrl,
      'title': opening.title,
      'chapterIndex': at < 0 ? 0 : at,
      if (opening.kicker.isNotEmpty) 'kicker': opening.kicker,
      if (detail.isNotEmpty) 'detail': detail,
      if (before) 'before': true,
    };
  }

  /// Keeps the previous chapter above the first one on the page, so the scroll can go back up into it.
  void prependPreviousIfNeeded() {
    final record = novel;
    final ids = _chapterIds;
    if (!continuousActive || !ready || loading || _prepending || record == null) return;
    final previous = NovelContinuous.previousToPrepend(ids, loadedIds);
    if (previous == null) return;
    final item = chapters.where((c) => c.id == ids[previous]).firstOrNull;
    final id = item?.id;
    if (item == null || id == null) return;
    _prepending = true;
    () async {
      NovelChapterContent? loaded;
      try {
        loaded = await _loadChapter(record, item);
      } catch (_) {}
      // The reader restores the saved place a moment after it opens; a chapter put above before that would move the
      // page out from under it.
      await Future<void>.delayed(prependDelay);
      _prepending = false;
      if (_disposed || loaded == null || !continuousActive) return;
      final again = NovelContinuous.previousToPrepend(_chapterIds, loadedIds);
      if (again == null || _chapterIds[again] != id) return;
      final atStart = progression < 0.02;
      bridge.send(appendMessage(item, loaded, before: true));
      loadedIds = [id, ...loadedIds];
      loadedWords[id] = loaded.words;
      // Still at the top of the chapter that was opened: keep its heading in view. The reader re-lays the page out a
      // moment after the insert and drops back to the first line; the heading is put back after that.
      final current = chapter?.id;
      if (atStart && current != null) {
        await Future<void>.delayed(headingDelay);
        if (!_disposed && progression < 0.05 && chapter?.id == current) {
          bridge.send({'type': 'activateChapter', 'chapter': current});
        }
      }
    }();
  }

  /// How long a chapter waits before it goes in above the open one, and before the heading is put back (tests
  /// shorten them).
  static Duration prependDelay = const Duration(milliseconds: 1500);
  static Duration headingDelay = const Duration(milliseconds: 800);

  /// The reader has no way to say "load again": Retry asks for the same chapter once more.
  void retryAppend() {
    appendFailure = null;
    appendNextIfNeeded();
    _changed();
  }

  /// The reading line moved into another chapter of the scroll: it becomes the open one. A chapter passed on the way
  /// down is read; one the line went back up from is not touched.
  void activeChapterChanged(int id) {
    final newIndex = chapters.indexWhere((c) => c.id == id);
    final from = chapter?.id;
    if (newIndex < 0 || newIndex == index || from == null) return;
    final crossing = NovelContinuous.crossing(from, id, _chapterIds);
    if (crossing == null) return;
    for (final finished in crossing.finished) {
      finish(finished);
    }
    index = newIndex;
    resetPlace(chapters[newIndex]);
    chapterWords = loadedWords[id] ?? chapterWords;
    bookmarked = false;
    sendAnnotations();
    // Keep one chapter ahead of the reading line, and one behind it.
    appendNextIfNeeded();
    prependPreviousIfNeeded();
    _changed();
  }

  /// A chapter of the continuous scroll was passed: it is read to its end.
  void finish(int chapterId) {
    if (chapter?.id == chapterId) {
      _save(locator: null, markRead: true, forceProgress: 1);
      return;
    }
    final at = chapters.indexWhere((c) => c.id == chapterId);
    if (deps.incognito || at < 0) return;
    final record = chapters[at];
    final newlyRead = !record.read;
    chapters[at] = record.copyWith(read: true, progress: 1, clearLocator: true);
    try {
      deps.novels.saveProgress(chapterId, const NovelProgress(progress: 1, markRead: true));
    } catch (_) {}
    if (newlyRead) deps.platform.chaptersRead(novelId, [record.number]);
  }

  /// The open chapter changed without a reload (the continuous scroll): its place, not the last one's, is the one the
  /// next save is about.
  void resetPlace(NovelChapterRecord c) {
    progression = c.read ? 0 : c.progress;
    _lastProgression = progression;
    _lastLocatorJson = null;
    _lastChapterId = null;
    _lastSave = DateTime.now();
    page = 0;
    pages = 0;
  }

  // MARK: Auto-scroll

  /// A new speed while it runs, or the saved one for the next start.
  void setAutoSpeed(int step) {
    settings = settings.set('autoScroll', NovelAutoScroll.clamped(step));
    settingsChanged();
  }

  void stopAuto() {
    if (!autoRunning) return;
    autoRunning = false;
    sendSettings();
    _changed();
  }

  // MARK: Selection

  /// "Highlight" in the system text menu: the reader highlights the selection and sends it back as an annotation.
  void highlightSelection() => bridge.send({'type': 'highlightSelection', 'color': 0});

  /// "Read aloud from here" in the system text menu: the reader answers `readAloudHere`.
  void readAloudSelection() => bridge.send({'type': 'readAloudSelection'});

  // MARK: Chrome lines

  /// "Ch. 13 · Rain on the Pass", or just the chapter's name when it has no number.
  String get chapterLine {
    final c = chapter;
    if (c == null) return '';
    final name = label(c);
    return name == c.name || name.isEmpty ? c.name : '$name · ${c.name}';
  }

  /// "Page 7 of 21": the screens of the open chapter.
  String get pageLine => pages > 0 ? currentL10n().novelsReaderPageOf(page + 1, pages) : '';

  /// "34% · 6 min left".
  String get progressLine {
    final percent = '${(progression * 100).round()}%';
    final left = minutesLeft;
    if (left == null) return percent;
    final text = NovelReadingMath.timeLeftLabel(left.toDouble());
    return text.isEmpty ? percent : '$percent · $text';
  }

  // MARK: Read aloud

  Future<void> toggleReadAloud() async {
    if (speaker.active) {
      speaker.stop();
    } else {
      autoRunning = false;
      await speaker.begin();
      _requestSentences(0);
    }
    _keepAwakeChanged();
    sendSettings();
    _changed();
  }

  /// Asks the reader for the chapter's sentences; the reader needs a moment after `open`, so it asks again.
  void _requestSentences(int attempt) {
    if (_disposed || !speaker.active || !speaker.waitingForSentences || attempt >= 6) return;
    bridge.send({'type': 'tts', 'action': 'sentences'});
    Future<void>.delayed(const Duration(milliseconds: 700), () => _requestSentences(attempt + 1));
  }

  void _speechSentences(Map<String, dynamic> message) {
    if (!speaker.active || !speaker.waitingForSentences || (message['chapter'] as num?)?.toInt() != chapter?.id) return;
    final items = message['sentences'];
    if (items is! List) return;
    final sentences = <NovelSentence>[
      for (final item in items)
        if (item is Map && item['id'] is num && item['text'] is String)
          NovelSentence(id: (item['id'] as num).toInt(), text: item['text'] as String),
    ];
    var start = (message['start'] as num?)?.toInt() ?? 0;
    if (_speakFrom != null) {
      start = _speakFrom!;
      _speakFrom = null;
    }
    final at = sentences.indexWhere((s) => s.id == start);
    speaker.load(sentences, start: at < 0 ? 0 : at);
  }

  /// The chapter's last sentence was read: on to the next chapter, or stop at the end of the book.
  void _speechChapterFinished() {
    _save(locator: null, markRead: true, forceProgress: 1);
    if (sleepTimer.chapterFinished()) return;
    if (nextChapter != null) {
      openNext();
    } else {
      speaker.stop();
      reachedEnd();
      _keepAwakeChanged();
    }
  }

  void _readAloudHere(Map<String, dynamic> message) {
    final id = (message['id'] as num?)?.toInt();
    if (id == null) return;
    _speakFrom = id;
    if (speaker.active) speaker.stop();
    autoRunning = false;
    speaker.begin().then((_) {
      _requestSentences(0);
      _keepAwakeChanged();
      sendSettings();
    });
  }

  // MARK: Book data

  Future<void> _loadBookData() async {
    annotations = deps.annotations.of(novelId);
    sendAnnotations();
    _changed();
    final b = book;
    if (b == null) return;
    // Words per chapter for the whole-book scrubber, counted a few chapters at a time so the page stays smooth.
    var count = 0;
    for (final c in chapters) {
      if (_disposed) return;
      final id = c.id;
      if (id == null) continue;
      final data = b.resource(c.url);
      if (data != null) {
        String text;
        try {
          text = utf8.decode(data);
        } catch (_) {
          text = latin1.decode(data);
        }
        words[id] = NovelReadingMath.wordCount(text);
      }
      if (++count % 4 == 0) await Future<void>.delayed(Duration.zero);
    }
    _changed();
  }

  Object? _nextCard() {
    final next = nextChapter;
    if (next == null) return null;
    final card = <String, Object?>{'title': next.name};
    final minutes = NovelContents.minutes(words[next.id] ?? 0, wordsPerMinute);
    if (minutes != null) card['detail'] = NovelContents.minutesLabel(minutes);
    return card;
  }

  /// Words per chapter in reading order for the reader's book page numbers; `estimated` when any is a guess.
  ({List<int> words, bool estimated}) _chapterWordsPayload() {
    final known = words.values.where((v) => v > 0).toList();
    final average = known.isEmpty ? deps.pace.wordsPerChapter(novelId) : known.fold(0, (a, b) => a + b) ~/ known.length;
    var estimated = !isBook;
    final list = <int>[
      for (final c in chapters)
        () {
          final count = c.id == null ? null : words[c.id];
          if (count != null && count > 0) return count;
          estimated = true;
          return average;
        }(),
    ];
    return (words: list, estimated: estimated);
  }

  void _openedChapter() {
    final search = pending.search;
    if (search == null) {
      if ((searchOpen || searchBarVisible) && NovelBookSearch.isValid(query)) {
        bridge.send({'type': 'search', 'query': query.trim()});
      }
      return;
    }
    pending.search = null;
    _targetOrdinal = search.ordinal;
    bridge.send({'type': 'search', 'query': search.query});
  }

  // MARK: Scrubber

  /// Chapters laid end to end by their words, for a book; null for a web novel (its scrubber is the chapter).
  List<ScrubSegment>? get segments {
    if (!isBook || continuousActive || words.length < chapters.length || chapters.length <= 1) return null;
    final list = [for (final c in chapters) if (c.id != null) ScrubChapter(id: c.id!, name: c.name)];
    final total = words.values.fold(0, (a, b) => a + b);
    final average = (total ~/ (words.isEmpty ? 1 : words.length)).clamp(1, 1 << 30);
    return NovelScrub.segments(list, (id) => words[id], fallback: average);
  }

  /// The scrubber's value: the whole book for a book, the chapter otherwise.
  double get scrubValue {
    final s = segments;
    final id = chapter?.id;
    if (s == null || id == null) return progression;
    return NovelScrub.toBook(s, id, progression);
  }

  String scrubLabel(double value) {
    final percent = '${(value * 100).round()} %';
    final s = segments;
    final at = s == null ? null : NovelScrub.fromBook(s, value);
    if (at == null) return currentL10n().novelsReaderOfThisChapter(percent);
    return '${at.segment.name} · $percent';
  }

  void scrub(double value) {
    final s = segments;
    final at = s == null ? null : NovelScrub.fromBook(s, value);
    if (at == null) {
      seek(value);
    } else if (at.segment.id == chapter?.id) {
      seek(at.inChapter);
    } else {
      final target = chapters.indexWhere((c) => c.id == at.segment.id);
      if (target >= 0) open(target, progression: at.inChapter);
    }
  }

  List<double> get scrubTicks {
    final s = segments;
    return s == null ? const [] : NovelScrub.ticks(s);
  }

  /// "Chapter 1: Dusk · 31% · 1 min left in chapter" under the scrubber.
  String get positionLine => [
        if (bookPage != null) currentL10n().novelsReaderPageShort(bookPage!),
        if (chapter != null) chapter!.name,
        statusLine,
      ].join(' · ');

  // MARK: Contents

  /// A book's table of contents as a tree, with the read states as they are now.
  List<NovelContentsNode> get contentsTree {
    final b = book;
    if (b == null) return const [];
    final refs = <NovelChapterRef>[
      for (final c in chapters)
        if (c.id != null)
          NovelChapterRef(
            id: c.id!,
            url: c.url,
            read: c.read,
            progress: c.progress,
            number: c.number.toInt(),
            words: words[c.id] ?? 0,
          ),
    ];
    return NovelContents.build(b.toc, refs);
  }

  void openChapterById(int id, {Map<String, dynamic>? locator}) {
    final target = chapters.indexWhere((c) => c.id == id);
    if (target < 0) return;
    sheet = null;
    if (target == index) {
      bridge.send(locator != null ? {'type': 'goto', 'locator': locator} : {'type': 'goto', 'progression': 0.0});
    } else {
      open(target, locator: locator, progression: locator == null ? 0 : null);
    }
    _changed();
  }

  // MARK: Annotations

  List<NovelAnnotation> chapterAnnotations(NovelChapterRecord? c) =>
      c == null ? const [] : [for (final a in annotations) if (a.chapterUrl == c.url) a];

  void sendAnnotations() {
    final target = chapter;
    if (!ready || target == null) return;
    final items = <Map<String, Object?>>[
      for (final a in chapterAnnotations(target))
        if (a.id != null && a.locatorObject != null)
          {
            'id': a.id,
            'kind': a.kind == NovelAnnotationKind.bookmark ? 'bookmark' : 'highlight',
            'locator': a.locatorObject,
            'color': a.color,
            'text': a.text,
            'note': a.note,
          },
    ];
    bridge.send({'type': 'annotations', 'items': items});
  }

  void _refreshAnnotations() {
    annotations = deps.annotations.of(novelId);
    sendAnnotations();
    _changed();
  }

  void _annotate(Map<String, dynamic> message) {
    final target = chapter;
    if (target == null) return;
    switch (message['action']) {
      case 'add':
        final locator = message['locator'];
        if (locator is! Map<String, dynamic>) return;
        deps.annotations.save(NovelAnnotation(
          novelId: novelId,
          chapterUrl: target.url,
          locator: NovelAnnotation.encodeLocator(locator),
          kind: NovelAnnotationKind.highlight,
          color: (message['color'] as num?)?.toInt() ?? 0,
          text: message['text'] as String? ?? '',
          note: message['note'] as String? ?? '',
        ));
      case 'update':
        final id = (message['id'] as num?)?.toInt();
        final record = annotations.where((a) => a.id == id).firstOrNull;
        if (record == null) return;
        deps.annotations.save(record.copyWith(color: (message['color'] as num?)?.toInt(), note: message['note'] as String?));
      case 'remove':
        final id = (message['id'] as num?)?.toInt();
        if (id != null) deps.annotations.delete(id);
      default:
        return;
    }
    _refreshAnnotations();
  }

  void _bookmark(Map<String, dynamic> message) {
    final target = chapter;
    if (target == null) return;
    switch (message['action']) {
      case 'add':
        final locator = message['locator'];
        if (locator is! Map<String, dynamic>) return;
        deps.annotations.save(NovelAnnotation(
          novelId: novelId,
          chapterUrl: target.url,
          locator: NovelAnnotation.encodeLocator(locator),
          text: message['text'] as String? ?? '',
        ));
        showToast(currentL10n().novelsReaderBookmarkAdded);
      case 'remove':
        final id = (message['id'] as num?)?.toInt();
        if (id != null) deps.annotations.delete(id);
      default:
        return;
    }
    _refreshAnnotations();
  }

  void toggleBookmark() {
    bridge.send({'type': 'toggleBookmark'});
    chromeTick++;
  }

  void deleteAnnotation(NovelAnnotation annotation) {
    final id = annotation.id;
    if (id == null) return;
    deps.annotations.delete(id);
    _refreshAnnotations();
  }

  /// Opens a bookmark or highlight where it was made.
  void openAnnotation(NovelAnnotation annotation) {
    final target = chapters.where((c) => c.url == annotation.chapterUrl).firstOrNull?.id;
    if (target != null) openChapterById(target, locator: annotation.locatorObject);
  }

  String chapterName(String url) => chapters.where((c) => c.url == url).firstOrNull?.name ?? '';

  void showToast(String text) {
    toast = text;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 1600), () {
      toast = null;
      _changed();
    });
    _changed();
  }

  // MARK: Search in the book

  /// "Searching every chapter" or "Searching the 12 downloaded chapters and the open one".
  String get searchScope {
    final l10n = currentL10n();
    if (isBook) return l10n.novelsReaderSearchingBook(novel?.title ?? l10n.novelsReaderTheBook);
    final count = chapters.where((c) => c.downloaded).length;
    return '${l10n.novelsReaderSearchingDownloaded(count)} ${l10n.novelsReaderDownloadMoreToSearch}';
  }

  void searchChanged(String text) {
    query = text;
    final token = ++_searchToken;
    results = [];
    searchFailed = 0;
    final q = text.trim();
    if (!NovelBookSearch.isValid(q)) {
      searching = false;
      matchCount = 0;
      matchAt = -1;
      bridge.send({'type': 'search', 'query': ''});
      _changed();
      return;
    }
    bridge.send({'type': 'search', 'query': q});
    final scope = [for (final c in chapters) if (isBook || c.downloaded || c.id == chapter?.id) c];
    searching = true;
    searchDone = 0;
    searchTotal = scope.length;
    _changed();
    () async {
      for (final item in scope) {
        if (token != _searchToken || _disposed) return;
        final id = item.id;
        final html = id == null ? null : await _chapterHtml(item);
        if (token != _searchToken || _disposed) return;
        if (html != null && id != null) {
          final found = NovelBookSearch.hitsIn(html, q);
          if (found.hits.isNotEmpty) results.add(NovelSearchResults(id, item.name, found.hits));
        } else {
          searchFailed++;
        }
        searchDone++;
        _changed();
        await Future<void>.delayed(Duration.zero);
      }
      if (token == _searchToken) {
        searching = false;
        _changed();
      }
    }();
  }

  Future<String?> _chapterHtml(NovelChapterRecord item) async {
    if (item.id == chapter?.id && content != null) return content!.html;
    final b = book;
    if (b != null) {
      final data = b.resource(item.url);
      if (data == null) return null;
      try {
        return utf8.decode(data);
      } catch (_) {
        return latin1.decode(data);
      }
    }
    final file = (await _downloadsFile(item));
    try {
      return file != null && await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _downloadsFile(NovelChapterRecord item) async =>
      item.id == null ? null : deps.loader.downloads.fileOf(novelId, item.id!);

  void closeSearch() {
    _searchToken++;
    searching = false;
    searchOpen = false;
    searchBarVisible = false;
    query = '';
    results = [];
    matchCount = 0;
    matchAt = -1;
    _targetOrdinal = null;
    bridge.send({'type': 'search', 'query': ''});
    _changed();
  }

  /// Opens a result: marks the matches in this chapter and steps to the one that was picked.
  void pick(NovelSearchHit hit, int inChapterId) {
    final q = query.trim();
    searchOpen = false;
    searchBarVisible = true;
    if (inChapterId == chapter?.id) {
      _targetOrdinal = hit.ordinal;
      bridge.send({'type': 'search', 'query': q});
    } else {
      final target = chapters.indexWhere((c) => c.id == inChapterId);
      if (target >= 0) {
        pending.search = (query: q, ordinal: hit.ordinal);
        open(target, progression: 0);
      }
    }
    _changed();
  }

  void _searchResult(Map<String, dynamic> message) {
    final count = (message['count'] as num?)?.toInt() ?? 0;
    final current = (message['current'] as num?)?.toInt() ?? -1;
    matchCount = count;
    matchAt = current;
    final target = _targetOrdinal;
    if (target != null) {
      if (count == 0 || current == target || target >= count) {
        _targetOrdinal = null;
      } else {
        bridge.send({'type': 'searchStep', 'dir': target > current ? 1 : -1});
      }
    }
    _changed();
  }

  /// The next or previous match: in this chapter, then in the next chapter that has one.
  void stepSearch(int direction) {
    final here = chapter?.id;
    final edge = direction > 0 ? matchAt >= matchCount - 1 : matchAt <= 0;
    if (matchCount > 0 && !edge) {
      bridge.send({'type': 'searchStep', 'dir': direction});
      return;
    }
    final others = [for (final r in results) if (r.chapterId != here) r];
    if (others.isEmpty) {
      if (matchCount > 0) bridge.send({'type': 'searchStep', 'dir': direction});
      return;
    }
    int order(int id) => chapters.indexWhere((c) => c.id == id).clamp(0, 1 << 30);
    final at = here == null ? 0 : order(here);
    final ahead = direction > 0
        ? others.where((r) => order(r.chapterId) > at).firstOrNull
        : others.where((r) => order(r.chapterId) < at).lastOrNull;
    final target = ahead ?? (direction > 0 ? others.first : others.last);
    final hit = direction > 0 ? target.hits.firstOrNull : target.hits.lastOrNull;
    if (hit != null) pick(hit, target.chapterId);
  }

  // MARK: End of the book

  void reachedEnd() {
    if (isBook) finishedBook = true;
    chromeVisible = true;
    bookmarked = false;
    // Auto-scroll stops at the end of the book.
    stopAuto();
    _changed();
  }

  void markBookFinished() {
    final ids = [for (final c in chapters) if (c.id != null) c.id!];
    deps.novels.setRead(ids, true);
    deps.platform.chaptersRead(novelId, [for (final c in chapters) c.number]);
    chapters = deps.novels.chaptersOf(novelId);
    showToast(currentL10n().novelsReaderMarkedFinished);
  }

  void readAgain() {
    finishedBook = false;
    open(0, progression: 0);
  }
}
