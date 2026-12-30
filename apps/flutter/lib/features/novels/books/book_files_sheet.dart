/// The "Download book" flow of a plugin novel (iOS `NovelBookFilesSheet`): asks the plugin for its whole-novel files
/// (`getBookFiles`), downloads the one picked, checks what it is by its content, and imports it as a book next to the
/// web novel.
library;

import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../data/db/novel_records.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/states.dart';
import '../../../sources/novel/novel_models.dart';
import '../browse/novel_hub.dart';
import '../library/novel_components.dart';
import '../../../data/db/providers.dart' show novelRepositoryProvider;
import '../../../data/db/repositories/novel_book_place_store.dart';
import '../../../domain/novels/novel_book_place.dart';
import '../../../sources/runtime/http_client.dart' show SourceHttpClient;
import '../../../sources/runtime/runtime_providers.dart' show sourceHttpClientsProvider;
import '../novel_hooks.dart' show NovelBookFilesResult, novelBrowserHostsProvider;
import 'book_file_download.dart';
import 'book_files.dart';
import 'book_importer.dart';
import 'book_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

/// Opens the sheet; answers the book to open and whether it takes the page's place.
Future<NovelBookFilesResult?> showNovelBookFilesSheet(BuildContext context, NovelRecord novel, {required bool readWhenDone}) =>
    showBookSheet<NovelBookFilesResult>(
      context,
      title: context.l10n.novelsFilesTitle,
      builder: (_) => NovelBookFilesSheet(novel: novel, readWhenDone: readWhenDone),
    );

sealed class _Transfer {
  const _Transfer();
}

class _Working extends _Transfer {
  const _Working(this.text);
  final String text;
}

class _Downloading extends _Transfer {
  const _Downloading(this.received, this.total);
  final int received;
  final int? total;
}

class _Importing extends _Transfer {
  const _Importing();
}

class _Done extends _Transfer {
  const _Done(this.novelId);
  final int novelId;
}

class _Failed extends _Transfer {
  const _Failed(this.message, this.check);
  final String message;
  final Uri? check;
}

class NovelBookFilesSheet extends ConsumerStatefulWidget {
  const NovelBookFilesSheet({super.key, required this.novel, required this.readWhenDone});
  final NovelRecord novel;
  final bool readWhenDone;

  @override
  ConsumerState<NovelBookFilesSheet> createState() => _NovelBookFilesSheetState();
}

class _NovelBookFilesSheetState extends ConsumerState<NovelBookFilesSheet> {
  List<NovelBookFile>? _files;
  NovelLoadFailure? _failure;
  final Map<String, _Transfer> _transfers = {};
  String? _running;
  CancelToken? _cancel;
  Completer<void>? _resolveCancel;
  NovelDownloadFlow<DownloadedBookFile>? _flow;
  var _stopped = false;

  NovelRecord get _novel => widget.novel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _stopped = true;
    _flow?.cancel();
    _cancel?.cancel();
    final c = _resolveCancel;
    if (c != null && !c.isCompleted) c.complete();
    super.dispose();
  }

  void _set(VoidCallback f) {
    if (mounted && !_stopped) setState(f);
  }

  Future<void> _load() async {
    _set(() {
      _files = null;
      _failure = null;
    });
    try {
      final plugin = await ref.read(novelHubProvider).plugin(_novel.sourceId);
      final files = await plugin.bookFiles(_novel.url);
      _set(() => _files = files);
      if (widget.readWhenDone && files.length == 1) _download(files.first);
    } catch (e) {
      _set(() => _failure = NovelLoadFailure.from(e, site: ref.read(novelHubProvider).effectiveSite(_novel.sourceId, known: [_novel.url])));
    }
  }

  /// One press of Download (iOS `NovelBookFilesModel.download`): a [NovelDownloadFlow] keeps the row through a
  /// browser check (the hidden check, then the visible window at the failed address, then the same download again)
  /// and ends in the book, a per-row failure or a cancel. A plugin that resolves files is asked before every run.
  Future<void> _download(NovelBookFile candidate) async {
    if (_running != null) return;
    final id = candidate.id;
    _running = id;
    _set(() => _transfers[id] = _Working(const NovelResolveProgress(phase: 'preparing').text));
    final hub = ref.read(novelHubProvider);
    final site = hub.effectiveSite(_novel.sourceId, known: [_novel.url]) ?? '';
    NovelBookFile? resolved;
    File? temp;
    late final NovelDownloadFlow<DownloadedBookFile> flow;
    flow = NovelDownloadFlow<DownloadedBookFile>(
      run: () async {
        _cancel = CancelToken();
        _resolveCancel = Completer<void>();
        final plugin = await hub.plugin(_novel.sourceId);
        var file = candidate;
        if (plugin.description.resolveBookFile) {
          file = await plugin.resolveBookFile(
            candidate,
            _novel.url,
            cancel: _resolveCancel!.future,
            progress: (u) => _set(() => _transfers[id] = _Working(u.text)),
          );
        }
        resolved = file;
        if (_cancel?.isCancelled ?? true) throw const BookFileDownloadError(BookFileFailure.cancelled);
        // The Referer and the cookie scope follow the site the file really belongs to.
        final fileSite = hub.effectiveSite(_novel.sourceId, known: [_novel.url, candidate.url, file.url]) ?? site;
        final clients = await ref.read(sourceHttpClientsProvider.future);
        final dir = Directory(p.join((await ref.read(novelFilesProvider.future)).root.path, 'tmp'));
        await dir.create(recursive: true);
        temp = File(p.join(dir.path, 'file-${DateTime.now().microsecondsSinceEpoch}.part'));
        _set(() => _transfers[id] = const _Downloading(0, null));
        final browserHosts = ref.read(novelBrowserHostsProvider);
        return BookFileDownloader(
          cookies: clients.cookies,
          userAgents: clients.userAgents,
          browser: clients.browserTransport,
          browserRoutes: browserHosts?.isOn,
        ).download(
          file,
          destination: temp!,
          site: fileSite,
          cancel: _cancel,
          progress: (r, t) => _set(() => _transfers[id] = _Downloading(r, t)),
        );
      },
      hiddenCheck: (url) async {
        final clients = await ref.read(sourceHttpClientsProvider.future);
        final solver = clients.challengeSolver;
        if (solver == null) return false;
        try {
          return await solver.solve(
            url,
            userAgent: clients.userAgents.userAgent(url.host) ?? SourceHttpClient.defaultUserAgent,
            cookies: clients.cookies,
            userAgents: clients.userAgents,
          );
        } catch (_) {
          return false;
        }
      },
      visibleCheck: (url) async {
        if (!mounted || _stopped) return false;
        final result = await openNovelWebPage(ref, url, check: true);
        return result.passedChallenge;
      },
      describe: (error) => readingOf(error, file: candidate, resolved: resolved, site: site),
      onStep: (step) => _set(() {
        final text = step.text;
        final current = _transfers[id];
        if (text == null) {
          if (current is _Working) _transfers[id] = _Working(const NovelResolveProgress(phase: 'preparing').text);
        } else if (current is _Working || current is _Downloading) {
          _transfers[id] = _Working(text);
        }
      }),
    );
    _flow = flow;
    try {
      switch (await flow.start()) {
        case NovelDownloadDone(:final value):
          await _finish(value, candidate, id);
        case NovelDownloadFailed(:final text, :final challenge):
          _set(() => _transfers[id] = _Failed(text, challenge));
        case NovelDownloadCancelled():
          _set(() => _transfers.remove(id));
      }
    } finally {
      try {
        if (temp != null && await temp!.exists()) await temp!.delete();
      } catch (_) {}
      _running = null;
      _cancel = null;
      _flow = null;
    }
  }

  /// iOS `NovelBookFilesModel.reading(of:)`: a cancel, or the text and (for a check) the file's own address that
  /// showed it (the resolved one when the plugin resolved it).
  static NovelDownloadReading readingOf(Object error, {required NovelBookFile file, NovelBookFile? resolved, required String site}) {
    if (error is BookFileDownloadError) {
      if (error.kind == BookFileFailure.cancelled) return const NovelDownloadReading(text: '', cancelled: true);
      if (error.kind == BookFileFailure.challenge) {
        return NovelDownloadReading(text: error.message, challenge: Uri.tryParse(resolved?.url ?? file.url));
      }
      return NovelDownloadReading(text: error.message);
    }
    if (error is DioException && CancelToken.isCancel(error)) return const NovelDownloadReading(text: '', cancelled: true);
    final failure = NovelLoadFailure.from(error, site: site);
    return NovelDownloadReading(text: error is DioException ? (error.message ?? currentL10n().novelsFilesDownloadFailed) : failure.message, challenge: failure.challenge);
  }

  /// Imports the finished file as a book next to the web novel; a files-only entry then gives it its place.
  Future<void> _finish(DownloadedBookFile book, NovelBookFile file, String id) async {
    _set(() => _transfers[id] = const _Importing());
    try {
      final importer = await ref.read(novelImporterProvider.future);
      final imported = await importer.importDownloaded(
        book.file,
        format: book.format,
        // The plugin novel's own details are the fallback for what the file lacks.
        origin: BookOrigin(
          sourceId: _novel.sourceId,
          url: '${_novel.url}#file:${file.url}',
          title: _novel.title,
          author: _novel.author,
          summary: _novel.description,
          coverUrl: _novel.coverUrl,
          fileMetadataFirst: true,
        ),
      );
      final webId = _novel.id;
      final navigate = webId == null
          ? NovelBookNavigate.stay
          : ref.read(novelRepositoryProvider).novelBookDownloaded(webId: webId, bookId: imported.novelId);
      _set(() => _transfers[id] = _Done(imported.novelId));
      if (!mounted) return;
      if (navigate == NovelBookNavigate.replace) {
        // The novel left the library for the book: its page gives way to the book's.
        Navigator.of(context).pop(NovelBookFilesResult(imported.novelId, replace: true));
      } else if (widget.readWhenDone) {
        // Download & read: the book is ready, open it.
        Navigator.of(context).pop(NovelBookFilesResult(imported.novelId, replace: false));
      }
    } catch (e) {
      _set(() => _transfers[id] = _Failed(NovelLoadFailure.from(e, site: ref.read(novelHubProvider).effectiveSite(_novel.sourceId)).message, null));
    }
  }

  void _cancelRunning() {
    _flow?.cancel();
    _cancel?.cancel();
    final c = _resolveCancel;
    if (c != null && !c.isCompleted) c.complete();
    final id = _running;
    if (id != null) _set(() => _transfers.remove(id));
  }

  String _size(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB'];
    var v = bytes.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(i == 0 || v >= 100 ? 0 : 1)} ${units[i]}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final failure = _failure;
    if (failure != null) {
      return ListView(children: [
        NovelErrorView(
          failure: failure,
          title: context.l10n.novelsFilesLoadFailed,
          retry: _load,
          openWebView: (url) async {
            await openNovelWebPage(ref, url, check: true);
            if (mounted) _load();
          },
        ),
      ]);
    }
    final files = _files;
    if (files == null) return const LoadingView();
    if (files.isEmpty) {
      return EmptyStateView(icon: CupertinoIcons.book, title: context.l10n.novelsFilesNone, message: context.l10n.novelsFilesNoneMessage);
    }
    return ListView(
      padding: const EdgeInsets.only(top: Spacing.m).plusBottomInset(context),
      children: [
        GroupedSection(children: [
          for (final file in files) _row(context, file, palette),
        ]),
      ],
    );
  }

  Widget _row(BuildContext context, NovelBookFile file, Palette palette) {
    final transfer = _transfers[file.id];
    final busy = transfer is _Working || transfer is _Downloading || transfer is _Importing;
    Widget status = const SizedBox.shrink();
    switch (transfer) {
      case _Working(:final text):
        status = Text(text, style: IosType.caption.copyWith(color: context.novelsMuted));
      case _Downloading(:final received, :final total):
        status = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (total != null) NovelProgressBar(value: received / total),
          Text(total == null ? _size(received) : context.l10n.novelsFilesProgress(_size(received), _size(total)), style: IosType.caption.copyWith(color: context.novelsMuted)),
        ]);
      case _Importing():
        status = Text(context.l10n.novelsFilesAdding, style: IosType.caption.copyWith(color: context.novelsMuted));
      case _Failed(:final message, :final check):
        status = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(message, style: IosType.caption.copyWith(color: context.novelsError)),
          if (check != null)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 32),
              onPressed: () => openNovelWebPage(ref, check, check: true),
              child: Text(context.l10n.novelsFilesOpenCheck, style: IosType.caption.semibold.copyWith(color: context.novelsAccentText)),
            ),
        ]);
      case _Done():
        status = Row(children: [
          Icon(CupertinoIcons.check_mark_circled_solid, size: 14, color: context.novelsAccentText),
          const SizedBox(width: 6),
          Text(context.l10n.novelsFilesAdded, style: IosType.caption.copyWith(color: context.novelsMuted)),
        ]);
      case null:
        break;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
      child: Row(children: [
        BookPill(file.formatLabel),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(file.displayName, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
            if (file.size != null) Text(_size(file.size!), style: IosType.caption.copyWith(color: palette.secondaryText)),
            status,
          ]),
        ),
        if (transfer is _Done)
          NovelCapsuleButton(
            title: context.l10n.novelsFilesOpen,
            onPressed: () => Navigator.of(context).pop(NovelBookFilesResult(transfer.novelId, replace: false)),
          )
        else if (busy)
          NovelCapsuleButton(title: context.l10n.commonCancel, filled: false, onPressed: _cancelRunning)
        else
          NovelCapsuleButton(title: transfer == null ? context.l10n.novelsFilesDownload : context.l10n.novelsFilesTryAgain, onPressed: _running != null ? null : () => _download(file)),
      ]),
    );
  }
}
