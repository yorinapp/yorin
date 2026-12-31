/// Tsundoku sources: Mihon extensions whose sources add `isNovelSource` and `fetchPageText(page)`. The Kotlin host
/// (`NovelSources`) lists them with `novel: true`, keeps them out of Manga, and answers `pageText` with a page's text;
/// this is the Dart side of that: which sources they are, and a chapter as the HTML the novel reader takes
/// (contracts/fixtures/sources/tsundoku: HTML as it is, plain text one paragraph per blank-line block).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../domain/manga.dart';
import '../novel/novel_models.dart';
import '../novel/novel_plugin.dart';
import '../novel/novel_repo.dart';
import 'mihon_models.dart';
import 'mihon_source.dart';
import 'mihon_sources.dart';
import '../hosted/server_hosted_sources.dart' show serverHostedSourcesProvider;

/// The installed Tsundoku sources, empty until the extensions have loaded and where extensions don't run.
final mihonNovelSourceInfosProvider = Provider<List<MihonSourceInfo>>(
  (ref) => [
    for (final info in ref.watch(mihonSourceInfosProvider).value ?? const <MihonSourceInfo>[])
      if (info.novel) info,
    for (final (:info, host: _) in ref.watch(serverHostedSourcesProvider))
      if (info.novel) info,
  ],
);

/// The Tsundoku sources as novel plugins, with the record the Novels screens list them by. The novel source manager
/// takes them (`setExternal`), so Browse, search, the novel page and the reader treat them as any plugin.
final mihonNovelPluginsProvider = Provider<List<({InstalledNovelPlugin record, NovelPlugin plugin})>>((ref) {
  final host = ref.watch(extensionHostProvider);
  final memos = ref.watch(mihonMemosProvider);
  final server = {for (final s in ref.watch(serverHostedSourcesProvider)) s.info.id: s.host};
  return [
    for (final info in ref.watch(mihonNovelSourceInfosProvider))
      (record: MihonNovelPlugin.record(info), plugin: MihonNovelPlugin(info, server[info.id] ?? host, memos: memos)),
  ];
});

/// A Tsundoku source as a [NovelPlugin]: the calls the Novels screens make (`popularNovels`, `searchNovels`,
/// `parseNovel`, `parseChapter`) answered from the extension host, so nothing else in Novels knows the difference.
/// A novel's path is the source's own manga url; a chapter's path is its chapter url; a chapter's text is the pages'
/// `pageText` joined ([MihonNovels.html]).
class MihonNovelPlugin extends NovelPlugin {
  MihonNovelPlugin(this.info, this.host, {MihonMemos? memos})
      : _source = MihonSource(info, host, memos: memos),
        super.external(NovelPluginDescription(id: 'mihon|${info.id}', name: info.name, site: info.baseUrl ?? ''));

  /// The record Novels lists the source by (no file, no hash; removed with its extension).
  static InstalledNovelPlugin record(MihonSourceInfo info) => InstalledNovelPlugin(
        pluginId: 'mihon|${info.id}',
        name: info.name,
        site: info.baseUrl ?? '',
        lang: info.lang,
        sha256: '',
        externalId: info.id,
      );

  final MihonSourceInfo info;
  final ExtensionHost host;
  final MihonSource _source;

  @override
  int get sourceId => info.id;

  @override
  List<int> get legacyIds => info.legacyIds;

  @override
  Future<Object?> call(
    String method,
    List<Object?> arguments, {
    void Function(NovelResolveProgress progress)? progress,
    Future<void>? cancel,
  }) async {
    try {
      switch (method) {
        case 'popularNovels':
          final options = arguments.length > 1 && arguments[1] is Map ? arguments[1]! as Map : const {};
          return _items(options['showLatestNovels'] == true && info.supportsLatest
              ? await _source.latest(arguments[0]! as int)
              : await _source.popular(arguments[0]! as int));
        case 'searchNovels':
          return _items(await _source.search(arguments[0]! as String, arguments[1]! as int));
        case 'parseNovel':
          return await _novel(arguments[0]! as String);
        case 'parseChapter':
          return await chapterHtml(arguments[0]! as String);
        case 'resolveUrl':
          return _resolve(arguments[0]! as String);
        case 'getBookFiles':
          return const <Object?>[];
        case 'getFilterSuggestions':
          return const <Object?>[];
      }
    } on ExtensionHostException catch (e) {
      throw NovelRuntimeException(NovelFailure.invalidResult, '${info.name}: ${e.message}');
    }
    throw NovelRuntimeException(NovelFailure.invalidResult, '$method is not available on ${info.name}');
  }

  List<Map<String, Object?>> _items(MangasPage page) => [
        for (final m in page.mangas) {'name': m.title, 'path': m.url, 'cover': m.thumbnailUrl},
      ];

  Future<Map<String, Object?>> _novel(String path) async {
    final update = await _source.update(SourceManga(url: path, title: ''));
    final m = update.manga;
    return {
      'path': path,
      'name': m.title,
      'cover': m.thumbnailUrl,
      'summary': m.description,
      'author': m.author,
      'artist': m.artist,
      'genres': m.genres.isEmpty ? null : m.genres.join(', '),
      'status': switch (m.status) {
        MangaStatus.ongoing => 'Ongoing',
        MangaStatus.completed || MangaStatus.publishingFinished => 'Completed',
        MangaStatus.onHiatus => 'On Hiatus',
        MangaStatus.cancelled => 'Cancelled',
        MangaStatus.licensed => 'Licensed',
        _ => 'Unknown',
      },
      // The source lists newest first; a novel lists oldest first.
      'chapters': [
        for (final c in update.chapters.reversed)
          {
            'name': c.name,
            'path': c.url,
            'releaseTime': c.dateUpload > 0
                ? DateTime.fromMillisecondsSinceEpoch(c.dateUpload, isUtc: true).toIso8601String()
                : null,
            if (c.chapterNumber >= 0) 'chapterNumber': c.chapterNumber,
          },
      ],
    };
  }

  String _resolve(String path) {
    if (Uri.tryParse(path)?.hasScheme ?? false) return path;
    final base = info.baseUrl;
    return base == null || base.isEmpty ? path : Uri.parse(base).resolve(path).toString();
  }

  /// A chapter's pages as the source lists them.
  Future<List<ReaderPage>> pages(String chapterPath) =>
      _source.pages(SourceChapter(url: chapterPath, name: ''));

  /// One page's text, as `fetchPageText` returned it.
  Future<String> pageText(ReaderPage page) async {
    final result = await host.result('pageText', {
      'source': info.hostId,
      'page': {'index': page.index, 'url': page.url, 'imageUrl': page.imageUrl},
    });
    return (result is Map ? result['text'] as String? : null) ?? '';
  }

  /// The chapter as HTML: every page's text in order, plain text turned into paragraphs ([MihonNovels.html]).
  Future<String> chapterHtml(String chapterPath) async {
    final parts = <String>[];
    for (final page in await pages(chapterPath)) {
      parts.add(MihonNovels.html(await pageText(page)));
    }
    return parts.join('\n');
  }
}

abstract final class MihonNovels {
  /// Whether [text] is HTML: a `<` comes before the first letter. Anything else is plain text.
  static bool isHtml(String text) {
    for (final unit in text.runes) {
      final c = String.fromCharCode(unit);
      if (c == '<') return true;
      if (RegExp(r'\p{L}', unicode: true).hasMatch(c)) return false;
    }
    return false;
  }

  /// [text] as HTML for the reader: HTML as it is, plain text one `<p>` per block split on blank lines (escaped,
  /// single line breaks inside a block kept as spaces).
  static String html(String text) {
    if (isHtml(text)) return text;
    return [
      for (final block in text.split(RegExp(r'\r?\n[ \t]*\r?\n')))
        if (block.trim().isNotEmpty) '<p>${_escape(block.trim().replaceAll(RegExp(r'\s*\r?\n\s*'), ' '))}</p>',
    ].join('\n');
  }

  static String _escape(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}
