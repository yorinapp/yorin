/// Anime and Movies & TV Browse › Sources, the installed media sources part (iOS `BrowseSourcesView` for `.anime` and
/// `.moviesTV`): the sources that serve the mode (`MediaHub.sources(for:)`), grouped as Manga's are by
/// `SourceSections.make` (Last used, Pinned, then one section per language or one A to Z list), each a
/// `BrowseSourceRow` ("English", the pin, the health dot). Servers and add-ons follow it in the mode's list.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../library/anchored_menu.dart';
import '../library/library_modes.dart';
import '../media_library/media_source_screen.dart' show MediaSourceRowScreen, pushMediaSource;
import '../../domain/sources/source_rows.dart';
import '../sources/source_group_rows.dart';
import '../sources/source_health.dart';
import '../sources/source_widgets.dart';
import '../sources/sheet_frame.dart' show showSourcesSheet;
import '../sources/source_sheet.dart' show showInstalledSourceSheet, showRemoveFailed;
import '../sources/sources_catalog.dart' show CatalogRuntime, uniqueCatalogProvider, installedExtensionsProvider, mihonInstalledProvider;
import '../../sources/mihon/mihon_models.dart' show MihonSourceInfo;
import '../../sources/mihon/mihon_sources.dart' show mihonExtensionsProvider, mihonSourceInfosProvider;
import 'browse_mode_content.dart';
import 'media_source_settings_page.dart';
import 'browse_prefs.dart';
import 'source_browse_choices.dart';
import 'source_sections.dart' show languageName, makeBrowseSections, onDeviceKind;
import 'browse_section_header.dart';
import 'local_extensions_paused.dart';
import 'swipe_actions.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// iOS `MediaHub.SourceSummary.serves`: anime takes sources without types or typed anime; Movies & TV those typed
/// tv, movie(s) or series.
bool mediaSourceServes(List<String> types, LibraryMode mode) {
  final lowered = {for (final t in types) t.toLowerCase()};
  return switch (mode) {
    LibraryMode.anime => lowered.isEmpty || lowered.contains('anime'),
    LibraryMode.moviesTV => lowered.intersection(const {'tv', 'movie', 'movies', 'series'}).isNotEmpty,
    _ => false,
  };
}

/// An Aniyomi extension's source running on this device (iOS `app.localExtensions.animeSources()`): listed with the
/// anime sources as "English · Aniyomi on this iPhone", with Latest when it has one and Uninstall. Empty until the
/// on-device extension runtime overrides [onDeviceAnimeSourcesProvider].
class OnDeviceMediaSource {
  const OnDeviceMediaSource({
    required this.id,
    required this.name,
    required this.lang,
    this.iconUrl,
    this.supportsLatest = false,
    this.uninstall,
  });
  final int id;
  final String name;
  final String lang;
  final String? iconUrl;
  final bool supportsLatest;

  /// Uninstalls the extension the source belongs to.
  final Future<void> Function()? uninstall;
}

final onDeviceAnimeSourcesProvider = Provider<List<OnDeviceMediaSource>>((ref) {
  // iOS `app.localExtensions.animeSources()`: empty while "Run extensions on this iPhone" is off (the infos are).
  final infos = ref.watch(mihonSourceInfosProvider).value ?? const <MihonSourceInfo>[];
  if (infos.isEmpty) return const [];
  final icons = {for (final e in ref.watch(uniqueCatalogProvider)) if (e.runtime == CatalogRuntime.mihon) e.pkg: e.iconUrl};
  return [
    for (final info in infos)
      if (info.isAnime)
        OnDeviceMediaSource(
          id: info.id,
          name: info.name,
          lang: info.lang,
          iconUrl: icons[info.pkgName],
          supportsLatest: info.supportsLatest,
          uninstall: info.pkgName == null
              ? null
              : () async {
                  await ref.read(mihonExtensionsProvider).uninstall(info.pkgName!);
                  ref.invalidate(mihonInstalledProvider);
                },
        ),
  ];
});

/// The installed media sources that serve a mode (iOS `MediaHub.sources(for:)`), as Browse lists them; in Anime the
/// extensions on this device too.
final browseMediaSourcesProvider = Provider.family<List<MediaSourceItem>, LibraryMode>((ref, mode) {
  final installed = ref.watch(installedMediaSourcesProvider).value ?? const <InstalledMediaSource>[];
  final onDevice = mode == LibraryMode.anime ? ref.watch(onDeviceAnimeSourcesProvider) : const <OnDeviceMediaSource>[];
  final local = {for (final s in onDevice) s.id};
  return [
    for (final s in installed)
      if (mediaSourceServes(s.entry.types, mode) && !local.contains(s.id))
        MediaSourceItem(id: s.id, name: s.entry.name, lang: s.entry.lang, iconUrl: s.entry.iconUrl?.toString()),
    for (final s in onDevice)
      MediaSourceItem(
        id: s.id,
        name: s.name,
        lang: s.lang,
        iconUrl: s.iconUrl,
        supportsLatest: s.supportsLatest,
        runtime: currentL10n().browseRuntimeAniyomiOnDevice(onDeviceKind),
        uninstall: s.uninstall,
      ),
  ];
});

/// One media source as the list shows it.
class MediaSourceItem {
  const MediaSourceItem({
    required this.id,
    required this.name,
    required this.lang,
    this.iconUrl,
    this.supportsLatest = false,
    this.runtime,
    this.uninstall,
  });
  final int id;
  final String name;
  final String lang;
  final String? iconUrl;

  /// Only extensions on this device have Latest (their "latest" row).
  final bool supportsLatest;

  /// "Aniyomi on this iPhone" for an extension on this device; null for the others.
  final String? runtime;
  final Future<void> Function()? uninstall;
}

/// The installed sources of [mode] in Browse › Sources, filtered by the search field over them.
class MediaBrowseSourcesSections extends ConsumerWidget {
  const MediaBrowseSourcesSections({super.key, required this.mode, this.items, this.onOpen});
  final LibraryMode mode;

  /// The sources to list; null lists the mode's installed media sources ([browseMediaSourcesProvider]). Books passes
  /// its plugins (iOS `BrowseSourcesView.installedSources` for `.novels`).
  final List<MediaSourceItem>? items;

  /// Opens a source; null opens the media source's page. Books opens the plugin (iOS `.novelSource`), with no
  /// "Details and remove…" (`manage` is nil for novels).
  final void Function(BuildContext context, MediaSourceItem source)? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<MediaSourceItem> items = this.items ?? ref.watch(browseMediaSourcesProvider(mode));
    if (items.isEmpty) return const SizedBox.shrink();
    final pinned = ref.watch(pinnedSourcesProvider);
    final query = ref.watch(browseSourcesQueryProvider);
    final rows = watchSourceRows<MediaSourceItem>(
      ref.watch,
      items,
      idOf: (s) => s.id,
      nameOf: (s) => s.name,
      langOf: (s) => s.lang,
      hidden: ref.watch(hiddenSourcesProvider),
    );
    final sections = makeBrowseSections<MediaSourceItem>(
      [for (final row in rows) if (browseSourcesMatch(query, row.name)) row],
      pinned: pinned,
      lastUsed: ref.watch(intSettingProvider(mode == LibraryMode.novels ? BrowseKeys.lastNovel : BrowseKeys.lastMedia)),
      options: ref.watch(browseOptionsProvider),
    );
    final pause = ref.watch(localExtensionsPauseProvider);
    final pausedIds = mode == LibraryMode.anime && pause.paused ? pause.sourceIds : const <int>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final section in sections)
          SourcesSection(
            header: section.title,
            headerTrailing: browseSectionTrailing(context, ref, section),
            separatorIndent: Spacing.l + 40 + 12,
            children: [
              for (final row in section.rows)
                MediaSourceRow(
                  row: row,
                  pinned: row.isPinned(pinned),
                  paused: pausedIds.contains(row.openId),
                  onOpen: onOpen == null ? null : () => onOpen!(context, row.open),
                ),
            ],
          ),
        if (sections.any((s) => s.rows.any((r) => r.members.length > 1))) const BrowseRowsFooter(),
      ],
    );
  }
}

/// One media source (iOS `BrowseSourceRow`): its icon with the health dot, the name, the language (and "Aniyomi on
/// this iPhone" for an extension on this device, which also has the Latest pill and Uninstall). Tap opens it; a long
/// press or a swipe pins or hides it.
class MediaSourceRow extends ConsumerWidget {
  const MediaSourceRow({super.key, required this.row, this.pinned = false, this.paused = false, this.onOpen});
  final SourceGroupRow<MediaSourceItem> row;

  /// What the row opens.
  MediaSourceItem get source => row.open;
  final bool pinned;

  /// Opens the source; null opens the media source's page and offers "Details and remove…". Books passes its own
  /// (iOS `BrowseSourceRow` with `open: .novelSource` and `manage: nil`).
  final VoidCallback? onOpen;

  /// An extension on this device waiting for its runtime: dimmed, "Paused", not opened.
  final bool paused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final dot = ref.watch(sourceHealthStatusProvider(source.id)).dot;
    final prefs = ref.read(sourcePrefsProvider);
    void togglePin() => prefs.setKeysPinned(row.keys, !pinned);
    void hide() => prefs.setKeysHidden(row.keys, true);
    void open() => onOpen != null ? onOpen!() : pushMediaSource(context, source.id);
    // iOS `latestRoute` for anime: the source's "latest" row.
    final latest = source.supportsLatest && !paused;
    void openLatest() => Navigator.of(context).push(
          YorinPageRoute<void>(builder: (_) => MediaSourceRowScreen(sourceId: source.id, rowId: 'latest', title: context.l10n.browseLatest)),
        );
    final uninstall = source.uninstall == null ? null : () => _uninstall(context);
    final subtitle = [
      languageLine(context, [for (final m in row.members) m.lang]),
      if (row.ambiguous) ?source.runtime,
    ].join(' · ');
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
      child: Row(
        children: [
          Opacity(opacity: paused ? 0.5 : 1, child: SourceIconView(name: source.name, size: 40, url: source.iconUrl, dot: dot)),
          const SizedBox(width: 12),
          Expanded(
            child: ExcludeSemantics(child: Opacity(
              opacity: paused ? 0.6 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: secondaryLabel(context)),
                  ),
                ],
              ),
            )),
          ),
          if (row.members.length > 1) ...[
            const SizedBox(width: 8),
            SourceLanguageMenu<MediaSourceItem>(
              row: row,
              selectedId: row.openId,
              idOf: (s) => s.id,
              langOf: (s) => s.lang,
              pick: (member) => rememberSourceLanguage(ProviderScope.containerOf(context, listen: false), row.id, member.lang),
            ),
          ],
          if (pinned) ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.pin_fill, size: 13, color: palette.primary, semanticLabel: context.l10n.browsePinned),
          ],
          if (paused) ...[
            const SizedBox(width: 8),
            const PausedLabel(),
          ] else if (latest) ...[
            const SizedBox(width: 8),
            ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openLatest,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.14), shape: const StadiumBorder()),
                  child: Text(context.l10n.browseLatest, style: IosType.caption.semibold.copyWith(color: palette.readableAccent(palette.background))),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    // One button to VoiceOver and UI tests, as the iOS `BrowseSourceRow` (a `Button`) is.
    return Semantics(
      container: true,
      button: true,
      label: [row.name, subtitle, if (pinned) context.l10n.browsePinned, if (paused) context.l10n.browsePaused].join(', '),
      onTap: paused ? null : open,
      customSemanticsActions: {
        if (latest) CustomSemanticsAction(label: context.l10n.browseLatest): openLatest,
        CustomSemanticsAction(label: pinned ? context.l10n.browseUnpin : context.l10n.browsePin): togglePin,
        CustomSemanticsAction(label: context.l10n.browseHide): hide,
      },
      child: SwipeActionsRow(
        actions: [
          SwipeAction(label: pinned ? context.l10n.browseUnpin : context.l10n.browsePin, icon: pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin, color: palette.primary, onTap: togglePin),
          SwipeAction(label: context.l10n.browseHide, icon: CupertinoIcons.eye_slash, color: CupertinoColors.systemGrey, onTap: hide),
          if (uninstall != null)
            SwipeAction(label: context.l10n.browseUninstall, icon: CupertinoIcons.trash, color: CupertinoColors.systemRed, onTap: uninstall),
        ],
        // iOS `BrowseSourceRow.contextMenu`: Pin, Details and remove…, Uninstall (Hide is a swipe action only).
        child: YorinContextMenu(
          cornerRadius: SourcesSection.radiusFor(1),
          onTap: paused ? null : open,
          entries: () => [
            ...sourceBrowseChoices(context, ref, row.keys),
            if (onOpen == null)
              MenuAction(label: context.l10n.browseDetailsAndRemove, icon: CupertinoIcons.info_circle, onTap: () => showMediaSourceSheet(context, source.id)),
            if (uninstall != null) MenuAction(label: context.l10n.browseUninstall, icon: CupertinoIcons.trash, destructive: true, onTap: uninstall),
          ],
          child: ColoredBox(color: palette.card(dark: context.isDark), child: content),
        ),
      ),
    );
  }

  /// iOS: "Uninstall X?" as a confirmation dialog, "Titles in your library stay…".
  Future<void> _uninstall(BuildContext context) async {
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(context.l10n.browseUninstallTitle(source.name)),
        message: Text(context.l10n.browseUninstallMessage),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(context.l10n.browseUninstall)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet, false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (confirmed != true) return;
    try {
      await source.uninstall?.call();
    } catch (error) {
      if (context.mounted) await showRemoveFailed(context, source.name, error);
    }
  }
}


/// "Details and remove…" for a media source (iOS `SourceSheet` for a `.media` item): the icon, name and
/// "Media · English · v1.2"; Browse; In Browse (Pinned, Show in Browse and search); Source settings when the source
/// has some; About; Remove source.
Future<void> showMediaSourceSheet(BuildContext context, int sourceId) {
  // The one source sheet (iOS `SourceSheet`) when the source is an installed extension, Aniyomi ones included.
  final item = ProviderScope.containerOf(context, listen: false)
      .read(installedExtensionsProvider)
      .where((e) => e.sourceIds.contains(sourceId))
      .firstOrNull;
  if (item != null) return showInstalledSourceSheet(context, item);
  return showSourcesSheet<void>(
    context,
    title: '',
    heightFactor: 0.93,
    builder: (_) => MediaSourceSheet(sourceId: sourceId),
  );
}

class MediaSourceSheet extends ConsumerWidget {
  const MediaSourceSheet({super.key, required this.sourceId});
  final int sourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final installed = (ref.watch(installedMediaSourcesProvider).value ?? const <InstalledMediaSource>[])
        .where((s) => s.id == sourceId)
        .firstOrNull;
    if (installed == null) return const SizedBox.shrink();
    final entry = installed.entry;
    final pinned = ref.watch(pinnedSourcesProvider).contains('$sourceId');
    final hidden = ref.watch(hiddenSourcesProvider).contains('$sourceId');
    final prefs = ref.read(sourcePrefsProvider);
    final secondary = secondaryLabel(context);
    final hasSettings = installed.description.settings.isNotEmpty;
    final repository = entry.repository.toString();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              SourceIconView(name: entry.name, size: 56, url: entry.iconUrl?.toString()),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.name, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 3),
                    Text(
                      [context.l10n.browseMediaKind, languageName(entry.lang), if (entry.version.isNotEmpty) 'v${entry.version}'].join(' · '),
                      style: IosType.footnote.copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: SourcesPrimaryButton(
            label: context.l10n.browseTitle,
            onPressed: () {
              Navigator.of(context).pop();
              pushMediaSource(context, sourceId);
            },
          ),
        ),
        SourcesSectionLabel(context.l10n.browseSheetInBrowse),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SourcesCard(
            children: [
              _SheetToggle(title: context.l10n.browsePinned, value: pinned, onChanged: (on) => prefs.setPinned(sourceId, on)),
              _SheetToggle(title: context.l10n.browseShowInBrowseAndSearch, value: !hidden, onChanged: (on) => prefs.setHidden(sourceId, !on)),
            ],
          ),
        ),
        if (hasSettings) ...[
          SourcesSectionLabel(context.l10n.browseSheetSourceSettings),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SourcesCard(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).push(
                  YorinPageRoute<void>(builder: (_) => MediaSourceSettingsPage(sourceId: sourceId)),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        Expanded(child: Text(context.l10n.browseSettings, style: IosType.body.copyWith(color: palette.onSurface))),
                        Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        SourcesSectionLabel(context.l10n.browseSheetAbout),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(context.l10n.browseFromRepository(Uri.tryParse(repository)?.host ?? repository), style: IosType.subheadline.copyWith(color: secondary)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _remove(context, ref, entry.name),
            child: SourcesCard(
              child: SizedBox(
                height: 50,
                child: Center(child: Text(context.l10n.browseRemoveSource, style: IosType.body.semibold.copyWith(color: CupertinoColors.systemRed))),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String name) async {
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(context.l10n.browseRemoveNamed(name)),
        message: Text(context.l10n.browseRemoveAddAgainLater),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(context.l10n.browseRemoveSource)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet, false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (confirmed != true) return;
    final manager = await ref.read(mediaSourceManagerProvider.future);
    await manager.uninstall(sourceId);
    ref.invalidate(installedMediaSourcesProvider);
    if (context.mounted) Navigator.of(context).pop();
  }
}

class _SheetToggle extends StatelessWidget {
  const _SheetToggle({required this.title, required this.value, required this.onChanged});
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
            CupertinoSwitch(value: value, activeTrackColor: palette.primary, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
