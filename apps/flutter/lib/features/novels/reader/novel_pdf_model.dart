/// The state of the PDF reader (iOS `NovelPDFReaderModel`): the open document behind [PdfDocumentSource], the current
/// page, the saved position and the view settings. A PDF is one chapter; the locator is
/// `{"chapter": <chapter id>, "page": <0-based page>}` and the progress `(page + 1) / pages`
/// (contracts/fixtures/novels/README.md, "PDF books").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/repositories/novel_repository.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_store.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../domain/novels/pdf_reading.dart';
import '../novel_hooks.dart';
import 'novel_reader_host.dart';
import 'novel_reader_storage.dart' show NovelReaderStorage;
import '../../../l10n/l10n.dart';

enum NovelPdfTab { contents, pages }

/// A page of the document as an image, with the part that holds ink when margins are cropped.
class NovelPdfPageImage {
  const NovelPdfPageImage({required this.image, required this.crop, required this.pageSize});
  final ui.Image image;
  final PdfRect crop;
  final PdfPageSize pageSize;
}

class NovelPdfModel extends ChangeNotifier {
  NovelPdfModel({
    required this.novelId,
    required this.chapterId,
    required this.novels,
    required this.host,
    required this.platform,
    required this.store,
    required this.incognito,
    this.startPage,
  });

  final int novelId;
  final int chapterId;
  final NovelRepository novels;
  final NovelReaderHost host;
  final NovelPlatform platform;
  final SettingsStore? store;
  final bool incognito;
  final int? startPage;

  NovelRecord? novel;
  NovelChapterRecord? chapter;
  PdfDocumentSource? source;
  String? failure;
  bool loading = true;
  int page = 0;
  List<int> shownPages = [0];
  bool chromeVisible = false;
  int chromeTick = 0;
  NovelPdfTab? sheet;
  bool showingSettings = false;
  List<PdfOutlineEntry> outline = const [];
  PdfBookPrefs bookPrefs = PdfBookPrefs();
  PdfViewPrefs viewPrefs = const PdfViewPrefs();

  // Search.
  bool searchOpen = false;
  String query = '';
  List<int> hits = const [];
  int hitAt = -1;
  bool searching = false;

  /// Set by the view: moves it to a page.
  void Function(int page)? goToPage;

  /// Set by the view: turns a page (a spread in the paged layout, a page in the scroll one).
  void Function({required bool forward})? turnPage;

  /// Android "Turn pages with volume keys" (the book's reader setting): on with no bar or sheet open.
  bool get handlesVolumeKeys =>
      (NovelReaderStorage(store).effective(novelId).volumeKeys) && !chromeVisible && sheet == null;

  bool _disposed = false;
  bool _started = false;
  DateTime? _lastSave;
  int _startPage = 0;
  final _images = <String, Future<NovelPdfPageImage>>{};
  final _sizes = <int, Future<PdfPageSize>>{};

  static const _viewKey = StringKey('yorin.pdf.view', SettingKind.string, '', synced: false);
  static StringKey _bookKey(int id) => StringKey('yorin.pdf.book.$id', SettingKind.string, '', synced: false);

  int get pages => source?.pageCount ?? 0;
  double get progress => PdfReading.progress(page, total: pages);
  int get initialPage => _startPage;
  String get status => PdfReading.statusLine(shownPages, total: pages);

  /// Whole-book position for the scrubber, 0 to 1.
  double get scrubValue => pages > 1 ? page / (pages - 1) : 0;

  List<double> get scrubTicks {
    final tops = [for (final e in outline) if (e.depth == 0 && e.page > 0) e];
    if (pages <= 1 || tops.length > 60) return const [];
    return [for (final e in tops) e.page / (pages - 1)];
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    novel = novels.byId(novelId);
    chapter = novels.chapter(chapterId);
    final record = novel;
    final target = chapter;
    if (record == null || target == null) {
      loading = false;
      failure = currentL10n().novelsReaderChapterMissing;
      _changed();
      return;
    }
    final doc = await host.pdf(record);
    if (_disposed) {
      await doc?.close();
      return;
    }
    if (doc == null) {
      loading = false;
      failure = platform.fileFormat(record) == null
          ? currentL10n().novelsReaderBookFileMissing
          : currentL10n().novelsReaderPdfFailed;
      _changed();
      return;
    }
    if (doc.pageCount <= 0) {
      loading = false;
      failure = currentL10n().novelsReaderPdfFailed;
      await doc.close();
      _changed();
      return;
    }
    source = doc;
    bookPrefs = PdfBookPrefs.decode(store?.get(_bookKey(novelId)));
    viewPrefs = PdfViewPrefs.decode(store?.get(_viewKey));
    try {
      outline = PdfReading.outlineEntries(await doc.outline(), total: doc.pageCount);
    } catch (_) {
      outline = const [];
    }
    if (startPage != null) {
      _startPage = PdfReading.clampPage(startPage!, total: doc.pageCount);
    } else if (!target.read) {
      _startPage = PdfReading.pageFromLocator(target.locator, total: doc.pageCount);
    }
    page = _startPage;
    shownPages = [_startPage];
    _lastSave = DateTime.now();
    loading = false;
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    source?.close();
    for (final f in _images.values) {
      f.then((v) => v.image.dispose(), onError: (_) {});
    }
    super.dispose();
  }

  void setView(PdfViewPrefs next) {
    if (next == viewPrefs) return;
    viewPrefs = next;
    store?.set(_viewKey, next.json);
    _changed();
  }

  /// The fit and zoom; changing them remembers them for this book.
  void setFit(PdfFit fit, {double? zoom}) {
    final next = PdfBookPrefs(fit: fit, zoom: zoom ?? bookPrefs.zoom);
    if (next == bookPrefs) return;
    bookPrefs = next;
    store?.set(_bookKey(novelId), next.json);
    _changed();
  }

  /// The view moved to [index].
  void pageChanged(int index) {
    if (source == null) return;
    final clamped = PdfReading.clampPage(index, total: pages);
    if (clamped == page && _lastSave != null) return;
    page = clamped;
    _save();
    _changed();
  }

  void shown(List<int> indexes) {
    if (indexes.isNotEmpty && !listEquals(indexes, shownPages)) {
      shownPages = indexes;
      _changed();
    }
  }

  void seek(int index) {
    goToPage?.call(PdfReading.clampPage(index, total: pages));
    chromeTick++;
  }

  void toggleChrome() {
    chromeVisible = !chromeVisible;
    chromeTick++;
    _changed();
  }

  void hideChrome() {
    chromeVisible = false;
    _changed();
  }

  void openSheet(NovelPdfTab? tab) {
    sheet = tab;
    _changed();
  }

  void openSettings(bool open) {
    showingSettings = open;
    _changed();
  }

  // MARK: Pages

  Future<PdfPageSize> pageSize(int index) => _sizes.putIfAbsent(index, () => source!.pageSize(index));

  Future<List<PdfPageSize>>? _allSizes;

  /// Every page's size, in order (the Scroll layout sizes each page on its own, as PDFKit's continuous mode).
  Future<List<PdfPageSize>> allPageSizes() => _allSizes ??= Future.wait([for (var i = 0; i < pages; i++) pageSize(i)]);

  /// Page [index] rendered at [scale] screen points per PDF point, with its crop when margins are trimmed.
  Future<NovelPdfPageImage> image(int index, double scale, {required bool crop}) {
    final key = '$index@${scale.toStringAsFixed(2)}${crop ? 'c' : ''}';
    if (_images.length > 12) {
      final old = _images.keys.first;
      _images.remove(old)?.then((v) => v.image.dispose(), onError: (_) {});
    }
    return _images.putIfAbsent(key, () async {
      final size = await pageSize(index);
      final rendered = await source!.render(index, scale: scale);
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(rendered.rgba, rendered.width, rendered.height, ui.PixelFormat.rgba8888, completer.complete);
      final image = await completer.future;
      final rect = crop ? PdfReading.cropRect(rendered.rgba, width: rendered.width, height: rendered.height) : PdfRect.full;
      return NovelPdfPageImage(image: image, crop: rect, pageSize: size);
    });
  }

  // MARK: Search

  final _matches = <int, Future<List<PdfRect>>>{};

  /// The matches of the search on page [index], to draw over it; none without a search or a hit there.
  Future<List<PdfRect>>? matches(int index) {
    final doc = source;
    if (doc == null || query.trim().runes.length < PdfReading.minSearch || !hits.contains(index)) return null;
    final q = query.trim();
    return _matches.putIfAbsent(index, () => doc.matchRects(index, q).catchError((_) => const <PdfRect>[]));
  }

  /// The page of the current match (it is drawn as the selection), or -1.
  int get currentHitPage => hitAt >= 0 && hitAt < hits.length ? hits[hitAt] : -1;

  Future<void> runSearch(String text) async {
    query = text;
    _matches.clear();
    final doc = source;
    final q = text.trim();
    hits = const [];
    hitAt = -1;
    if (doc == null || q.runes.length < PdfReading.minSearch) {
      searching = false;
      _changed();
      return;
    }
    searching = true;
    _changed();
    final found = await doc.search(q);
    if (_disposed || query != text) return;
    searching = false;
    hits = found;
    hitAt = PdfReading.firstHit(found, from: page);
    if (hitAt >= 0) goToPage?.call(hits[hitAt]);
    _changed();
  }

  void stepSearch(int direction) {
    hitAt = PdfReading.stepHit(count: hits.length, current: hitAt, direction: direction);
    if (hitAt >= 0) goToPage?.call(hits[hitAt]);
    chromeTick++;
    _changed();
  }

  void closeSearch() {
    _matches.clear();
    query = '';
    hits = const [];
    hitAt = -1;
    searchOpen = false;
    _changed();
  }

  // MARK: Saving

  void _save() {
    final target = chapter;
    if (incognito || pages <= 0 || target == null) return;
    final now = DateTime.now();
    final elapsed = _lastSave == null ? 0 : now.difference(_lastSave!).inMilliseconds.clamp(0, 30000);
    _lastSave = now;
    final finished = page + 1 >= pages;
    final locator = jsonEncode({'chapter': chapterId, 'page': page});
    final newlyRead = finished && !target.read;
    if (newlyRead) chapter = target.copyWith(read: true);
    try {
      novels.saveProgress(
        chapterId,
        NovelProgress(locator: finished ? null : locator, progress: progress, markRead: finished, readMs: elapsed),
      );
    } catch (_) {}
    if (newlyRead) platform.chaptersRead(novelId, [target.number]);
  }
}

/// The geometry the PDF view needs that PDFKit does on its own: one scale for every page (from the current page or
/// spread, as `applyFit`), each page at its own size, and a pinch that becomes the book's Zoom.
abstract final class PdfViewGeometry {
  /// The scale for [fit] and [zoom] from the current page (or spread) [page] in [box] (iOS `applyFit`).
  static double scale(PdfFit fit, {required double zoom, required PdfSize page, required PdfSize box}) =>
      PdfReading.fitScale(fit, zoom: zoom, page: page, box: box);

  /// A pinch from [base] by [factor]: the new Zoom, kept within 25 % and 500 % (`minScaleFactor`, `maxScaleFactor`).
  static double zoomAfterPinch(double base, double factor) => PdfReading.clampZoom(base * factor);

  /// Each page's top in the Scroll layout: its height at [scale] plus [gap] below it.
  static List<double> offsets(List<PdfPageSize> sizes, double scale, {double gap = 8}) {
    final out = <double>[];
    var y = 0.0;
    for (final s in sizes) {
      out.add(y);
      y += s.height * scale + gap;
    }
    out.add(y);
    return out;
  }

  /// The page the Scroll layout shows at [offset]: the last one whose top is within 35 % of its height of it.
  static int pageAt(double offset, List<double> offsets) {
    final count = offsets.length - 1;
    if (count <= 0) return 0;
    var lo = 0;
    var hi = count - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      final top = offsets[mid];
      final height = offsets[mid + 1] - top;
      if (top - 0.35 * height <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}
