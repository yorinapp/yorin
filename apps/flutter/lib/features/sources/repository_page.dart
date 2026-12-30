/// One repository (iOS `RepositoryPage`): its logo, link and kinds, Install all in your languages and Update, a kind
/// filter, what is installed and what is not, and Remove repository. Opened from Get more, Browse › Sources and
/// Settings › Sources.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../browse/browse_prefs.dart';
import '../browse/source_sections.dart' show languageName, sortedLanguages;
import 'install_queue.dart';
import 'repositories.dart';
import 'repository_filter.dart';
import 'repository_siblings.dart';
import 'source_sheet.dart' show showInstalledSourceSheet;
import 'source_widgets.dart';
import 'sources_catalog.dart';
import 'source_group_rows.dart' show openSourceLanguages;
import 'sources_logic.dart';
import 'sources_settings_screen.dart' show sourcesTabTint;
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/yorin_menu.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import '../../l10n/l10n.dart';

class RepositoryPage extends ConsumerStatefulWidget {
  const RepositoryPage({super.key, required this.url, this.tab});
  final String url;

  /// The kind the page opens filtered to (the mode Browse was in, or the Settings section); null lists every kind.
  final SourcesTab? tab;

  @override
  ConsumerState<RepositoryPage> createState() => _RepositoryPageState();
}

/// The kind filter's "All" choice ([SourcesTab] has none).
enum _All { all }

class _RepositoryPageState extends ConsumerState<RepositoryPage> {
  late SourcesTab? _filter = widget.tab;
  final _query = TextEditingController();
  RepositoryFilter _narrow = const RepositoryFilter();

  // Memoized derivations: the page only recomputes what its inputs changed (the Keiyoushi repository has 1,500+).
  Object? _catalogKey;
  String? _urlKey;
  List<CatalogEntry> _items = const [];
  List<(SourcesTab, int)> _kinds = const [];
  Object? _baseKey;
  RepoLists _base = const RepoLists();
  RepoLists _yoursLists = const RepoLists();
  Object? _listsKey;
  RepoLists _lists = const RepoLists();
  List<CatalogEntry> _ofKind = const [];

  String get _link => widget.url.replaceFirst('https://', '').replaceFirst('http://', '');

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _setNarrow(RepositoryFilter next) => setState(() => _narrow = next);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // Native RepositoryPage: the repository and its items are matched by `SourcesPageModel.key`.
    final key = SourcesLogic.repositoryKey(widget.url);
    final repo = ref.watch(repoItemsProvider).where((r) => SourcesLogic.repositoryKey(r.url) == key).firstOrNull;
    final catalog = ref.watch(catalogProvider);
    if (!identical(catalog, _catalogKey) || key != _urlKey) {
      _catalogKey = catalog;
      _urlKey = key;
      _items = [
        for (final e in catalog)
          if (SourcesLogic.repositoryKey(e.repository) == key) e,
      ];
      _kinds = SourcesLogic.kinds(_items);
      _baseKey = null;
      _listsKey = null;
    }
    final items = _items;
    final installedList = ref.watch(installedExtensionsProvider);
    final installedVersions = {for (final e in installedList) e.id: e.version};
    final installedById = {for (final e in installedList) e.id: e};
    final languages = ref.watch(filterLanguagesProvider);
    final kinds = _kinds;
    // A kind the repository does not have falls back to All.
    final active = kinds.any((k) => k.$1 == _filter) ? _filter : null;
    final baseKey = (active, _narrow.language, languages, _items);
    if (_baseKey != baseKey) {
      _baseKey = baseKey;
      final every = {for (final e in items) SourcesLogic.languageKey(e.lang)};
      _base = SourcesLogic.lists(items, tab: active, languages: _narrow.languagesForLists(languages, every));
      _yoursLists = _narrow.language.isYours ? _base : SourcesLogic.lists(items, tab: active, languages: languages);
      _ofKind = [for (final i in items) if (active == null || i.tabs.contains(active)) i];
      _listsKey = null;
    }
    final listsKey = (_baseKey, _narrow);
    if (_listsKey != listsKey) {
      _listsKey = listsKey;
      _lists = _narrow.apply(_base);
    }
    final lists = _lists;
    final notifier = ref.read(installQueueProvider.notifier);
    final name = repo?.name ?? (Uri.tryParse(widget.url) == null ? widget.url : repositoryLabel(Uri.parse(widget.url)));
    final secondary = secondaryLabel(context);
    final l10n = context.l10n;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(backgroundColor: palette.background.withValues(alpha: 0.92), border: null),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  // iOS `.searchable(prompt: "Search extensions")`.
                  SearchFieldRow(
                    controller: _query,
                    placeholder: l10n.browseRepoSearchPrompt,
                    onChanged: (text) => _setNarrow(_narrow.copyWith(query: text)),
                  ),
                  _header(context, name, kinds, repo),
                  _actions(context, _yoursLists, languages, notifier),
                  if (kinds.length > 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                      child: CupertinoSlidingSegmentedControl<Object>(
                        groupValue: active ?? _All.all,
                        onValueChanged: (value) => setState(() => _filter = value is SourcesTab ? value : null),
                        children: {_All.all: Text(l10n.browseAllCount(items.length)), for (final (tab, count) in kinds) tab: Text('${tab.title} $count')},
                      ),
                    ),
                  if (items.isNotEmpty) _chips(context, _ofKind, languages),
                  if (lists.installed.isNotEmpty) SourcesSectionLabel(l10n.browseInstalledHeader(lists.installed.length)),
                ],
              ),
            ),
            if (lists.installed.isNotEmpty)
              _cardSliver(
                lists.installed.length,
                (context, i) {
                  final e = lists.installed[i];
                  return _row(
                    context,
                    e,
                    // iOS `onTapGesture { detail = current }`: the source's sheet.
                    onTap: installedById[e.id] == null ? null : () => showInstalledSourceSheet(context, installedById[e.id]!),
                    subtitle: SourcesLogic.versionLine(e, installedVersion: installedVersions[e.id]),
                    trailing: e.hasUpdate
                        ? _GetControl(id: e.id, title: l10n.browseActionUpdate, onPressed: () => notifier.enqueue([e]))
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.checkmark, size: 13, weight: 700, color: secondary),
                              const SizedBox(width: 4),
                              Text(l10n.browseInstalled, style: IosType.footnote.semibold.copyWith(color: secondary)),
                            ],
                          ),
                  );
                },
              ),
            if (lists.notInstalled.isNotEmpty) ...[
              SliverToBoxAdapter(child: SourcesSectionLabel(l10n.browseNotInstalledHeader(lists.notInstalled.length))),
              _cardSliver(
                lists.notInstalled.length,
                (context, i) {
                  final e = lists.notInstalled[i];
                  return _row(
                    context,
                    e,
                    dimmed: true,
                    subtitle: '${languageName(e.lang)}${e.nsfw ? ' · 18+' : ''}${e.unverified ? ' · ${l10n.browseUnverified}' : ''}',
                    warn: e.unverified,
                    trailing: _GetControl(id: e.id, onPressed: () => e.unverified ? _confirmUnverified([e]) : notifier.enqueue([e])),
                  );
                },
              ),
            ] else if (items.isEmpty && repo != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(l10n.browseRepoNoSourcesYet, style: IosType.subheadline.copyWith(color: secondary)),
                ),
              ),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  if (lists.installed.isEmpty && lists.notInstalled.isEmpty && items.isNotEmpty)
                    _emptyResult(context, hiddenByLanguage: _narrow.language.isYours && _ofKind.isNotEmpty),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => openSourceLanguages(context),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(l10n.browseOnlyYourLanguages, style: IosType.footnote.copyWith(color: secondary)),
                      ),
                    ),
                  ),
                  // iOS `removeSection` is always there; without a stored repository the confirmation does nothing.
                  _remove(context, name, repo),
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One lazy card: rows built as they scroll in, the first and last rounded.
  Widget _cardSliver(int count, Widget Function(BuildContext, int) row) {
    final cardColor = context.palette.card(dark: context.isDark);
    const r = SourcesCard.radius;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.builder(
        itemCount: count,
        itemBuilder: (context, i) {
          final shape = RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(i == 0 ? r : 0),
              bottom: Radius.circular(i == count - 1 ? r : 0),
            ),
          );
          return ClipPath(
            clipper: ShapeBorderClipper(shape: shape),
            child: ColoredBox(
              color: cardColor,
              child: Column(children: [if (i > 0) const SourcesDivider(), row(context, i)]),
            ),
          );
        },
      ),
    );
  }

  String _statusTitle(BuildContext context, RepositoryStatus status) => switch (status) {
        RepositoryStatus.all => context.l10n.browseRepoStatusAll,
        RepositoryStatus.installed => context.l10n.browseInstalled,
        RepositoryStatus.updates => context.l10n.browseRepoStatusUpdates,
        RepositoryStatus.notInstalled => context.l10n.browseRepoStatusNotInstalled,
      };

  /// iOS `chips(ofKind:yours:)`: Status and Language menus and the 18+ toggle.
  Widget _chips(BuildContext context, List<CatalogEntry> ofKind, Set<String> yours) {
    final l10n = context.l10n;
    final counts = <String, int>{};
    for (final item in ofKind) {
      counts.update(SourcesLogic.languageKey(item.lang), (n) => n + 1, ifAbsent: () => 1);
    }
    final codes = sortedLanguages(counts.keys);
    final language = _narrow.language;
    final languageTitle = switch (language.kind) {
      RepositoryLanguageKind.yours => l10n.browseRepoYourLanguages,
      RepositoryLanguageKind.all => l10n.browseRepoAllLanguagesChip,
      RepositoryLanguageKind.only => languageName(language.code!),
    };
    final statusTitle = _statusTitle(context, _narrow.status);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Builder(
              builder: (chip) => Semantics(
                label: l10n.browseRepoStatusLabel(statusTitle),
                button: true,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showYorinMenu(chip, [
                    for (final status in RepositoryStatus.values)
                      YorinMenuAction(
                        label: _statusTitle(chip, status),
                        selected: _narrow.status == status,
                        onTap: () => _setNarrow(_narrow.copyWith(status: status)),
                      ),
                  ]),
                  child: RepositoryFilterChip(title: statusTitle, menu: true, active: _narrow.status != RepositoryStatus.all),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Builder(
              builder: (chip) => Semantics(
                label: l10n.browseRepoLanguageLabel(languageTitle),
                button: true,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showYorinMenu(chip, [
                    YorinMenuAction(
                      label: l10n.browseRepoYourLanguages,
                      selected: language.isYours,
                      onTap: () => _setNarrow(_narrow.copyWith(language: const RepositoryLanguage.yours())),
                    ),
                    YorinMenuAction(
                      label: l10n.browseRepoAllLanguagesCount(ofKind.length),
                      selected: language.kind == RepositoryLanguageKind.all,
                      onTap: () => _setNarrow(_narrow.copyWith(language: const RepositoryLanguage.all())),
                    ),
                    for (final code in codes)
                      YorinMenuAction(
                        label: l10n.browseRepoLanguageCount(languageName(code), counts[code] ?? 0),
                        selected: language.kind == RepositoryLanguageKind.only && language.code == code,
                        onTap: () => _setNarrow(_narrow.copyWith(language: RepositoryLanguage.only(code))),
                      ),
                    const YorinMenuDivider(),
                    YorinMenuAction(
                      label: l10n.browseRepoChooseYourLanguages,
                      icon: CupertinoIcons.globe,
                      onTap: () => openSourceLanguages(context),
                    ),
                  ]),
                  child: RepositoryFilterChip(title: languageTitle, menu: true, active: !language.isYours),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              label: _narrow.showsAdult ? l10n.browseRepoAdultShown : l10n.browseRepoAdultHidden,
              button: true,
              toggled: _narrow.showsAdult,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _setNarrow(_narrow.copyWith(showsAdult: !_narrow.showsAdult));
                },
                child: RepositoryFilterChip(
                  title: '18+',
                  icon: _narrow.showsAdult ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                  active: _narrow.showsAdult,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyResult(BuildContext context, {required bool hiddenByLanguage}) {
    final l10n = context.l10n;
    final secondary = secondaryLabel(context);
    final byLanguage = hiddenByLanguage && _narrow.query.isEmpty && _narrow.status == RepositoryStatus.all;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          Text(byLanguage ? l10n.browseRepoNothingInLanguages : l10n.browseRepoNoMatch, style: IosType.subheadline.copyWith(color: secondary)),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () {
              if (byLanguage) {
                _setNarrow(_narrow.copyWith(language: const RepositoryLanguage.all()));
              } else {
                _query.clear();
                _setNarrow(const RepositoryFilter());
              }
            },
            child: Text(
              byLanguage ? l10n.browseRepoShowAllLanguages : l10n.browseRepoClearFilters,
              style: IosType.subheadline.semibold.copyWith(color: context.palette.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String name, List<(SourcesTab, int)> kinds, RepoItem? repo) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        children: [
          SourceIconView(name: name, size: 64),
          const SizedBox(height: 6),
          Text(
            name,
            textAlign: TextAlign.center,
            style: IosType.title2.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface),
          ),
          const SizedBox(height: 6),
          Text(
            _link,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosType.footnote.copyWith(color: secondaryLabel(context)),
          ),
          if (kinds.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final (tab, count) in kinds)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: ShapeDecoration(color: _kindTint(context, tab).withValues(alpha: 0.16), shape: const StadiumBorder()),
                    child: Text(
                      '${tab.title.toUpperCase()} $count',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: _kindText(context, tab)),
                    ),
                  ),
              ],
            ),
          ],
          if (repo?.signed == false) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 12, color: CupertinoColors.systemOrange),
                const SizedBox(width: 4),
                Text(context.l10n.browseUnverifiedRepository, style: IosType.caption.semibold.copyWith(color: CupertinoColors.systemOrange)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static Color _kindTint(BuildContext context, SourcesTab tab) => switch (tab) {
        SourcesTab.manga => context.palette.primary,
        SourcesTab.anime || SourcesTab.moviesTV => sourcesTabTint(context, tab),
        SourcesTab.novels => context.isDark ? YorinColors.novelsAccent : YorinColors.novelsAccentTextLight,
      };

  static Color _kindText(BuildContext context, SourcesTab tab) =>
      tab == SourcesTab.manga ? context.palette.readableAccent(context.palette.background) : _kindTint(context, tab);

  Widget _actions(BuildContext context, RepoLists lists, Set<String> languages, InstallQueueNotifier notifier) {
    final missing = lists.notInstalled;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: SourcesPrimaryButton(
              label: SourcesLogic.installAllTitle(missing.length, languages),
              onPressed: missing.isEmpty ? null : () => missing.any((e) => e.unverified) ? _confirmUnverified(missing) : notifier.enqueue(missing),
            ),
          ),
          if (lists.updates.isNotEmpty) ...[
            const SizedBox(width: 10),
            IntrinsicWidth(
              child: SourcesSecondaryButton(label: context.l10n.browseUpdateCount(lists.updates.length), onPressed: () => notifier.enqueue(lists.updates)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    CatalogEntry e, {
    required String subtitle,
    required Widget trailing,
    bool dimmed = false,
    bool warn = false,
    VoidCallback? onTap,
  }) {
    final palette = context.palette;
    final icon = SourceIconView(name: e.name, size: 40, url: e.iconUrl);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            dimmed ? Opacity(opacity: 0.9, child: icon) : icon,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.body.semibold.copyWith(color: palette.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: warn ? CupertinoColors.systemOrange : secondaryLabel(context)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
    return onTap == null ? row : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
  }

  Widget _remove(BuildContext context, String name, RepoItem? repo) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _confirmRemoval(name, repo),
                child: SourcesCard(
                  child: SizedBox(
                    height: 50,
                    child: Center(
                      child: Text(context.l10n.browseRemoveRepository, style: IosType.body.semibold.copyWith(color: CupertinoColors.systemRed)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(context.l10n.browseInstalledStay, style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }

  /// iOS `confirmationDialog("Remove <name>?")`.
  Future<void> _confirmRemoval(String name, RepoItem? repo) async {
    final remove = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(context.l10n.browseRemoveNameQuestion(name)),
        message: Text(context.l10n.browseInstalledStay),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.of(sheet).pop(true), child: Text(context.l10n.browseRemoveRepository)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (remove != true || !mounted || repo == null) return;
    final navigator = Navigator.of(context);
    await ref.read(sourceRepositoriesProvider).remove(repo);
    if (navigator.canPop()) navigator.pop();
  }

  /// iOS "Install unverified sources?".
  Future<void> _confirmUnverified(List<CatalogEntry> entries) async {
    final install = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.browseInstallUnverifiedSources),
        content: Text(context.l10n.browseInstallUnverifiedSourcesMessage),
        // SwiftUI puts the `.cancel` button first (left) in a two-button alert.
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(dialog).pop(false), child: Text(dialog.l10n.commonCancel)),
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(true), child: Text(dialog.l10n.browseInstall)),
        ],
      ),
    );
    if (install == true) ref.read(installQueueProvider.notifier).enqueue(entries);
  }
}

/// A row's Install/Update control: reads only its own extension's install state, so a running install rebuilds one row.
class _GetControl extends ConsumerWidget {
  const _GetControl({required this.id, this.title, required this.onPressed});
  final String id;
  final String? title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      SourceGetControl(state: ref.watch(installQueueProvider.select((s) => s.stateOf(id))), title: title, onPressed: onPressed);
}

/// iOS `FilterChip`: a capsule for the repository page's filters with a label, an optional icon and chevron, filled
/// when it narrows the list. The hit area is 44 points tall.
class RepositoryFilterChip extends StatelessWidget {
  const RepositoryFilterChip({super.key, required this.title, this.icon, this.menu = false, this.active = false});
  final String title;
  final IconData? icon;
  final bool menu;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = active ? palette.onPrimary : palette.readableAccent(palette.background);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: active ? palette.primary : palette.primary.withValues(alpha: 0.14),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 12, weight: 600, color: color), const SizedBox(width: 4)],
              Text(title, maxLines: 1, style: IosType.subheadline.semibold.copyWith(color: color)),
              if (menu) ...[const SizedBox(width: 4), Icon(CupertinoIcons.chevron_down, size: 9, weight: 700, color: color)],
            ],
          ),
        ),
      ),
    );
  }
}
