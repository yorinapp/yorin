/// One source's sheet (iOS `SourceSheet`): its health and the fix, Browse, Update and Share link, Pinned and Show in
/// Browse and search, where it comes from, and Remove source.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';

import '../../data/db/providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../sources/manga_source.dart';
import '../browse/browse_prefs.dart';
import '../browse/source_settings_page.dart';
import '../../sources/mihon/incognito.dart' show incognitoExtensionsProvider, setExtensionIncognito;
import '../../sources/mihon/mihon_source.dart';
import '../../sources/mihon/mihon_sources.dart' show MihonExtensions, mihonExtensionsProvider, mihonSourceInfosProvider;
import '../browse/source_sections.dart';
import '../browse/media_source_settings_page.dart' show MediaSourceSettingsPage;
import '../details/details_hooks.dart' show detailsPlatformProvider;
import '../media_library/media_source_screen.dart' show pushMediaSource;
import '../novels/browse/novel_plugin_settings_sheet.dart' show showNovelPluginSettings;
import '../novels/novels_routes.dart' show NovelRoutes, pushNovelPage;
import '../../sources/media/media_providers.dart' show installedMediaSourcesProvider;
import '../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../../sources/novel/novel_providers.dart' show installedNovelPluginsProvider;
import '../../sources/novel/novel_repo.dart' show InstalledNovelPlugin;
import 'repository_siblings.dart' show repositoryLabel;
import '../../design/widgets/yorin_alert.dart';
import 'install_queue.dart';
import 'sheet_frame.dart';
import 'source_health.dart';
import 'source_widgets.dart';
import 'sources_catalog.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Opens the sheet for [source]. [onMigrate] is kept for callers (iOS opens migration from Source health).
Future<void> showSourceSheet(BuildContext context, MangaSource source, {VoidCallback? onMigrate}) =>
    showSourcesSheet<void>(
      context,
      title: '',
      heightFactor: 0.93,
      builder: (_) => SourceSheet(source: source, onMigrate: onMigrate),
    );

/// Opens the sheet for an installed extension of any kind (iOS `SourceSheet(item:)`): a JS, Aidoku or Mihon manga
/// package, an Aniyomi extension on this device, an anime or movie script, or a book plugin.
Future<void> showInstalledSourceSheet(BuildContext context, InstalledExtensionItem item) => showSourcesSheet<void>(
      context,
      title: '',
      heightFactor: 0.93,
      builder: (_) => SourceSheet(item: item),
    );

/// How many library titles (manga, anime and movies, novels) use each source (iOS `SourcesPageModel.libraryCounts`).
final sourceLibraryCountsProvider = Provider<Map<int, int>>((ref) {
  final counts = <int, int>{};
  for (final m in ref.watch(libraryProvider).value ?? const []) {
    counts.update(m.manga.source, (n) => n + 1, ifAbsent: () => 1);
  }
  for (final m in ref.watch(mediaLibraryProvider).value ?? const []) {
    counts.update(m.media.sourceId, (n) => n + 1, ifAbsent: () => 1);
  }
  for (final n in ref.watch(novelLibraryProvider).value ?? const []) {
    counts.update(n.novel.sourceId, (c) => c + 1, ifAbsent: () => 1);
  }
  return counts;
});

/// An installed item's health line (iOS `SourcesPageModel.health(ids:facts:)`): the worst status of its sources, the
/// first failure's reason, an update, a load failure, an unverified repository.
SourceHealthLine installedHealthLine(SourceHealthState health, InstalledExtensionItem item) {
  // iOS `ids.map(status).max() ?? .unknown`, compared by severity (Healthy below Not checked yet).
  SourceHealthStatus? found;
  for (final id in item.sourceIds) {
    final status = health.status(id);
    if (found == null || status.severity > found.severity) found = status;
  }
  final worst = found ?? SourceHealthStatus.unknown;
  String? reason;
  if (worst != SourceHealthStatus.healthy && worst != SourceHealthStatus.unknown) {
    reason = item.sourceIds.map((id) => SourceHealthLogic.errorSummary(health.records[id])).nonNulls.firstOrNull;
  }
  return SourceHealthLine.of(
    status: worst,
    reason: reason,
    hasUpdate: item.hasUpdate,
    brokenReason: item.brokenReason,
    unverified: item.unverified,
    untrusted: item.isUntrusted,
  );
}

/// Swift `String.capitalized`: each word's first letter upper case, the rest lower ("MOVIES & TV" → "Movies & Tv").
String swiftCapitalized(String text) => text
    .split(' ')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

/// iOS `SourceSheet`: the icon, name and "Manga · English · v1.2"; the health card with its fix when it is failing;
/// Browse, Update and Share link; In Browse (Pinned, Show in Browse and search); Source settings; About; Remove
/// source. Built from a manga [source] (Browse) or an installed [item] of any kind (Settings › Sources, a
/// repository page).
class SourceSheet extends ConsumerWidget {
  const SourceSheet({super.key, this.source, this.item, this.onMigrate}) : assert(source != null || item != null);

  final MangaSource? source;
  final InstalledExtensionItem? item;
  final VoidCallback? onMigrate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final given = source;
    final extension = item ??
        ref.watch(installedExtensionsProvider).where((e) => given != null && e.sourceIds.contains(given.id)).firstOrNull;
    final sourceIds = extension?.sourceIds ?? [?given?.id];
    final sourceId = given?.id ?? sourceIds.firstOrNull;
    final runtime = extension?.runtime;
    final isMedia = runtime == CatalogRuntime.media || (extension?.isAnimeOnDevice ?? false);
    final isNovel = runtime == CatalogRuntime.novel;
    final mangaSource = given ?? (isMedia || isNovel || sourceId == null ? null : ref.watch(sourceByIdProvider(sourceId)));
    final name = extension?.name ?? given!.name;
    final pinnedSet = ref.watch(pinnedSourcesProvider);
    final hiddenSet = ref.watch(hiddenSourcesProvider);
    // Native pins and hides one source, not its extension: Browse's sheet is for the source that was tapped, and an
    // extension with several languages lists each of its sources (`ExtensionDetailsScreen`'s switch per source).
    final scopedIds = given != null ? [given.id] : sourceIds;
    final perSource = given == null && extension != null && extension.sourceIds.length > 1;
    final pinned = scopedIds.isNotEmpty && scopedIds.every((id) => pinnedSet.contains('$id'));
    final shown = scopedIds.isEmpty || !scopedIds.every((id) => hiddenSet.contains('$id'));
    final prefs = ref.read(sourcePrefsProvider);
    final health = ref.watch(sourceHealthProvider);
    final status = sourceId == null ? SourceHealthStatus.unknown : health.status(sourceId);
    final update = ref.watch(uniqueCatalogProvider).where((e) => extension != null && (e.id == extension.id || e.shimExtensionId == extension.id) && e.hasUpdate).firstOrNull;
    final queue = ref.watch(installQueueProvider);
    final record = sourceId == null ? null : health.records[sourceId];
    final line = extension != null
        ? installedHealthLine(health, extension)
        : SourceHealthLine.of(status: status, reason: SourceHealthLogic.errorSummary(record), hasUpdate: update != null);
    final counts = ref.watch(sourceLibraryCountsProvider);
    final libraryTitles = sourceIds.fold<int>(0, (sum, id) => sum + (counts[id] ?? 0));
    final iconData = sourceId == null ? null : ref.watch(sourceIconsProvider)[sourceId];
    final secondary = secondaryLabel(context);
    // iOS `[item.badge.capitalized, item.detail, item.version]`.
    final headerLine = [
      swiftCapitalized(extension?.badge ?? context.l10n.browseBadgeManga),
      extension?.detail ?? (given!.lang.isEmpty ? '' : languageName(given.lang)),
      extension?.version ?? '',
    ].where((p) => p.isNotEmpty).join(' · ');
    final updateState = update == null ? null : queue.stateOf(update.id);
    final updateTitle = switch (updateState) {
      null => context.l10n.browseActionUpdate,
      final s when s.isActive => context.l10n.browseUpdating,
      InstallDone() => context.l10n.browseUpdated,
      _ => context.l10n.browseActionUpdate,
    };
    final repository = extension?.repository;
    final platform = ref.read(detailsPlatformProvider);
    void browse() {
      final id = sourceId;
      if (id == null) return;
      Navigator.of(context).pop();
      if (isMedia) {
        pushMediaSource(context, id);
      } else if (isNovel) {
        pushNovelPage(context, NovelRoutes.source(id));
      } else {
        context.push(Routes.source(id));
      }
    }

    Uri? site() {
      if (isNovel) {
        final plugin = (ref.read(installedNovelPluginsProvider).value ?? const <InstalledNovelPlugin>[])
            .where((p) => p.id == sourceId)
            .firstOrNull;
        return plugin == null || plugin.site.isEmpty ? null : Uri.tryParse(plugin.site);
      }
      final website = sourceWebsite(mangaSource);
      return website?.replace(path: website.path.isEmpty ? '/' : website.path);
    }

    final headline = line.text.split(' · ').first;
    final detail = line.text.split(' · ').skip(1).join(' · ');
    final dot = line.tone == HealthTone.bad ? CupertinoColors.systemRed : CupertinoColors.systemOrange;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24).plusBottomInset(context),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              SourceIconView(
                name: name,
                size: 56,
                data: extension?.icon != null ? SourceIconData(file: extension!.icon) : iconData,
                url: extension?.iconUrl,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 3),
                    Text(headerLine, style: IosType.footnote.copyWith(color: secondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (line.tone == HealthTone.bad || line.tone == HealthTone.warn)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                color: dot.withValues(alpha: 0.12),
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Row(
                children: [
                  Icon(line.tone == HealthTone.bad ? CupertinoIcons.xmark_octagon_fill : CupertinoIcons.exclamationmark_triangle_fill, size: 22, color: dot),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(headline, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(detail, style: IosType.footnote.copyWith(color: secondary)),
                        ],
                      ],
                    ),
                  ),
                  if (line.action case final action? when action != HealthAction.update) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        switch (action) {
                          case HealthAction.retry:
                            if (mangaSource != null) ref.read(sourceHealthProvider.notifier).check(mangaSource);
                          case HealthAction.openSite:
                            // iOS: the site (`baseURL/`) in the in-app browser, and the sheet closes.
                            final url = site();
                            if (url != null && platform.canOpenWebView) {
                              Navigator.of(context).pop();
                              platform.openWebView(context, url, title: name);
                            }
                          // iOS `perform`: Sign in, Add link and Update open the source.
                          case HealthAction.signIn || HealthAction.addLink || HealthAction.update:
                            browse();
                          case HealthAction.trust:
                            if (extension != null) unawaited(confirmTrust(context, ref, extension, libraryTitles));
                        }
                      },
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                        child: Text(action.title, style: IosType.subheadline.bold.copyWith(color: palette.onPrimary)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Opacity(
                  opacity: sourceId == null ? 0.4 : 1,
                  child: SourcesPrimaryButton(label: context.l10n.browseTitle, onPressed: sourceId == null ? null : browse),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Opacity(
                  opacity: update == null || (updateState?.isActive ?? false) ? 0.4 : 1,
                  child: SourcesSecondaryButton(
                    label: updateTitle,
                    onPressed: update == null ? null : () => ref.read(installQueueProvider.notifier).enqueue([update]),
                  ),
                ),
              ),
              if (repository != null && repository.isNotEmpty && Uri.tryParse(repository) != null) ...[
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: context.l10n.browseShareLink,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => platform.share(context, text: repository),
                    child: Container(
                      width: 50,
                      height: 46,
                      decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
                      child: Icon(CupertinoIcons.share, size: 19, color: palette.onSurface),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (sourceId != null && !perSource) ...[
          SourcesSectionLabel(context.l10n.browseSheetInBrowse),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SourcesCard(
              children: [
                _ToggleRow(
                  title: context.l10n.browsePinned,
                  value: pinned,
                  onChanged: (on) {
                    for (final id in scopedIds) {
                      if (pinnedSet.contains('$id') != on) prefs.setPinned(id, on);
                    }
                  },
                ),
                _ToggleRow(
                  title: context.l10n.browseShowInBrowseAndSearch,
                  value: shown,
                  onChanged: (on) {
                    for (final id in scopedIds) {
                      prefs.setHidden(id, !on);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
        if (perSource) ...[
          SourcesSectionLabel(context.l10n.browseSheetInBrowse),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SourcesCard(
              children: [
                for (final (index, id) in extension.sourceIds.indexed)
                  _SourceRow(
                    title: _sourceTitle(extension, index, ref.watch(sourceByIdProvider(id))),
                    shown: !hiddenSet.contains('$id'),
                    pinned: pinnedSet.contains('$id'),
                    onShown: (on) => prefs.setHidden(id, !on),
                    onPinned: (on) => prefs.setPinned(id, on),
                    onSettings: () {
                      final source = ref.read(sourceByIdProvider(id));
                      if (source != null && sourceHasSettings(source)) pushSourceSettings(context, source);
                    },
                  ),
              ],
            ),
          ),
        ],
        // Native `ExtensionDetailsScreen`'s Enable all, Disable all and Clear cookies (Android only).
        if (defaultTargetPlatform == TargetPlatform.android && extension != null && (extension.sourceIds.length > 1 || extension.mihon != null))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: SourcesCard(
              children: [
                if (extension.sourceIds.length > 1) ...[
                  _ActionRow(
                    title: context.l10n.browseEnableAll,
                    onTap: () => unawaited(prefs.setKeysHidden([for (final id in extension.sourceIds) '$id'], false)),
                  ),
                  _ActionRow(
                    title: context.l10n.browseDisableAll,
                    onTap: () => unawaited(prefs.setKeysHidden([for (final id in extension.sourceIds) '$id'], true)),
                  ),
                ],
                if (extension.mihon != null)
                  _ActionRow(
                    title: context.l10n.browseClearCookies,
                    onTap: () => unawaited(clearExtensionCookies(ref.read(mihonExtensionsProvider), extension.pkg)),
                  ),
              ],
            ),
          ),
        // Native `ExtensionDetailsScreen`: the extension's incognito switch (`incognitoExtensions`).
        if (extension != null && extension.mihon != null && extension.mihon!.loaded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: SourcesCard(
              children: [
                _ToggleRow(
                  title: context.l10n.browseIncognitoExtension,
                  subtitle: context.l10n.browseIncognitoExtensionSubtitle,
                  value: ref.watch(incognitoExtensionsProvider).contains(extension.pkg),
                  onChanged: (on) => setExtensionIncognito(ref, extension.pkg, on),
                ),
              ],
            ),
          ),
        ..._settingsSection(context, ref, sourceId: sourceId, mangaSource: mangaSource, isMedia: isMedia, isNovel: isNovel, extension: extension),
        SourcesSectionLabel(context.l10n.browseSheetAbout),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                switch (repository == null || repository.isEmpty ? null : Uri.tryParse(repository)) {
                  final url? => context.l10n.browseFromRepository(repositoryLabel(url)),
                  null => context.l10n.browseInstalledFromFile,
                },
                style: IosType.subheadline.copyWith(color: secondary),
              ),
              const SizedBox(height: 6),
              if (extension?.isShared ?? false) ...[
                Text(context.l10n.browseSharedExtension, style: IosType.subheadline.copyWith(color: secondary)),
                const SizedBox(height: 6),
              ],
              Text(
                libraryTitles > 0
                    ? context.l10n.browseUsedByTitles(libraryTitles)
                    : context.l10n.browseNoTitlesUseIt,
                style: IosType.subheadline.copyWith(color: secondary),
              ),
            ],
          ),
        ),
        // Native ExtensionDetailsScreen's App info, for an extension installed as its own app.
        if (extension != null && extension.isShared)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(ref.read(mihonExtensionsProvider).appInfo(extension.pkg)),
                child: SourcesCard(
                  child: SizedBox(
                    height: 50,
                    child: Center(child: Text(context.l10n.browseAppInfo, style: IosType.body.semibold.copyWith(color: palette.primary))),
                  ),
                ),
              ),
            ),
          ),
        if (extension != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => confirmUninstall(context, ref, extension, libraryTitles, closeSheet: true),
                child: SourcesCard(
                  child: SizedBox(
                    height: 50,
                    child: Center(child: Text(context.l10n.browseRemoveSource, style: IosType.body.semibold.copyWith(color: CupertinoColors.systemRed))),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

extension on SourceSheet {
  /// iOS `settingsSection`: an extension on this device with settings gets a Settings link; a JS source shows its
  /// first two switches or pickers in the card, then "All N settings" (or "Settings" when none fit) when the card
  /// leaves something out; an anime or movie script with settings and every book plugin get a Settings link.
  List<Widget> _settingsSection(
    BuildContext context,
    WidgetRef ref, {
    required int? sourceId,
    required MangaSource? mangaSource,
    required bool isMedia,
    required bool isNovel,
    required InstalledExtensionItem? extension,
  }) {
    if (sourceId == null) return const [];
    Widget card(List<Widget> rows) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SourcesCard(children: rows),
        );
    List<Widget> linkSection(VoidCallback onTap) => [
          SourcesSectionLabel(context.l10n.browseSheetSourceSettings),
          card([_LinkRow(title: context.l10n.browseSettings, onTap: onTap)]),
        ];
    if (isNovel) {
      return linkSection(() => showNovelPluginSettings(
            context,
            ref,
            sourceId,
            onRemoved: () {
              if (context.mounted) Navigator.of(context).pop();
            },
          ));
    }
    if (isMedia) {
      // An Aniyomi extension's settings are not offered here (iOS: `app.source(id:)` holds only manga sources).
      if (extension?.isAnimeOnDevice ?? false) return const [];
      final installed = (ref.watch(installedMediaSourcesProvider).value ?? const <InstalledMediaSource>[])
          .where((s) => s.id == sourceId)
          .firstOrNull;
      if (installed == null || installed.description.settings.isEmpty) return const [];
      return linkSection(() => Navigator.of(context).push(
            YorinPageRoute<void>(builder: (_) => MediaSourceSettingsPage(sourceId: sourceId)),
          ));
    }
    final source = mangaSource;
    if (source == null) return const [];
    Widget link(String title) => _LinkRow(title: title, onTap: () => pushSourceSettings(context, source));
    if (source is MihonSource) {
      if (!source.info.configurable) return const [];
      return [SourcesSectionLabel(context.l10n.browseSheetSourceSettings), card([link(context.l10n.browseSettings)])];
    }
    final definitions = jsSourcePrefs(source);
    final store = jsSourceStore(source);
    if (definitions.isEmpty || store == null) return const [];
    final preview = definitions.where((d) => d.fitsInlineRow).take(2).toList();
    final showsAll = preview.length == definitions.length;
    return [
      SourcesSectionLabel(context.l10n.browseSheetSourceSettings),
      card([
        for (final d in preview) ConstrainedBox(constraints: const BoxConstraints(minHeight: 50), child: JsPrefRow(pref: d, store: store)),
        if (!showsAll) link(preview.isEmpty ? context.l10n.browseSettings : context.l10n.browseAllSettings(definitions.length)),
      ]),
    ];
  }
}

/// A row that opens a page: the title and a tertiary chevron, 50 high.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
              Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Name (EN)" for the source at [index] of [extension] (native `Source.toString()`).
String _sourceTitle(InstalledExtensionItem extension, int index, MangaSource? source) {
  final name = index < extension.sourceNames.length ? extension.sourceNames[index] : (source?.name ?? '');
  final lang = source?.lang ?? '';
  return lang.isEmpty ? name : '$name (${lang.toUpperCase()})';
}

/// One source of a multi-language extension: its name and language, a pin, its settings when it has some, and the
/// switch that shows it in Browse and search (native `SourceSwitchPreference`).
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.title,
    required this.shown,
    required this.pinned,
    required this.onShown,
    required this.onPinned,
    required this.onSettings,
  });
  final String title;
  final bool shown;
  final bool pinned;
  final ValueChanged<bool> onShown;
  final ValueChanged<bool> onPinned;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.only(left: 14, right: 8),
        child: Row(
          children: [
            Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(32, 32),
              onPressed: () => onPinned(!pinned),
              child: Icon(pinned ? CupertinoIcons.pin_fill : CupertinoIcons.pin, size: 18, color: pinned ? palette.primary : tertiaryLabel(context)),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(32, 32),
              onPressed: onSettings,
              child: Icon(CupertinoIcons.gear, size: 18, color: tertiaryLabel(context)),
            ),
            CupertinoSwitch(value: shown, activeTrackColor: palette.primary, onChanged: onShown),
          ],
        ),
      ),
    );
  }
}

/// A switch row of the sheet's cards: the title and the switch, 50 high.
/// A plain tappable row of a card (Android's overflow actions of the extension details).
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(title, style: IosType.body.copyWith(color: context.palette.primary)),
              ),
            ),
          ),
        ),
      );
}

/// Native `ExtensionDetailsViewModel.clearCookies`: the host removes the cookies kept for the extension's sources.
/// Nothing more is said, as native; a failure is ignored (the next request just keeps the old cookies).
Future<void> clearExtensionCookies(MihonExtensions extensions, String pkgName) async {
  try {
    await extensions.clearCookies(pkgName);
  } catch (_) {}
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({required this.title, required this.value, required this.onChanged, this.subtitle});
  final String title;
  final String? subtitle;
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
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                    if (subtitle != null) Text(subtitle!, style: IosType.footnote.copyWith(color: secondaryLabel(context))),
                  ],
                ),
              ),
            ),
            CupertinoSwitch(value: value, activeTrackColor: palette.primary, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Native `ExtensionTrustDialog`: Trust loads this version of the extension; Uninstall removes it (Android's own
/// uninstall for one installed as its own app).
Future<void> confirmTrust(BuildContext context, WidgetRef ref, InstalledExtensionItem extension, int libraryTitles) async {
  final mihon = extension.mihon;
  if (mihon == null) return;
  // Everything the answer needs is read before the dialog: the sheet or row that asked is gone by the time it
  // closes, and a disposed `ref` throws ("Using ref when a widget is about to or has been unmounted").
  final container = ProviderScope.containerOf(context, listen: false);
  final choice = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialog) => CupertinoAlertDialog(
      title: Text(context.l10n.browseUntrustedTitle),
      content: Text(context.l10n.browseUntrustedMessage),
      actions: [
        CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(dialog, false), child: Text(context.l10n.browseUninstall)),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, true), child: Text(context.l10n.browseActionTrust)),
      ],
    ),
  );
  if (choice == true) {
    await container.read(mihonExtensionsProvider).trust(mihon);
    // The host loads the extension at once; its sources and the list on this page are read again.
    container
      ..invalidate(mihonSourceInfosProvider)
      ..invalidate(mihonInstalledProvider);
  } else if (choice == false) {
    if (context.mounted) await removeExtension(context, container, extension);
  }
}

/// Removes an extension; when that fails an alert names it and says why (Android `ext_remove_failed`), instead of
/// the error vanishing. Returns whether it was removed.
Future<bool> removeExtension(BuildContext context, ProviderContainer container, InstalledExtensionItem extension) async {
  try {
    await container.read(installQueueProvider.notifier).uninstall(extension);
    return true;
  } catch (error) {
    if (context.mounted) await showRemoveFailed(context, extension.name, error);
    return false;
  }
}

/// The alert of a failed removal: the extension's name as the title, the reason below.
Future<void> showRemoveFailed(BuildContext context, String name, Object error) => showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.browseRemoveFailed(name)),
        content: Text(installErrorMessage(error)),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
      ),
    );

/// "Remove X?" with the library note, then removes the extension.
Future<void> confirmUninstall(BuildContext context, WidgetRef ref, InstalledExtensionItem extension, int libraryTitles,
    {bool closeSheet = false}) async {
  // Read before the await: the sheet's `ref` is disposed once the dialog has closed.
  final container = ProviderScope.containerOf(context, listen: false);
  // iOS `confirmationDialog` with a visible title: an action sheet.
  final confirmed = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (sheet) => CupertinoActionSheet(
      title: Text(context.l10n.browseRemoveNamed(extension.name)),
      message: Text(libraryTitles > 0
          ? context.l10n.browseTitlesUseIt(libraryTitles)
          : context.l10n.browseRemoveAddAgainLater),
      actions: [
        CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(context.l10n.browseRemoveSource)),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet, false), child: Text(context.l10n.commonCancel)),
    ),
  );
  if (confirmed != true) return;
  if (!context.mounted) return;
  final removed = await removeExtension(context, container, extension);
  if (removed && closeSheet && context.mounted) Navigator.of(context).pop();
}
