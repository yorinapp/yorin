/// Browse › Manage sources (iOS `ManageSourcesView`): every repository, installed source and add-on of a kind, by
/// Manga / Anime / Movies & TV / Books. Search, counts per section, long sections and repository groups collapsed,
/// swipe or long-press to remove, Edit to remove several at once, and "Nothing added yet" with Add sources.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../sources/manga_source.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../browse/browse_prefs.dart';
import '../browse/media_browse_sources.dart' show mediaSourceServes;
import '../browse/media_source_settings_page.dart';
import '../browse/source_browse_choices.dart';
import '../browse/source_sections.dart' show languageName;
import '../browse/source_settings_page.dart' show pushSourceSettings;
import '../browse/sources_screen.dart' show BrowseSegmentedControl;
import '../browse/swipe_actions.dart';
import '../library/library_modes.dart';
import '../media_sources/sources_hub_screen.dart';
import '../stremio/data/stremio_hub.dart';
import 'install_queue.dart';
import 'manage_sources_logic.dart';
import 'migration_screens.dart';
import 'repositories.dart';
import 'sources_catalog.dart';
import 'sources_settings_screen.dart';
import 'source_widgets.dart';
import '../../design/widgets/dpad_focus.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import 'source_format_status.dart';

SourcesTab _tabOf(LibraryMode mode) => switch (mode) {
      LibraryMode.manga => SourcesTab.manga,
      LibraryMode.anime => SourcesTab.anime,
      LibraryMode.moviesTV => SourcesTab.moviesTV,
      LibraryMode.novels => SourcesTab.novels,
    };

/// The media repositories (shared by Anime and Movies & TV).
final _mediaReposProvider = FutureProvider.autoDispose((ref) async {
  ref.watch(installedMediaSourcesProvider);
  final manager = await ref.watch(mediaSourceManagerProvider.future);
  return manager.repositories();
});

/// What the page lists for [mode] (iOS `ManageSourcesStore.load`).
final manageSourcesItemsProvider = Provider.autoDispose.family<List<ManagedSourceItem>, LibraryMode>((ref, mode) {
  final tab = _tabOf(mode);
  final items = <ManagedSourceItem>[];
  for (final repo in ref.watch(repoItemsProvider)) {
    // Plugin repositories are managed with the add-ons.
    if (!repo.tabs.contains(tab) || repo.runtime == CatalogRuntime.provider) continue;
    items.add(ManagedSourceItem(
      kind: ManagedMangaRepository(repo.url),
      section: ManagedSection.repositories,
      title: repo.name.isEmpty ? ManageSourcesLogic.repositoryLabel(repo.url) : repo.name,
      subtitle: '${repo.formatLabel} · ${repo.url}',
    ));
  }
  for (final ext in ref.watch(installedExtensionsProvider)) {
    if (!ext.tabs.contains(tab)) continue;
    items.add(ManagedSourceItem(
      kind: ManagedPackage(ext.id),
      section: ManagedSection.sources,
      title: ext.name,
      subtitle: ext.isBroken
          ? ext.brokenReason!
          : [
              languageName(ext.lang),
              ext.versionName,
              if (ext.repository != null) ManageSourcesLogic.repositoryLabel(ext.repository!),
            ].join(' · '),
      repository: ext.repository,
      sourceIds: ext.sourceIds,
      isBroken: ext.isBroken,
    ));
  }
  if (mode == LibraryMode.anime || mode == LibraryMode.moviesTV) {
    for (final repo in ref.watch(_mediaReposProvider).value ?? const []) {
      final label = ManageSourcesLogic.repositoryLabel(repo.url);
      items.add(ManagedSourceItem(
        kind: ManagedMediaRepository(repo.url),
        section: ManagedSection.repositories,
        title: repo.name.isEmpty ? label : repo.name,
        subtitle: '${repo.kind == 'zangetsu' ? 'Zangetsu' : (sourceFormats[repo.kind]?.name ?? 'Yorin')} · ${repo.url}',
      ));
    }
    for (final InstalledMediaSource s in [
      ...?ref.watch(installedMediaSourcesProvider).value,
      ...?ref.watch(installedMediaOffersProvider).value,
    ]) {
      if (!mediaSourceServes(s.entry.types, mode)) continue;
      final repository = s.entry.repository.toString();
      items.add(ManagedSourceItem(
        kind: ManagedMediaSource(s.id),
        section: ManagedSection.sources,
        title: s.entry.name,
        subtitle: [
          languageName(s.entry.lang),
          'v${s.entry.version}',
          ManageSourcesLogic.repositoryLabel(repository),
        ].join(' · '),
        iconUrl: s.entry.iconUrl?.toString(),
        repository: repository,
        sourceIds: [s.id],
      ));
    }
    for (final broken in ref.watch(brokenMediaSourcesProvider)) {
      items.add(ManagedSourceItem(
        kind: ManagedMediaSource(broken.id),
        section: ManagedSection.sources,
        title: broken.name,
        subtitle: broken.reason,
        isBroken: true,
      ));
    }
    for (final addon in ref.watch(stremioHubProvider).addons) {
      items.add(ManagedSourceItem(
        kind: ManagedStremioAddon(addon.key),
        section: ManagedSection.addons,
        title: addon.name,
        subtitle: ['Stremio', addon.servesLine].where((s) => s.isNotEmpty).join(' · '),
        enabled: addon.ref.enabled,
      ));
    }
  }
  return items;
});

class ManageSourcesScreen extends ConsumerStatefulWidget {
  const ManageSourcesScreen({super.key, this.mode = LibraryMode.manga});
  final LibraryMode mode;

  @override
  ConsumerState<ManageSourcesScreen> createState() => _ManageSourcesScreenState();
}

class _ManageSourcesScreenState extends ConsumerState<ManageSourcesScreen> {
  late LibraryMode _mode = widget.mode;
  final _query = TextEditingController();
  final Set<ManagedSection> _flipped = {};
  final Set<String> _flippedGroups = {};
  bool _editing = false;
  final Set<ManagedKind> _selection = {};
  bool _removing = false;
  String? _error;

  bool get _searching => _query.text.trim().isNotEmpty;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Map<int, int> _libraryCounts() {
    final counts = <int, int>{};
    for (final m in ref.watch(libraryProvider).value ?? const []) {
      counts[m.manga.source] = (counts[m.manga.source] ?? 0) + 1;
    }
    return counts;
  }

  void _push(Widget page) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));

  /// iOS `openAddPage`: manga's Sources page, or the media Sources hub.
  void _openAdd() => _push(_mode == LibraryMode.manga ? const SourcesSettingsScreen() : const SourcesHubScreen(showsDone: false));

  /// Where tapping a row goes: its settings, or an add-on's page.
  VoidCallback? _route(ManagedSourceItem item) {
    switch (item.kind) {
      case ManagedPackage():
        if (item.isBroken || item.sourceIds.isEmpty) return null;
        final source = ref.read(sourceByIdProvider(item.sourceIds.first));
        return source == null ? null : () => pushSourceSettings(context, source);
      case ManagedMediaSource(:final id):
        if (item.isBroken) return null;
        return () => _push(MediaSourceSettingsPage(sourceId: id));
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final all = ref.watch(manageSourcesItemsProvider(_mode));
    final counts = _libraryCounts();
    final groups = ManageSourcesLogic.grouped(ManageSourcesLogic.filter(all, _query.text));
    final repositories = [for (final i in all) if (i.isRepository) i];
    final visible = <ManagedSourceItem>[];
    for (final (section, items) in groups) {
      if (section != ManagedSection.sources) {
        if (!ManageSourcesLogic.startsCollapsed(items.length, searching: _searching) != _flipped.contains(section)) visible.addAll(items);
        continue;
      }
      final sourceGroups = ManageSourcesLogic.repositoryGroups(items, repositories);
      final headerless = sourceGroups.length == 1 && sourceGroups.first.items.length <= ManageSourcesLogic.groupCollapseThreshold;
      for (final g in sourceGroups) {
        if (headerless || ManageSourcesLogic.isExpanded(g, searching: _searching, flipped: _flippedGroups)) visible.addAll(g.items);
      }
    }
    final allVisibleSelected = visible.isNotEmpty && visible.every((i) => _selection.contains(i.kind));
    final accent = palette.readableAccent(palette.background);
    Widget barText(String label, VoidCallback? onTap, {bool bold = false}) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(44, 44),
          onPressed: onTap,
          child: Text(label, style: (bold ? IosType.body.semibold : IosType.body).copyWith(color: onTap == null ? palette.secondaryText : accent)),
        );
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.browseMenuManageSources),
        leading: _editing ? barText(allVisibleSelected ? context.l10n.browseDeselectAll : context.l10n.browseSelectAllShort, () {
          setState(() {
            if (allVisibleSelected) {
              _selection.clear();
            } else {
              _selection.addAll(visible.map((i) => i.kind));
            }
          });
        }) : null,
        trailing: GlassToolbarGroup(
          children: [
            barText(_editing ? context.l10n.commonDone : context.l10n.commonEdit, all.isEmpty && !_editing ? null : () => setState(() {
              _editing = !_editing;
              _selection.clear();
            }), bold: _editing),
            if (!_editing)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: _openAdd,
                child: Icon(CupertinoIcons.add, size: 22, color: accent, semanticLabel: context.l10n.browseAddSources),
              ),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            ListView(
              padding: EdgeInsets.only(top: Spacing.s, bottom: _editing ? 96 : Spacing.xxl).plusBottomInset(context),
              children: [
                SearchFieldRow(
                  controller: _query,
                  placeholder: context.l10n.browseSearchModeSources(_mode.title.toLowerCase()),
                  onChanged: (_) => setState(() {}),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.s),
                  child: IgnorePointer(
                    ignoring: _editing,
                    child: BrowseSegmentedControl(
                      selected: LibraryMode.values.indexOf(_mode),
                      labels: [for (final m in LibraryMode.values) m.title],
                      onChanged: (i) => setState(() {
                        HapticFeedback.selectionClick();
                        _mode = LibraryMode.values[i];
                        _selection.clear();
                      }),
                    ),
                  ),
                ),
                if (_error != null)
                  GroupedSection(children: [
                    Padding(
                      padding: const EdgeInsets.all(Spacing.l),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(CupertinoIcons.exclamationmark_triangle, size: 16, color: CupertinoColors.systemRed),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed))),
                        ],
                      ),
                    ),
                  ]),
                for (final (section, items) in groups)
                  if (section == ManagedSection.sources)
                    _installedSection(items, repositories, all, counts)
                  else
                    _section(section, items, all, counts),
                if (groups.isEmpty) _empty(),
              ],
            ),
            if (_editing)
              Positioned(
                left: Spacing.l,
                right: Spacing.l,
                bottom: MediaQuery.paddingOf(context).bottom + Spacing.l,
                child: CupertinoButton(
                  color: CupertinoColors.systemRed,
                  disabledColor: CupertinoColors.systemRed.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(100),
                  onPressed: _selection.isEmpty || _removing
                      ? null
                      : () => _confirm([for (final i in all) if (_selection.contains(i.kind)) i], all, counts),
                  child: Text(
                    _selection.isEmpty ? context.l10n.browseSelectToRemove : context.l10n.browseRemoveCount(_selection.length),
                    style: IosType.body.semibold.copyWith(color: const Color(0xFFFFFFFF)),
                  ),
                ),
              ),
            if (_removing)
              const Center(child: CupertinoActivityIndicator(radius: 14)),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.xl, 60, Spacing.xl, Spacing.xl),
      child: Column(
        children: [
          Icon(CupertinoIcons.cube_box, size: 44, color: palette.secondaryText),
          const SizedBox(height: 12),
          Text(_searching ? context.l10n.browseNoResultsShort : context.l10n.browseNothingAddedYet, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          const SizedBox(height: 6),
          Text(
            _searching ? context.l10n.browseNothingMatches(_query.text) : context.l10n.browseNothingAddedMessage,
            textAlign: TextAlign.center,
            style: IosType.subheadline.copyWith(color: palette.secondaryText),
          ),
          if (!_searching) ...[
            const SizedBox(height: 14),
            CupertinoButton.filled(
              borderRadius: BorderRadius.circular(100),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              onPressed: _openAdd,
              child: Text(context.l10n.browseAddSources),
            ),
          ],
        ],
      ),
    );
  }

  Widget _countedHeader(String title, int count, {bool expanded = true, VoidCallback? onTap, TextStyle? style}) {
    final palette = context.palette;
    final header = Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: title),
              TextSpan(text: '  $count', style: TextStyle(color: palette.secondaryText.withValues(alpha: 0.7))),
            ]),
            style: style ?? IosType.footnote.copyWith(color: palette.secondaryText),
          ),
        ),
        if (onTap != null)
          AnimatedRotation(
            turns: expanded ? 0.25 : 0,
            duration: const Duration(milliseconds: 200),
            child: Icon(CupertinoIcons.chevron_right, size: 12, weight: 600, color: palette.secondaryText),
          ),
      ],
    );
    return onTap == null ? header : DpadFocus(onSelect: onTap, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: header));
  }

  Widget _section(ManagedSection section, List<ManagedSourceItem> items, List<ManagedSourceItem> all, Map<int, int> counts) {
    final expanded = ManageSourcesLogic.startsCollapsed(items.length, searching: _searching) == _flipped.contains(section);
    final footer = _footer(section);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, Spacing.l, Spacing.xl, 6),
          child: _countedHeader(section.title, items.length, expanded: expanded, onTap: () => setState(() {
            _flipped.contains(section) ? _flipped.remove(section) : _flipped.add(section);
          })),
        ),
        if (expanded) GroupedSection(separatorIndent: Spacing.l + 32 + 12, children: [for (final i in items) _row(i, all, counts)]),
        if (expanded && footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.s),
            child: Text(footer, style: IosType.footnote.copyWith(color: context.palette.secondaryText)),
          ),
      ],
    );
  }

  Widget _installedSection(List<ManagedSourceItem> items, List<ManagedSourceItem> repositories, List<ManagedSourceItem> all, Map<int, int> counts) {
    final groups = ManageSourcesLogic.repositoryGroups(items, repositories);
    final headerless = groups.length == 1 && groups.first.items.length <= ManageSourcesLogic.groupCollapseThreshold;
    final rows = <Widget>[];
    for (final g in groups) {
      final expanded = headerless || ManageSourcesLogic.isExpanded(g, searching: _searching, flipped: _flippedGroups);
      if (!headerless) {
        rows.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
          child: _countedHeader(
            g.title,
            g.items.length,
            expanded: expanded,
            style: IosType.subheadline.semibold.copyWith(color: context.palette.onSurface),
            onTap: () {
              if (_searching) return;
              setState(() => _flippedGroups.contains(g.id) ? _flippedGroups.remove(g.id) : _flippedGroups.add(g.id));
            },
          ),
        ));
      }
      if (expanded) rows.addAll([for (final i in g.items) _row(i, all, counts)]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, Spacing.l, Spacing.xl, 6),
          child: _countedHeader(ManagedSection.sources.title, items.length),
        ),
        GroupedSection(separatorIndent: Spacing.l + 32 + 12, children: rows),
      ],
    );
  }

  /// iOS `footer(_:)`.
  String? _footer(ManagedSection section) => switch ((section, _mode)) {
        (ManagedSection.repositories, LibraryMode.manga) => context.l10n.browseFooterRepoManga,
        (ManagedSection.repositories, _) => context.l10n.browseFooterRepoMedia,
        (ManagedSection.servers, LibraryMode.manga) => context.l10n.browseFooterServersManga,
        (ManagedSection.servers, _) || (ManagedSection.addons, _) => context.l10n.browseFooterShared,
        _ => null,
      };

  /// What Browse pins and hides the item by: its source ids, or a Stremio add-on's key. Repositories have none.
  List<String> _browseKeys(ManagedSourceItem item) => switch (item.kind) {
        ManagedStremioAddon(:final key) => [key],
        ManagedMangaRepository() || ManagedMediaRepository() => const [],
        _ => [for (final id in item.sourceIds) '$id'],
      };

  Widget? _toggle(ManagedSourceItem item) {
    final palette = context.palette;
    if (item.enabled case final enabled?) {
      return CupertinoSwitch(
        value: enabled,
        activeTrackColor: palette.primary,
        onChanged: (on) {
          final hub = ref.read(stremioHubProvider.notifier);
          final addon = ref.read(stremioHubProvider).addons.where((a) => a.key == (item.kind as ManagedStremioAddon).key).firstOrNull;
          if (addon != null) hub.setEnabled(addon, on);
        },
      );
    }
    // iOS: a "Shown in Browse" switch on every installed source (manga, media and book), not only extensions.
    if (item.section == ManagedSection.sources && !item.isBroken && item.sourceIds.isNotEmpty) {
      final hidden = ref.watch(hiddenSourcesProvider);
      final shown = !item.sourceIds.every((id) => hidden.contains('$id'));
      return CupertinoSwitch(
        value: shown,
        activeTrackColor: palette.primary,
        onChanged: (on) {
          final prefs = ref.read(sourcePrefsProvider);
          for (final id in item.sourceIds) {
            prefs.setHidden(id, !on);
          }
        },
      );
    }
    return null;
  }

  Widget _row(ManagedSourceItem item, List<ManagedSourceItem> all, Map<int, int> counts) {
    final palette = context.palette;
    final route = _route(item);
    final notes = ManageSourcesLogic.notes(
      item,
      libraryCount: ManageSourcesLogic.libraryCount([item], counts),
      installedCount: item.isRepository ? ManageSourcesLogic.sourcesOf(item, all).length : null,
    );
    final selected = _selection.contains(item.kind);
    final icon = item.iconUrl != null || item.section == ManagedSection.sources
        ? SourceIconView(name: item.title, size: 32, url: item.iconUrl)
        : _SectionIcon(section: item.section);
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 7),
      child: Row(
        children: [
          if (_editing) ...[
            Icon(
              selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
              size: 22,
              color: selected ? palette.primary : palette.secondaryText,
              semanticLabel: selected ? context.l10n.browseSelected : context.l10n.browseNotSelected,
            ),
            const SizedBox(width: 12),
          ],
          icon,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                const SizedBox(height: 2),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption.copyWith(color: item.isBroken ? CupertinoColors.systemOrange : palette.secondaryText),
                ),
                if (notes.isNotEmpty) Text(notes, style: IosType.caption2.semibold.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          if (!_editing) ?_toggle(item),
          if (!_editing && route != null) ...[
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
          ],
        ],
      ),
    );
    if (_editing) {
      void toggle() => setState(() => selected ? _selection.remove(item.kind) : _selection.add(item.kind));
      return DpadFocus(
        onSelect: toggle,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: toggle, child: body),
      );
    }
    final migration = _mode == LibraryMode.manga ? ManageSourcesLogic.migrationSource(item, all, counts) : null;
    return SwipeActionsRow(
      actions: [
        SwipeAction(label: context.l10n.commonRemove, icon: CupertinoIcons.trash, color: CupertinoColors.systemRed, onTap: () => _confirm([item], all, counts)),
      ],
      child: YorinContextMenu(
        onTap: route,
        entries: () => [
          if (route != null) YorinMenuAction(label: item.section == ManagedSection.servers ? context.l10n.browseOpen : context.l10n.browseSettings, icon: CupertinoIcons.gear, symbol: 'gearshape', onTap: route),
          if (!item.isBroken) ...sourceBrowseChoices(context, ref, _browseKeys(item)),
          if (item.repositoryUrl case final url?)
            YorinMenuAction(label: context.l10n.browseCopyUrl, icon: CupertinoIcons.doc_on_doc, onTap: () => Clipboard.setData(ClipboardData(text: url))),
          if (migration != null)
            YorinMenuAction(label: context.l10n.browseMigrateLibraryTitles, icon: CupertinoIcons.arrow_right_arrow_left, onTap: () => _push(MigrationMangaScreen(sourceId: migration))),
          YorinMenuAction(
            label: item.isRepository ? context.l10n.browseRemoveRepository : context.l10n.commonRemove,
            icon: CupertinoIcons.trash,
            destructive: true,
            onTap: () => _confirm([item], all, counts),
          ),
        ],
        child: ColoredBox(color: palette.card(dark: context.isDark), child: body),
      ),
    );
  }

  /// iOS `confirmationDialog`: Remove (or "Remove and its N installed sources" / "Remove, keep the sources"),
  /// "Migrate library titles first" for one manga item with library titles, and Cancel.
  Future<void> _confirm(List<ManagedSourceItem> items, List<ManagedSourceItem> all, Map<int, int> counts) async {
    final extra = ManageSourcesLogic.extraSources(items, all);
    final migration = _mode == LibraryMode.manga && items.length == 1 ? ManageSourcesLogic.migrationSource(items.first, all, counts) : null;
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(ManageSourcesLogic.title(items)),
        message: Text(ManageSourcesLogic.message(items, all, counts, manga: _mode == LibraryMode.manga)),
        actions: [
          if (extra.isEmpty)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(sheet, 'remove'),
              child: Text(items.length == 1 ? context.l10n.commonRemove : context.l10n.browseRemoveNItems(items.length)),
            )
          else ...[
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(sheet, 'all'),
              child: Text(context.l10n.browseRemoveWithSources(extra.length)),
            ),
            CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet, 'remove'), child: Text(context.l10n.browseRemoveKeepSources)),
          ],
          if (migration != null)
            CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet, 'migrate'), child: Text(context.l10n.browseMigrateFirst)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'migrate') return _push(MigrationMangaScreen(sourceId: migration!));
    await _remove(ManageSourcesLogic.removal(items, all, includeSources: choice == 'all'));
  }

  /// Removes the items in order (sources before their repositories), with a success or failure haptic.
  Future<void> _remove(List<ManagedSourceItem> plan) async {
    setState(() => _removing = true);
    final failures = <String>[];
    for (final item in plan) {
      try {
        await _removeOne(item);
      } catch (error) {
        failures.add('${item.title}: $error');
      }
    }
    if (!mounted) return;
    Haptics.play(failures.isEmpty ? HapticEvent.success : HapticEvent.failure);
    ref.invalidate(_mediaReposProvider);
    setState(() {
      _removing = false;
      _error = failures.isEmpty ? null : failures.join('\n');
      _selection.clear();
      if (ref.read(manageSourcesItemsProvider(_mode)).isEmpty) _editing = false;
    });
  }

  Future<void> _removeOne(ManagedSourceItem item) async {
    switch (item.kind) {
      case ManagedMangaRepository(:final url):
        final repo = ref.read(repoItemsProvider).where((r) => ManageSourcesLogic.sameRepository(r.url, url)).firstOrNull;
        if (repo != null) await ref.read(sourceRepositoriesProvider).remove(repo);
      case ManagedPackage(:final entryId):
        final ext = ref.read(installedExtensionsProvider).where((e) => e.id == entryId).firstOrNull;
        if (ext != null) await ref.read(installQueueProvider.notifier).uninstall(ext);
      case ManagedMediaRepository(:final url):
        final manager = await ref.read(mediaSourceManagerProvider.future);
        await manager.removeRepository(Uri.parse(url));
      case ManagedMediaSource(:final id):
        final manager = await ref.read(mediaSourceManagerProvider.future);
        await manager.uninstall(id);
        ref.invalidate(installedMediaSourcesProvider);
      case ManagedStremioAddon(:final key):
        final addon = ref.read(stremioHubProvider).addons.where((a) => a.key == key).firstOrNull;
        if (addon != null) await ref.read(stremioHubProvider.notifier).remove(addon);
    }
  }
}

/// The coloured square of an item without its own icon (iOS `SettingsIcon(systemImage:color:size: 32)`).
class _SectionIcon extends StatelessWidget {
  const _SectionIcon({required this.section});
  final ManagedSection section;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (section) {
      ManagedSection.repositories => (CupertinoIcons.list_bullet_below_rectangle, CupertinoColors.systemBlue),
      ManagedSection.sources => (CupertinoIcons.cube_box, CupertinoColors.systemOrange),
      ManagedSection.addons => (CupertinoIcons.cube_fill, CupertinoColors.systemPurple),
      ManagedSection.servers => (CupertinoIcons.device_desktop, CupertinoColors.systemTeal),
    };
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7.5)),
      child: Icon(icon, size: 19, color: const Color(0xFFFFFFFF)),
    );
  }
}
