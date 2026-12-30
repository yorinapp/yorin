/// Novel sources (iOS `NovelManageSourcesView`): a count line, search, an Installed / Available / Repos filter, an
/// updates banner, then cards of rows (icon, name with a WEB NOVELS or BOOK FILES badge, meta, gear), the
/// repositories and a note that Yorin ships none.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/large_title_page.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/states.dart';
import '../../../sources/novel/novel_providers.dart';
import '../../../sources/novel/novel_repo.dart';
import '../../browse/source_browse_choices.dart';
import '../../browse/source_sections.dart' show languageName;
import '../../sources/source_widgets.dart';
import '../library/novel_components.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_hub.dart';
import 'novel_plugin_settings_sheet.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';

class NovelSourcesState {
  const NovelSourcesState({
    this.repos = const [],
    this.indexes = const [],
    this.failures = const {},
    this.updates = const {},
    this.loading = true,
    this.busy = const {},
    this.libraryCounts = const {},
    this.error,
    this.errorCheck,
    this.pendingInstall,
    this.checks = const {},
  });

  final List<NovelSourceRepoView> repos;
  final List<NovelRepoIndex> indexes;

  /// Error text by repository address.
  final Map<String, String> failures;

  /// The repository's newer entry by plugin id.
  final Map<String, NovelRepoEntry> updates;
  final bool loading;
  final Set<String> busy;

  /// Novels in the library per source id.
  final Map<int, int> libraryCounts;
  final String? error;

  /// The browser check behind [error], and the install it stopped (retried after the check).
  final Uri? errorCheck;
  final NovelRepoEntry? pendingInstall;

  /// The browser check each failing repository shows, by repository address.
  final Map<String, Uri> checks;

  NovelSourcesState copyWith({
    List<NovelSourceRepoView>? repos,
    List<NovelRepoIndex>? indexes,
    Map<String, String>? failures,
    Map<String, NovelRepoEntry>? updates,
    bool? loading,
    Set<String>? busy,
    Map<int, int>? libraryCounts,
    String? error,
    Uri? errorCheck,
    NovelRepoEntry? pendingInstall,
    bool clearError = false,
    Map<String, Uri>? checks,
  }) =>
      NovelSourcesState(
        repos: repos ?? this.repos,
        indexes: indexes ?? this.indexes,
        failures: failures ?? this.failures,
        updates: updates ?? this.updates,
        loading: loading ?? this.loading,
        busy: busy ?? this.busy,
        libraryCounts: libraryCounts ?? this.libraryCounts,
        error: clearError ? null : (error ?? this.error),
        errorCheck: clearError ? null : (errorCheck ?? this.errorCheck),
        pendingInstall: clearError ? null : (pendingInstall ?? this.pendingInstall),
        checks: checks ?? this.checks,
      );
}

/// A saved repository as the page lists it.
class NovelSourceRepoView {
  const NovelSourceRepoView({required this.url, required this.name});
  final String url;
  final String name;
}

class NovelSourcesNotifier extends Notifier<NovelSourcesState> {
  @override
  NovelSourcesState build() {
    Future.microtask(load);
    return const NovelSourcesState();
  }

  Future<void> load() async {
    state = state.copyWith(loading: true);
    final manager = await ref.read(novelSourceManagerProvider.future);
    final library = ref.read(novelRepositoryProvider).library();
    final counts = <int, int>{};
    for (final item in library) {
      counts[item.novel.sourceId] = (counts[item.novel.sourceId] ?? 0) + 1;
    }
    final repos = [for (final r in await manager.repositories()) NovelSourceRepoView(url: r.url, name: r.name)];
    final indexes = <NovelRepoIndex>[];
    final failures = <String, String>{};
    final checks = <String, Uri>{};
    for (final repo in repos) {
      final url = Uri.tryParse(repo.url);
      if (url == null) continue;
      try {
        indexes.add(await manager.fetchIndex(url));
      } catch (error) {
        failures[repo.url] = '$error';
        final check = NovelLoadFailure.from(error, site: repo.url).challenge;
        if (check != null) checks[repo.url] = check;
      }
    }
    if (!ref.mounted) return;
    final installed = manager.installed().valid;
    state = state.copyWith(
      libraryCounts: counts,
      repos: repos,
      indexes: indexes,
      failures: failures,
      checks: checks,
      updates: {for (final u in NovelPluginStore.updates(installed, indexes)) u.installed.pluginId: u.available},
      loading: false,
    );
  }

  Future<bool> addRepository(String text) async {
    final trimmed = text.trim();
    final url = Uri.tryParse(trimmed);
    if (url == null || !(url.scheme == 'https' || url.scheme == 'http') || url.host.isEmpty) {
      state = state.copyWith(error: currentL10n().novelsSourcesEnterAddress);
      return false;
    }
    final manager = await ref.read(novelSourceManagerProvider.future);
    try {
      await manager.addRepository(url);
      await load();
      return true;
    } catch (error) {
      // A repository behind a browser check is saved anyway: its row offers the check.
      final check = NovelLoadFailure.from(error, site: trimmed).challenge;
      state = state.copyWith(error: '$error', errorCheck: check);
      if (check != null) await load();
      return false;
    }
  }

  Future<void> removeRepository(NovelSourceRepoView repo) async {
    final url = Uri.tryParse(repo.url);
    if (url == null) return;
    await (await ref.read(novelSourceManagerProvider.future)).removeRepository(url);
    await load();
  }

  Future<void> install(NovelRepoEntry entry) async {
    state = state.copyWith(busy: {...state.busy, entry.pluginId});
    final manager = await ref.read(novelSourceManagerProvider.future);
    try {
      await manager.install(entry);
      state = state.copyWith(busy: {...state.busy}..remove(entry.pluginId));
      await load();
    } catch (error) {
      state = state.copyWith(
        busy: {...state.busy}..remove(entry.pluginId),
        error: '${entry.name}: $error',
        errorCheck: NovelLoadFailure.from(error, site: entry.scriptUrl.toString()).challenge,
        pendingInstall: entry,
      );
    }
  }

  void dismissError() => state = state.copyWith(clearError: true);
}

final novelSourcesProvider = NotifierProvider.autoDispose<NovelSourcesNotifier, NovelSourcesState>(NovelSourcesNotifier.new);

enum _Part { installed, available, repos }

class NovelManageSourcesScreen extends ConsumerStatefulWidget {
  const NovelManageSourcesScreen({super.key});

  @override
  ConsumerState<NovelManageSourcesScreen> createState() => _NovelManageSourcesScreenState();
}

class _NovelManageSourcesScreenState extends ConsumerState<NovelManageSourcesScreen> {
  final _query = TextEditingController();
  _Part _part = _Part.installed;
  bool _showAll = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  NovelSourcesNotifier get _model => ref.read(novelSourcesProvider.notifier);

  Future<void> _add() async {
    final controller = TextEditingController();
    final address = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.novelsSourcesAddRepoTitle),
        content: Column(
          children: [
            Text(dialog.l10n.novelsSourcesAddRepoMessage),
            const SizedBox(height: 8),
            CupertinoTextField(controller: controller, placeholder: 'https://…/plugins.json', autocorrect: false, keyboardType: TextInputType.url, autofocus: true),
          ],
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, controller.text), child: Text(dialog.l10n.novelsSourcesAdd)),
        ],
      ),
    );
    controller.dispose();
    if (address == null) return;
    if (await _model.addRepository(address) && mounted) setState(() => _part = _Part.available);
  }

  Future<void> _checkThenRetry(Uri url) async {
    final pending = ref.read(novelSourcesProvider).pendingInstall;
    await openNovelWebPage(ref, url, check: true);
    _model.dismissError();
    if (pending != null) {
      await _model.install(pending);
    } else {
      await _model.load();
    }
  }

  Future<void> _removeRepo(NovelSourceRepoView repo) async {
    final sure = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(sheet.l10n.novelsSourcesRemoveRepoTitle(repo.name.isEmpty ? repo.url : repo.name)),
        message: Text(sheet.l10n.novelsSourcesRemoveRepoMessage),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(sheet.l10n.novelsSourcesRemoveRepo)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet), child: Text(sheet.l10n.commonCancel)),
      ),
    );
    if (sure == true) await _model.removeRepository(repo);
  }

  bool _matches(List<String> parts) {
    final q = _query.text.trim().toLowerCase();
    return q.isEmpty || parts.any((p) => p.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(novelSourcesProvider);
    final installed = ref.watch(novelInstalledSortedProvider);
    final corrupt = ref.watch(novelCorruptProvider);
    final started = ref.watch(novelPluginsStartedProvider);
    final palette = context.palette;
    final installedIds = {for (final p in installed) p.pluginId};
    final available = [for (final e in state.indexes.expand((i) => i.entries)) if (!installedIds.contains(e.pluginId)) e];
    final nothingYet = state.repos.isEmpty && installed.isEmpty && corrupt.isEmpty;
    final dark = context.isDark;
    final card = palette.card(dark: dark);

    if (state.error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showError());
    }

    Widget body;
    if (nothingYet) {
      body = state.loading || !started ? const Padding(padding: EdgeInsets.only(top: 80), child: LoadingView()) : _empty(context);
    } else {
      body = _list(context, state, installed, corrupt, available, card);
    }
    return InlineTitlePage(
      title: '',
      trailing: nothingYet
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: _add,
              child: Semantics(
                label: context.l10n.novelsSourcesAddRepo,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: context.novelsAccent, shape: const StadiumBorder()),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(CupertinoIcons.add, size: 14, color: context.novelsOnAccent),
                    const SizedBox(width: 4),
                    Text(context.l10n.novelsSourcesAdd, style: IosType.subheadline.bold.copyWith(color: context.novelsOnAccent)),
                  ]),
                ),
              ),
            ),
      child: body,
    );
  }

  bool _showingError = false;

  Future<void> _showError() async {
    if (_showingError || !mounted) return;
    final state = ref.read(novelSourcesProvider);
    final message = state.error;
    if (message == null) return;
    _showingError = true;
    final check = state.errorCheck;
    final pass = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.novelsSourcesActionFailed),
        content: Text(message),
        actions: [
          if (check != null) CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.l10n.novelsSourcesPassCheck)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.l10n.commonOk)),
        ],
      ),
    );
    _showingError = false;
    if (pass == true && check != null) {
      await _checkThenRetry(check);
    } else {
      _model.dismissError();
    }
  }

  Widget _empty(BuildContext context) {
    final palette = context.palette;
    final platform = ref.watch(novelPlatformProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 70, 36, 0),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: context.novelsAccent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(24)),
            child: Icon(CupertinoIcons.square_grid_2x2, size: 36, color: context.novelsAccent),
          ),
          const SizedBox(height: 14),
          Text(context.l10n.novelsSourcesEmptyTitle, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          const SizedBox(height: 14),
          Text(
            context.l10n.novelsSourcesEmptyMessage,
            textAlign: TextAlign.center,
            style: IosType.subheadline.copyWith(color: palette.secondaryText),
          ),
          const SizedBox(height: 20),
          NovelAccentButton(label: context.l10n.novelsSourcesAddRepo, height: 48, onPressed: _add),
          if (platform.canImport)
            CupertinoButton(
              minimumSize: const Size(44, 44),
              onPressed: () async {
                final id = await platform.importBooks(context);
                if (id != null && context.mounted) pushNovelDetails(context, id);
              },
              child: Text(context.l10n.novelsSourcesImportInstead, style: IosType.subheadline.semibold.copyWith(color: context.novelsAccentText)),
            ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, NovelSourcesState state, List<InstalledNovelPlugin> installed, List<InstalledNovelPlugin> corrupt,
      List<NovelRepoEntry> available, Color card) {
    final palette = context.palette;
    final l10n = context.l10n;
    final repos = state.repos.length;
    final subtitle = l10n.novelsSourcesSubtitle(installed.length + corrupt.length, available.length, repos);
    int count(_Part part) => switch (part) {
          _Part.installed => installed.length + corrupt.length,
          _Part.available => available.length,
          _Part.repos => state.repos.length,
        };
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(l10n.novelsSourcesTitle, style: IosType.title2.bold.copyWith(color: palette.onSurface, fontSize: 28))),
            Text(subtitle, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(CupertinoIcons.search, size: 16, color: palette.secondaryText),
              const SizedBox(width: 8),
              Expanded(
                child: CupertinoTextField(
                  controller: _query,
                  placeholder: l10n.novelsSourcesSearch,
                  autocorrect: false,
                  decoration: null,
                  padding: EdgeInsets.zero,
                  style: IosType.body.copyWith(color: palette.onSurface),
                  placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (_query.text.isNotEmpty)
                GestureDetector(
                  onTap: () => setState(_query.clear),
                  child: Semantics(label: l10n.novelsSourcesClearSearch, child: Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: palette.secondaryText)),
                ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (final part in _Part.values) ...[
                GestureDetector(
                  onTap: () => setState(() => _part = part),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: _part == part ? palette.onSurface : card, shape: const StadiumBorder()),
                    child: Text(
                      switch (part) {
                        _Part.installed => l10n.novelsSourcesTabInstalled(count(part)),
                        _Part.available => l10n.novelsSourcesTabAvailable(count(part)),
                        _Part.repos => l10n.novelsSourcesTabRepos(count(part)),
                      },
                      style: (_part == part ? IosType.footnote.semibold : IosType.footnote.medium).copyWith(color: _part == part ? palette.background : palette.onSurface),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ),
      ...switch (_part) {
        _Part.installed => [..._updatesBanner(context, state, installed), ..._installedCard(context, state, installed, corrupt, card)],
        _Part.available => _availableCards(context, state, available, card),
        _Part.repos => _reposCard(context, state, installed, card),
      },
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Text(l10n.novelsSourcesFooter, style: IosType.footnote.copyWith(color: palette.secondaryText)),
      ),
      SizedBox(height: MediaQuery.paddingOf(context).bottom),
    ];
    return CustomScrollView(
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _model.load),
        SliverList(delegate: SliverChildListDelegate(children)),
      ],
    );
  }

  Widget _sectionLabel(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Text(
          text.toUpperCase(),
          style: IosType.caption.semibold.copyWith(letterSpacing: 0.6, color: context.palette.secondaryText),
        ),
      );

  Widget _cardOf(BuildContext context, Color card, List<Widget> rows, {double indent = 70}) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(16)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Padding(padding: EdgeInsets.only(left: indent), child: Container(height: 0.5, color: palette.separator)),
                rows[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _noMatch(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Text(context.l10n.novelsSourcesNoMatch(_query.text), style: IosType.subheadline.copyWith(color: context.palette.secondaryText)),
      );

  List<Widget> _updatesBanner(BuildContext context, NovelSourcesState state, List<InstalledNovelPlugin> installed) {
    final outdated = [for (final p in installed) if (state.updates.containsKey(p.pluginId)) p];
    if (outdated.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: context.novelsAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.novelsAccent.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(CupertinoIcons.arrow_down_circle_fill, size: 22, color: context.novelsAccent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.novelsSourcesUpdatesBanner(outdated.length),
                  style: IosType.subheadline.semibold.copyWith(color: context.palette.onSurface),
                ),
              ),
              NovelCapsuleButton(
                title: context.l10n.novelsSourcesUpdateAll,
                busy: state.busy.isNotEmpty,
                onPressed: () async {
                  for (final plugin in outdated) {
                    final update = ref.read(novelSourcesProvider).updates[plugin.pluginId];
                    if (update != null) await _model.install(update);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    ];
  }

  String _installedMeta(NovelSourcesState state, InstalledNovelPlugin plugin) {
    final parts = [languageName(plugin.lang), 'v${plugin.version}'];
    final update = state.updates[plugin.pluginId];
    if (update != null) {
      parts.add(context.l10n.novelsSourcesUpdateTo(update.version));
    } else if (ref.read(novelSourceChecksProvider).containsKey(plugin.id)) {
      parts.add(context.l10n.novelsSourcesNeedsCheck);
    } else if ((state.libraryCounts[plugin.id] ?? 0) > 0) {
      parts.add(context.l10n.novelsSourcesInLibrary(state.libraryCounts[plugin.id]!));
    }
    return parts.join(' · ');
  }

  List<Widget> _installedCard(BuildContext context, NovelSourcesState state, List<InstalledNovelPlugin> installed,
      List<InstalledNovelPlugin> corrupt, Color card) {
    final plugins = [for (final p in installed) if (_matches([p.name, p.site, p.lang, languageName(p.lang)])) p];
    final broken = [for (final p in corrupt) if (_matches([p.name])) p];
    if (plugins.isEmpty && broken.isEmpty) return _query.text.isEmpty ? const [] : [_noMatch(context)];
    final checks = ref.watch(novelSourceChecksProvider);
    final entries = state.indexes.expand((i) => i.entries).toList();
    return [
      _sectionLabel(context, context.l10n.novelsSourcesInstalled),
      _cardOf(context, card, [
        for (final plugin in plugins)
          NovelPluginRow(
            name: plugin.name,
            detail: _installedMeta(state, plugin),
            iconUrl: plugin.iconUrl,
            bookFiles: ref.watch(novelPluginFactsProvider(plugin.id)).value?.bookFiles,
            onOpen: () => pushNovelPage(context, NovelRoutes.source(plugin.id)),
            onSettings: () => _openSettings(plugin.id),
            sourceId: plugin.id,
            needsAttention: checks.containsKey(plugin.id) || state.updates.containsKey(plugin.pluginId),
          ),
        for (final plugin in broken)
          () {
            final entry = entries.where((e) => e.pluginId == plugin.pluginId).firstOrNull;
            return NovelPluginRow(
              name: plugin.name,
              detail: context.l10n.novelsSourcesBroken,
              iconUrl: null,
              action: entry == null ? null : context.l10n.novelsSourcesReinstall,
              busy: state.busy.contains(plugin.pluginId),
              onSettings: () => _openSettings(plugin.id),
              needsAttention: true,
              onAction: entry == null ? null : () => _model.install(entry),
            );
          }(),
      ]),
    ];
  }

  void _openSettings(int sourceId) {
    final state = ref.read(novelSourcesProvider);
    final plugin = ref.read(novelHubProvider).source(sourceId);
    showNovelPluginSettings(
      context,
      ref,
      sourceId,
      update: plugin == null ? null : state.updates[plugin.pluginId],
      onRemoved: _model.load,
      onChange: () => ref.read(novelHubProvider).reloadPlugin(sourceId),
    );
  }

  List<Widget> _availableCards(BuildContext context, NovelSourcesState state, List<NovelRepoEntry> available, Color card) {
    final palette = context.palette;
    if (state.loading && state.indexes.isEmpty && state.repos.isNotEmpty) {
      return [
        _sectionLabel(context, context.l10n.novelsSourcesAvailable),
        _cardOf(context, card, [for (var i = 0; i < 4; i++) const SizedBox(height: 58)]),
      ];
    }
    final entries = [for (final e in available) if (_matches([e.name, e.site, e.lang, languageName(e.lang)])) e];
    final limit = _showAll || _query.text.isNotEmpty ? entries.length : 6;
    final shown = entries.take(limit).toList();
    final byLanguage = <String, List<NovelRepoEntry>>{};
    for (final e in shown) {
      (byLanguage[e.lang] ??= []).add(e);
    }
    final languages = byLanguage.keys.toList()..sort((a, b) => languageName(a).compareTo(languageName(b)));
    return [
      for (final lang in languages) ...[
        _sectionLabel(context, context.l10n.novelsSourcesAvailableLanguage(languageName(lang))),
        _cardOf(context, card, [
          for (final entry in byLanguage[lang]!)
            NovelPluginRow(
              name: entry.name,
              detail: 'v${entry.version} · ${entry.site}',
              iconUrl: entry.iconUrl?.toString(),
              action: context.l10n.novelsSourcesGet,
              busy: state.busy.contains(entry.pluginId),
              onAction: () => _model.install(entry),
            ),
        ]),
      ],
      if (entries.length > shown.length)
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.centerLeft,
          minimumSize: const Size(44, 44),
          onPressed: () => setState(() => _showAll = true),
          child: Text(context.l10n.novelsSourcesShowAll(entries.length), style: IosType.subheadline.semibold.copyWith(color: context.novelsAccentText)),
        ),
      if (entries.isEmpty && !state.loading)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _query.text.isEmpty
                ? (state.repos.isEmpty ? context.l10n.novelsSourcesAddRepoToSee : context.l10n.novelsSourcesAllInstalled)
                : context.l10n.novelsSourcesNoMatch(_query.text),
            style: IosType.subheadline.copyWith(color: palette.secondaryText),
          ),
        ),
    ];
  }

  List<Widget> _reposCard(BuildContext context, NovelSourcesState state, List<InstalledNovelPlugin> installed, Color card) {
    final palette = context.palette;
    final repos = [for (final r in state.repos) if (_matches([r.name, r.url])) r];
    final installedIds = {for (final p in installed) p.pluginId};
    return [
      _sectionLabel(context, context.l10n.novelsSourcesRepositories),
      if (repos.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(_query.text.isEmpty ? context.l10n.novelsSourcesNoRepos : context.l10n.novelsSourcesNoMatch(_query.text), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        )
      else
        _cardOf(context, card, [
          for (final repo in repos)
            () {
              final host = Uri.tryParse(repo.url)?.host ?? repo.url;
              final count = installed.where((p) => p.repository == repo.url).length;
              final index = state.indexes.where((i) => i.repository.toString() == repo.url).firstOrNull;
              final more = index?.entries.where((e) => !installedIds.contains(e.pluginId)).length;
              final error = state.failures[repo.url];
              var meta = host;
              if (error != null) {
                meta = error;
              } else {
                meta += ' · ${context.l10n.novelsSourcesRepoInstalled(count)}';
                if (more != null && more > 0) meta += ' · ${context.l10n.novelsSourcesRepoMore(more)}';
              }
              final check = state.checks[repo.url];
              return Padding(
                padding: const EdgeInsets.only(left: 14, right: 4),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Row(
                    children: [
                      SizedBox(width: 32, child: Icon(CupertinoIcons.cloud, size: 18, color: context.novelsAccent)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(repo.name.isEmpty ? host : repo.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                            Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: error == null ? palette.secondaryText : context.novelsError)),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 44),
                        onPressed: () => showYorinMenu(context, [
                          if (check != null)
                            YorinMenuAction(label: context.l10n.novelsSourcesPassCheck, onTap: () { _checkThenRetry(check); }),
                          YorinMenuAction(label: context.l10n.novelsSourcesRemoveRepo, destructive: true, onTap: () { _removeRepo(repo); }),
                        ]),
                        child: Icon(CupertinoIcons.ellipsis, color: palette.onSurface),
                      ),
                    ],
                  ),
                ),
              );
            }(),
        ], indent: 56),
      CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerLeft,
        minimumSize: const Size(44, 44),
        onPressed: _add,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(CupertinoIcons.add_circled_solid, size: 18, color: context.novelsAccentText),
          const SizedBox(width: 6),
          Text(context.l10n.novelsSourcesAddRepo, style: IosType.subheadline.semibold.copyWith(color: context.novelsAccentText)),
        ]),
      ),
    ];
  }
}

/// WEB NOVELS or BOOK FILES.
class NovelKindBadge extends StatelessWidget {
  const NovelKindBadge({super.key, required this.bookFiles});
  final bool bookFiles;

  @override
  Widget build(BuildContext context) {
    final color = bookFiles ? const Color(0xFF9CC1FF) : context.novelsAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bookFiles ? const Color(0xFF78AAFF).withValues(alpha: 0.16) : context.novelsAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        bookFiles ? context.l10n.novelsSourcesBookFilesBadge : context.l10n.novelsSourcesWebNovelsBadge,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: color),
      ),
    );
  }
}

/// A plugin row: icon, name with its kind badge, meta, then a capsule (Get / Reinstall) or, for an installed plugin,
/// a gear that opens its settings; the row itself opens the plugin's list.
class NovelPluginRow extends ConsumerWidget {
  const NovelPluginRow({
    super.key,
    required this.name,
    required this.detail,
    this.iconUrl,
    this.bookFiles,
    this.action,
    this.busy = false,
    this.onOpen,
    this.onSettings,
    this.onAction,
    this.needsAttention = false,
    this.sourceId,
  });

  /// An installed plugin's source id: its long-press menu then has Pin and Hide from Browse (iOS `SourceBrowseChoices`).
  final int? sourceId;
  final String name;
  final String detail;
  final String? iconUrl;
  final bool? bookFiles;
  final String? action;
  final bool busy;
  final VoidCallback? onOpen;
  final VoidCallback? onSettings;
  final VoidCallback? onAction;
  final bool needsAttention;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final label = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          SourceIconView(name: name, url: iconUrl, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
                  if (bookFiles != null) ...[const SizedBox(width: 6), NovelKindBadge(bookFiles: bookFiles!)],
                ]),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption.copyWith(color: needsAttention ? context.novelsAccentText : palette.secondaryText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
      child: Row(
        children: [
          Expanded(child: onOpen == null ? label : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onOpen, child: label)),
          if (action != null) NovelCapsuleButton(title: action!, busy: busy, filled: action == context.l10n.novelsSourcesGet, onPressed: onAction),
          if (onSettings != null)
            GestureDetector(
              onTap: onSettings,
              child: Semantics(
                button: true,
                label: context.l10n.novelsSourcesSettings,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
                      child: Icon(CupertinoIcons.gear, size: 18, color: palette.onSurface),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final id = sourceId;
    if (id == null) return row;
    return YorinContextMenu(
      cornerRadius: 0,
      entries: () => sourceBrowseChoices(context, ref, ['$id']),
      child: ColoredBox(color: palette.card(dark: context.isDark), child: row),
    );
  }
}
