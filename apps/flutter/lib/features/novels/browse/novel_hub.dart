/// The app's novel side as the pages use it (iOS `NovelHub`, `NovelSourceState`, `NovelFailure`): the installed
/// plugins with the ones that changed on disk, a plugin's settings and book-file support, the effective site, a
/// novel's own page address, and what the screens remember about a source (a check it asked for, hidden in Browse).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/services/webview_service.dart';
import '../../../data/db/novel_records.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../sources/novel/novel_models.dart';
import '../../../sources/novel/novel_plugin.dart';
import '../../../sources/novel/novel_providers.dart';
import '../../../sources/novel/novel_repo.dart';
import '../../../sources/novel/novel_settings.dart';
import '../../../sources/novel/novel_site.dart';
import '../../browse/browse_prefs.dart' show hiddenSourcesProvider, sourcePrefsProvider, stringsSettingProvider;
import '../novel_hooks.dart';
import '../../../l10n/l10n.dart';

typedef NovelPluginScan = ({List<InstalledNovelPlugin> valid, List<InstalledNovelPlugin> corrupt});

/// The installed plugins: the valid ones, and the ones whose file changed since install (listed as broken, never
/// run). Refreshes after every install and uninstall.
final novelPluginScanProvider = StreamProvider<NovelPluginScan>((ref) async* {
  final manager = await ref.watch(novelSourceManagerProvider.future);
  NovelPluginScan scan() => manager.installed();
  yield scan();
  await for (final _ in manager.changes) {
    yield scan();
  }
});

/// Valid plugins by name (iOS `NovelHub.installed`).
final novelInstalledSortedProvider = Provider<List<InstalledNovelPlugin>>((ref) {
  final scan = ref.watch(novelPluginScanProvider).value;
  if (scan == null) return const [];
  return [...scan.valid]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

final novelCorruptProvider = Provider<List<InstalledNovelPlugin>>(
  (ref) => ref.watch(novelPluginScanProvider).value?.corrupt ?? const [],
);

/// Whether the scan has run once (iOS `NovelHub.started`).
final novelPluginsStartedProvider = Provider<bool>((ref) => ref.watch(novelPluginScanProvider).hasValue);

/// What a plugin declares about itself, loaded once per source (iOS `settingDefinitions`).
class NovelPluginFacts {
  const NovelPluginFacts({required this.settings, required this.bookFiles, required this.filters, required this.hasPages});
  final List<NovelSettingDefinition> settings;
  final bool bookFiles;
  final List<NovelFilterDefinition> filters;
  final bool hasPages;
}

final novelPluginFactsProvider = FutureProvider.family<NovelPluginFacts?, int>((ref, sourceId) async {
  final manager = await ref.watch(novelSourceManagerProvider.future);
  // The facts of a plugin that fails to load are not an error on the page that only wants the settings gear.
  try {
    final plugin = manager.plugin(sourceId);
    final d = plugin.description;
    return NovelPluginFacts(
      settings: NovelSettingDefinition.definitions(d.pluginSettings),
      bookFiles: d.bookFiles,
      filters: NovelFilterDefinition.definitions(d.filters),
      hasPages: d.hasPages,
    );
  } catch (_) {
    return null;
  }
});

class NovelHub {
  NovelHub(this._ref);
  final Ref _ref;

  Future<NovelPlugin> plugin(int sourceId) async => (await _ref.read(novelSourceManagerProvider.future)).plugin(sourceId);

  /// Whether the plugin offers book files rather than web novels.
  Future<bool> offersBookFiles(int sourceId) async {
    final scan = _ref.read(novelPluginScanProvider).value ?? (await _ref.read(novelSourceManagerProvider.future)).installed();
    if (!scan.valid.any((p) => p.id == sourceId)) return false;
    return (await _ref.read(novelPluginFactsProvider(sourceId).future))?.bookFiles ?? false;
  }

  InstalledNovelPlugin? source(int id) {
    final scan = _ref.read(novelPluginScanProvider).value;
    if (scan == null) return null;
    return scan.valid.where((p) => p.id == id).firstOrNull ??
        scan.corrupt.where((p) => p.id == id).firstOrNull ??
        _ref.read(novelSourceManagerProvider).value?.legacyRecord(id);
  }

  bool isBroken(int id) => (_ref.read(novelPluginScanProvider).value?.corrupt ?? const []).any((p) => p.id == id);

  /// The site the source's addresses really belong to: its declared site unless that is a placeholder, then the first
  /// real address in [known] (the novel's, a file's).
  String? effectiveSite(int sourceId, {List<String> known = const []}) {
    final plugin = source(sourceId);
    if (plugin == null) return null;
    return NovelEffectiveSite.site(declared: plugin.site, known: known);
  }

  /// The novel's own page on the site: the plugin's `resolveUrl(path, true)` (else site + path), never the site's
  /// home page. An address that is already absolute stays as it is.
  Future<Uri?> novelPageUrl(NovelRecord novel) async {
    final direct = Uri.tryParse(novel.url);
    if (direct != null && (direct.scheme == 'http' || direct.scheme == 'https')) return direct;
    try {
      final resolved = await (await plugin(novel.sourceId)).resolveUrl(novel.url, isNovel: true);
      final url = Uri.tryParse(resolved);
      if (url != null && (url.scheme == 'http' || url.scheme == 'https')) return url;
    } catch (_) {}
    final site = effectiveSite(novel.sourceId, known: [novel.url]);
    if (site == null || site.isEmpty) return null;
    final base = site.endsWith('/') ? site.substring(0, site.length - 1) : site;
    final path = novel.url.startsWith('/') ? novel.url : '/${novel.url}';
    return Uri.tryParse('$base$path');
  }

  /// The chapter's own page on the site (`resolveUrl(path, false)`, else site + path), for "Open in web view". null
  /// for a book file or a local file: they have no page.
  Future<Uri?> chapterPageUrl(NovelRecord novel, NovelChapterRecord chapter) async {
    if (novel.filePath != null || isFileBook(novel) || novel.sourceId == NovelIds.localSourceId) return null;
    bool web(Uri? url) => url != null && url.scheme.startsWith('http');
    final direct = Uri.tryParse(chapter.url);
    if (web(direct)) return direct;
    try {
      final resolved = Uri.tryParse(await (await plugin(novel.sourceId)).resolveUrl(chapter.url, isNovel: false));
      if (web(resolved)) return resolved;
    } catch (_) {}
    final site = effectiveSite(novel.sourceId, known: [novel.url, chapter.url]);
    if (site == null || site.isEmpty) return null;
    final base = site.endsWith('/') ? site.substring(0, site.length - 1) : site;
    final path = chapter.url.startsWith('/') ? chapter.url : '/${chapter.url}';
    final url = Uri.tryParse('$base$path');
    return web(url) ? url : null;
  }

  String sourceName(int id) {
    if (id == NovelIds.localSourceId) return currentL10n().novelsSourceImportedBooks;
    if (id == NovelIds.gutenbergSourceId) return 'Project Gutenberg';
    final server = _ref.read(novelPlatformProvider).bookSourceName(id);
    if (server != null) return server;
    return source(id)?.name ?? currentL10n().novelsSourceNotInstalled;
  }

  /// Whether the novel is a whole book on this device (or was added from a file or a book server) rather than a
  /// plugin novel: it has no source to refresh or download chapters from.
  bool isFileBook(NovelRecord novel, {String? firstChapterUrl}) {
    final platform = _ref.read(novelPlatformProvider);
    return platform.fileFormat(novel, firstChapterUrl: firstChapterUrl) != null || platform.isBookSource(novel.sourceId);
  }

  NovelPluginSettingsStore? settingsStore(int sourceId) {
    final plugin = source(sourceId);
    final manager = _ref.read(novelSourceManagerProvider).value;
    if (plugin == null || manager == null) return null;
    return manager.settings(plugin.pluginId);
  }

  /// After a setting changed: the plugin loads again and reads its settings afresh.
  Future<void> reloadPlugin(int sourceId) async {
    (await _ref.read(novelSourceManagerProvider.future)).reloadPlugin(sourceId);
    _ref.invalidate(novelPluginFactsProvider(sourceId));
  }
}

final novelHubProvider = Provider<NovelHub>(NovelHub.new);

/// A failure the screens show with Retry, and "Open in web view" when a browser check is the cause.
class NovelLoadFailure {
  const NovelLoadFailure(this.message, {this.challenge, this.blocked});

  factory NovelLoadFailure.from(Object error, {String? site}) {
    if (error is NovelRuntimeException) {
      final reported = error.url == null ? null : Uri.tryParse(error.url!);
      final fallback = site == null || site.isEmpty ? null : Uri.tryParse(site);
      return switch (error.failure) {
        NovelFailure.blocked => NovelLoadFailure('$error', blocked: reported ?? fallback),
        NovelFailure.challenge => NovelLoadFailure('$error', challenge: reported ?? fallback),
        _ => NovelLoadFailure('$error'),
      };
    }
    return NovelLoadFailure('$error');
  }

  final String message;

  /// The address to open in the in-app browser when the error is a browser check.
  final Uri? challenge;

  /// A site that refused with its own block page: no check passes it, so the screens offer Retry and Open in the
  /// system browser instead.
  final Uri? blocked;
}

// What the screens remember about a source

abstract final class NovelStateKeys {
  /// Source ids hidden from Browse before books shared `hidden_catalogues` with every other kind; the importers still
  /// write it, and `adoptLegacySourceChoices` moves it into the shared list.
  static const hidden = StringsKey('novels_hidden_sources', SettingKind.strings, [], synced: false);

  /// `<source id>|<address>` of the check page a source's site last sent.
  static const checks = StringsKey('novels_source_checks', SettingKind.strings, [], synced: false);
}

/// The book sources hidden from Browse: the shared `hidden_catalogues` (every kind hides the same way and syncs).
final novelHiddenSourcesProvider = Provider<Set<int>>(
  (ref) => {for (final s in ref.watch(hiddenSourcesProvider)) ?int.tryParse(s)},
);

/// Source id to the address of the check page the site last sent.
final novelSourceChecksProvider = Provider<Map<int, Uri>>((ref) {
  final out = <int, Uri>{};
  for (final entry in ref.watch(stringsSettingProvider(NovelStateKeys.checks))) {
    final bar = entry.indexOf('|');
    if (bar < 0) continue;
    final id = int.tryParse(entry.substring(0, bar));
    final url = Uri.tryParse(entry.substring(bar + 1));
    if (id != null && url != null) out[id] = url;
  }
  return out;
});

class NovelSourceState {
  NovelSourceState(this._ref);
  final Ref _ref;

  /// A load of the source hit a check page ([url]), or went through (null).
  Future<void> record(int sourceId, {Uri? check}) async {
    final checks = {..._ref.read(novelSourceChecksProvider)};
    if (checks[sourceId] == check) return;
    if (check == null) {
      checks.remove(sourceId);
    } else {
      checks[sourceId] = check;
    }
    await _ref
        .read(stringsSettingProvider(NovelStateKeys.checks).notifier)
        .set([for (final e in checks.entries) '${e.key}|${e.value}']);
  }

  Future<void> setShownInBrowse(int sourceId, {required bool shown}) async {
    await _ref.read(sourcePrefsProvider).setHidden(sourceId, !shown);
  }
}

final novelSourceStateProvider = Provider<NovelSourceState>(NovelSourceState.new);

/// Opens [url] in the in-app browser, watching for the check to pass. Completes when it closes.
Future<WebViewResult> openNovelWebPage(WidgetRef ref, Uri url, {bool check = false}) =>
    ref.read(webViewServiceProvider).open(check ? (WebPage.challenge(url) ?? WebPage(url)) : WebPage(url), watchClearance: check);
