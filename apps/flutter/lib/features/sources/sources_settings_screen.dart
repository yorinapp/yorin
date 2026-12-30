/// Settings › Sources (iOS `SettingsSourcesPage`): where each type of title comes from. A section per mode that is
/// on (Manga, Anime, Movies & TV, Books) with, in one card, its repositories, servers and add-ons and where to add
/// one, then "For every type": languages, source health and migration. With a query the page lists every source,
/// installed and not. Other features add their server blocks to a section through [sourcesTabExtrasProvider].
library;

import '../cloudstream_companion/companion_ui.dart' show CloudStreamBanner, CloudStreamUpdateGate;
import 'dart:async';
import 'dart:io' show File;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../domain/media/cloudstream_anime.dart' show CloudStreamModes;
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/haptics.dart';
import '../account/account_controller.dart' show accountControllerProvider;
import '../account/account_settings_screen.dart' show AccountSettingsScreen;
import '../browse/browse_prefs.dart';
import '../browse/browse_sources_empty.dart' show sourcesAccountSetupProvider;
import '../browse/source_sections.dart';
import '../library/library_modes.dart';
import '../media_providers/nuvio_plugins.dart' show NuvioRepoState;
import '../novels/books/book_servers.dart' show bookServerStoreProvider;
import '../media_providers/providers.dart' show nuvioPluginsProvider, nuvioReposProvider;
import '../stremio/core/anime_stremio.dart' show AnimeStremio;
import '../stremio/data/stremio_hub.dart'
    show
        InstalledStremioAddon,
        stremioAddonExtensionTypesProvider,
        stremioAddonIconProvider,
        stremioAddonOwnerProvider,
        stremioAddonRepoNameProvider,
        stremioCloudStreamReposProvider,
        stremioHealthId,
        stremioHubProvider,
        stremioLocalAddonsProvider;
import '../stremio/ui/addons_ui.dart' show StremioAddonLogo, StremioAddonPage;
import '../stremio/ui/stremio_nav.dart' show pushStremioPage;
import 'install_permission_banner.dart';
import 'add_source_sheet.dart';
import 'install_queue.dart';
import 'migration_screens.dart';
import 'on_this_device.dart';
import '../../sources/mihon/mihon_sources.dart' show mihonSupportedProvider;
import 'repositories.dart' show sourceRepositoriesProvider;
import 'repository_page.dart';
import 'repository_siblings.dart' show repositoryLabel;
import '../../sources/runtime/aix/aix_sources.dart' show aixInstalledProvider;
import 'sheet_frame.dart';
import 'source_health.dart';
import 'installed_extensions_group.dart';
import 'source_sheet.dart' show installedHealthLine, showInstalledSourceSheet;
import 'source_health_screen.dart';
import 'source_widgets.dart';
import 'sources_catalog.dart';
import 'source_group_rows.dart' show openSourceLanguages;
import 'sources_logic.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/bottom_inset.dart';
import '../servers/yorin_server_screens.dart' show YorinServerConnectScreen;
import '../servers/cloudstream_repo_page.dart' show CloudStreamRepoTarget, confirmCloudStreamRepoRemoval, openCloudStreamRepo;
import '../media_providers/ui/nuvio_plugins_screen.dart' show NuvioPluginsScreen;
import '../../sources/runtime/yorin_server/cloudstream_repo_logic.dart' show CloudStreamRepoLogic;
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Rows other features put in a type's section (servers, catalogs): Anime and Movies & TV get Jellyfin and shares;
/// Manga gets Suwayomi and Yorin servers; Books get the plugin list.
final sourcesTabExtrasProvider = Provider<Map<SourcesTab, List<WidgetBuilder>>>((ref) => const {});

/// A saved server or catalog, listed in its types' cards under SERVERS (CATALOGS for Books), between the extension
/// repositories and the add-ons (iOS `SourcesPageModel.serverItems` and `SettingsSourcesPage.serverRow`).
class SourcesServerItem {
  const SourcesServerItem({
    required this.id,
    required this.tabs,
    required this.name,
    required this.tag,
    required this.detail,
    this.health = SourceHealthLine.none,
    required this.open,
    this.remove,
  });

  final String id;
  final Set<SourcesTab> tabs;
  final String name;

  /// SUWAYOMI, JELLYFIN, FOLDER or OPDS (iOS `serverTag`).
  final String tag;
  final String detail;

  /// The health words after the detail ("Paused", "Signed out", "Not loading · …") and the dot's tone (iOS
  /// `SourceListItem.health`).
  final SourceHealthLine health;
  final void Function(BuildContext context) open;

  /// The row's long-press "Remove server" (iOS `removeServerMenu`); null for none.
  final void Function(BuildContext context, WidgetRef ref)? remove;
}

/// Every saved server, for the SERVERS groups. The servers feature overrides it.
final sourcesServerItemsProvider = Provider<List<SourcesServerItem>>((ref) => const []);

SourcesTab sourcesTabOf(LibraryMode mode) => switch (mode) {
  LibraryMode.manga => SourcesTab.manga,
  LibraryMode.anime => SourcesTab.anime,
  LibraryMode.moviesTV => SourcesTab.moviesTV,
  LibraryMode.novels => SourcesTab.novels,
};

/// iOS `AvailableItem.badge`.
String sourceBadge(CatalogEntry entry) => switch (entry.runtime) {
  CatalogRuntime.novel => currentL10n().browseBadgeNovel,
  CatalogRuntime.provider => currentL10n().browseBadgePlugin,
  CatalogRuntime.media => entry.tabs.contains(SourcesTab.anime) ? currentL10n().browseBadgeAnime : currentL10n().browseBadgeMoviesTV,
  CatalogRuntime.mihon => entry.tabs.contains(SourcesTab.anime) ? currentL10n().browseBadgeAnime : currentL10n().browseBadgeManga,
  CatalogRuntime.js || CatalogRuntime.aidoku => currentL10n().browseBadgeManga,
  CatalogRuntime.hosted => entry.tabs.contains(SourcesTab.novels) ? currentL10n().browseBadgeNovel : currentL10n().browseBadgeManga,
};

/// An add-on of a type's ADD-ONS group (iOS `addonItems`): a Stremio add-on, a Nuvio or SkyStream repository, or a
/// CloudStream repository on a Yorin server.
class SourcesAddonItem {
  const SourcesAddonItem({
    required this.id,
    required this.name,
    required this.detail,
    required this.badge,
    required this.tabs,
    this.addon,
    this.pluginRepo,
    this.cloudStreamRepo,
    this.iconUrl,
    this.group,
    this.paused = false,
  });
  final String id;
  final String name;
  final String detail;
  final String badge;
  final Set<SourcesTab> tabs;
  final InstalledStremioAddon? addon;
  final NuvioRepoState? pluginRepo;

  /// A CloudStream repository on a Yorin server (iOS `.cloudStreamRepo(serverID:url:)`).
  final ({int serverId, String url})? cloudStreamRepo;

  /// The logo: a CloudStream add-on's repository icon, else the manifest's.
  final String? iconUrl;

  /// A header the page lists it under (a CloudStream repository's name), null for the plain Add-ons list.
  final String? group;

  /// Its Yorin server isn't answering.
  final bool paused;

  /// A plugin or CloudStream repository: listed under Repositories, apart from the sources it provides.
  bool get isRepository => pluginRepo != null || cloudStreamRepo != null;
}

/// Sources first (add-ons, CloudStream ones under their repository's name), then the repositories apart (iOS
/// `addonSections` and `addonBlock`).
({List<T> plain, List<({String name, List<T> items})> groups, List<T> repos}) splitAddonItems<T>(
  List<T> items, {
  required SourcesAddonItem Function(T) item,
}) {
  final split = CloudStreamRepoLogic.grouped(
    [for (final i in items) if (!item(i).isRepository) i],
    group: (i) => item(i).group,
    isLead: (_) => false,
  );
  return (plain: split.plain, groups: split.groups, repos: [for (final i in items) if (item(i).isRepository) i]);
}

/// Opens a repository item: a CloudStream one's page, or the Nuvio and SkyStream plugins.
void openAddonRepository(BuildContext context, SourcesAddonItem item) {
  final cs = item.cloudStreamRepo;
  if (cs != null) {
    openCloudStreamRepo(context, serverId: cs.serverId, url: cs.url);
  } else {
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const NuvioPluginsScreen()));
  }
}

/// "Remove repository" on a CloudStream repository's row (long press): asks first, as iOS `cloudStreamRepoRemoval`.
Future<void> showCloudStreamRepoRowMenu(BuildContext context, WidgetRef ref, SourcesAddonItem item) async {
  final cs = item.cloudStreamRepo;
  if (cs == null) return;
  await showYorinMenu(context, [
    YorinMenuAction(
      label: context.l10n.browseRemoveRepository,
      icon: CupertinoIcons.trash,
      symbol: 'trash',
      destructive: true,
      onTap: () => confirmCloudStreamRepoRemoval(
        context,
        ref,
        CloudStreamRepoTarget(serverId: cs.serverId, url: cs.url, name: item.name),
      ),
    ),
  ]);
}

/// Settings › Sources: a Nuvio or SkyStream repository's long press removes it (iOS `addonRow`'s context menu, which
/// calls `model.remove` at once).
Future<void> showPluginRepoRowMenu(BuildContext context, WidgetRef ref, SourcesAddonItem item) async {
  final repo = item.pluginRepo;
  if (repo == null) return;
  await showYorinMenu(context, [
    YorinMenuAction(
      label: context.l10n.browseRemoveRepository,
      icon: CupertinoIcons.trash,
      symbol: 'trash',
      destructive: true,
      onTap: () => ref.read(nuvioPluginsProvider).value?.remove(repo.url),
    ),
  ]);
}

/// Every add-on, with the tabs it is listed in: Anime takes only the Stremio add-ons that answer anime ids (iOS
/// `SourcesLogic.addonTabs(servesAnime:)`); plugin repositories are in both.
final sourcesAddonItemsProvider = Provider<List<SourcesAddonItem>>((ref) {
  final hub = ref.watch(stremioHubProvider);
  final plugins = ref.watch(nuvioPluginsProvider).value;
  // Aniyomi extensions on this device are listed once, as installed Anime sources (iOS `addonItems` drops
  // `LocalAniyomiAddons.isLocal`); their add-on form only feeds Discover.
  final local = {for (final a in ref.watch(stremioLocalAddonsProvider)) a.manifestUrl};
  return [
    for (final addon in hub.addons)
      if (!local.contains(addon.key))
        () {
          final owner = ref.watch(stremioAddonOwnerProvider(addon.key));
          return SourcesAddonItem(
            id: 'addon:${addon.key}',
            name: addon.name,
            detail: addon.servesLine,
            badge: owner == null ? 'STREMIO' : 'CLOUDSTREAM',
            tabs: () {
              final servesAnime = AnimeStremio.usedForAnime(addon.manifest);
              final types = ref.watch(stremioAddonExtensionTypesProvider(addon.key));
              return {
                if (CloudStreamModes.addonListed(anime: true, servesAnime: servesAnime, types: types)) SourcesTab.anime,
                if (CloudStreamModes.addonListed(anime: false, servesAnime: servesAnime, types: types)) SourcesTab.moviesTV,
              };
            }(),
            addon: addon,
            iconUrl: ref.watch(stremioAddonIconProvider(addon.key)) ?? addon.manifest.logo,
            group: owner == null ? null : ref.watch(stremioAddonRepoNameProvider(addon.key)),
            paused: owner?.isPaused ?? false,
          );
        }(),
    for (final repo in ref.watch(nuvioReposProvider).value ?? const <NuvioRepoState>[])
      () {
        final manifest = plugins?.manifest(repo);
        final count = repo.providers.where((p) => p.enabled).length;
        final url = Uri.tryParse(repo.url);
        return SourcesAddonItem(
          id: 'plugins:${repo.url}',
          name: manifest?.name ?? (url == null ? repo.url : repositoryLabel(url)),
          detail: currentL10n().browseCountProviders(count),
          badge: manifest?.isSkyStream == true ? 'SKYSTREAM' : 'NUVIO',
          tabs: const {SourcesTab.anime, SourcesTab.moviesTV},
          pluginRepo: repo,
        );
      }(),
    // iOS `SourcesPageModel.addonItems`: each Yorin server's CloudStream repositories.
    for (final repo in ref.watch(stremioCloudStreamReposProvider))
      SourcesAddonItem(
        id: 'cloudstream:${repo.serverId}:${repo.url}',
        name: repo.name,
        detail: repo.updates > 0
            ? currentL10n().browseInstalledOfWithUpdates(repo.installed, repo.total, currentL10n().browseUpdatesCount(repo.updates))
            : currentL10n().browseInstalledOf(repo.installed, repo.total),
        badge: 'CLOUDSTREAM',
        tabs: const {SourcesTab.anime, SourcesTab.moviesTV},
        cloudStreamRepo: (serverId: repo.serverId, url: repo.url),
        group: repo.name,
        paused: repo.paused,
      ),
  ];
});

class SourcesSettingsScreen extends ConsumerStatefulWidget {
  const SourcesSettingsScreen({super.key, this.onOpenAccount, this.jump, this.query = '', this.showsDone = false});

  /// Opens the Yorin account page; the row is left out without it.
  final VoidCallback? onOpenAccount;

  /// The type to scroll to when the page opens (iOS `jump:`).
  final SourcesTab? jump;

  /// Opens the page searched for this.
  final String query;

  /// In a sheet (onboarding) it has Done; pushed, Back.
  final bool showsDone;

  @override
  ConsumerState<SourcesSettingsScreen> createState() => _SourcesSettingsScreenState();
}

class _SourcesSettingsScreenState extends ConsumerState<SourcesSettingsScreen> {
  late final _query = TextEditingController(text: widget.query);
  final _keys = {for (final t in SourcesTab.values) t: GlobalKey()};
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    final jump = widget.jump;
    if (jump != null) {
      // iOS waits 300 ms, then scrolls the type's section to the top (not for the first type).
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        final tabs = [for (final m in ref.read(modeProvider).visible) sourcesTabOf(m)];
        if (tabs.contains(jump) && tabs.first != jump) _jumpTo(jump);
      });
    }
    Future.microtask(() => ref.read(stremioHubProvider.notifier).start());
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _push(Widget page) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));

  /// Scrolls the type's section to the top. The list builds lazily, so a section further down has no context until
  /// it is near the screen: step down a screen at a time until it is built, then glide to it.
  Future<void> _jumpTo(SourcesTab tab) async {
    for (var step = 0; step < 40; step++) {
      if (!mounted) return;
      final section = _keys[tab]!.currentContext;
      if (section != null && section.mounted) {
        await Scrollable.ensureVisible(section, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
        return;
      }
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) return;
      _scroll.jumpTo((position.pixels + position.viewportDimension).clamp(0.0, position.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  /// iOS `.refreshable`: a press haptic, then `model.load(reload: true)` (repositories, installed items, updates and
  /// add-ons).
  Future<void> _refresh() async {
    Haptics.play(HapticEvent.press);
    await ref.read(sourceRepositoriesRefreshProvider)();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final modes = ref.watch(modeProvider).visible;
    final tabs = [for (final m in modes) sourcesTabOf(m)];
    final queue = ref.watch(installQueueProvider);
    final catalog = ref.watch(uniqueCatalogProvider);
    final updates = [
      for (final e in catalog)
        if (e.installed && e.hasUpdate && e.tabs.any(tabs.contains)) e,
    ];
    final health = ref.watch(sourceHealthProvider);
    final enabled = ref.watch(filterLanguagesProvider);
    final needle = _query.text.trim();
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                context.l10n.browseSourcesTitle,
                style: IosType.largeTitle.copyWith(color: palette.onSurface, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              context.l10n.browseSourcesSubtitle,
              style: IosType.footnote.copyWith(color: secondaryLabel(context)),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        // iOS: a plain `TextField` 12 pt in, its placeholder in the placeholder grey.
        child: SearchFieldRow(
          controller: _query,
          placeholder: context.l10n.browseSearchAllSources,
          onChanged: (_) => setState(() {}),
          fieldInset: 12,
          placeholderColor: CupertinoColors.placeholderText.resolveFrom(context),
        ),
      ),
      // iOS shows the chips always, even for one type and while searching.
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            children: [
              for (final tab in tabs)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _TabChip(
                    tab: tab,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _query.clear();
                      setState(() {});
                      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(tab));
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      const InstallPermissionBanner(),
      if (updates.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: SourcesUpdatesStrip(
            names: [for (final e in updates) e.name],
            icons: [for (final e in updates) (e.name, e.iconUrl)],
            onUpdateAll: () => ref.read(installQueueProvider.notifier).enqueue(updates),
          ),
        ),
      if (queue.failures.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SourcesCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final failure in queue.failures)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(
                            CupertinoIcons.exclamationmark_triangle,
                            size: 14,
                            color: CupertinoColors.systemRed,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            failure.value,
                            style: IosType.footnote.copyWith(color: CupertinoColors.systemRed),
                          ),
                        ),
                      ],
                    ),
                  ),
                _TextButton(label: context.l10n.browseDismiss, onTap: ref.read(installQueueProvider.notifier).dismissFailures),
              ],
            ),
          ),
        ),
      if (queue.activeCount > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SourcesCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const CupertinoActivityIndicator(),
                const SizedBox(width: 10),
                Text(
                  context.l10n.browseInstallingCount(queue.activeCount),
                  style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                ),
              ],
            ),
          ),
        ),
      if (needle.isEmpty) ...[
        for (final tab in tabs)
          KeyedSubtree(
            key: _keys[tab],
            child: _TabSection(tab: tab, tabs: tabs, onPush: _push),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
          child: Semantics(
            header: true,
            child: Text(
              context.l10n.browseForEveryType,
              style: IosType.title3.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SourcesCard(
            children: [
              _NavRow(
                icon: CupertinoIcons.globe,
                color: CupertinoColors.systemBlue,
                title: context.l10n.browseSourceLanguagesTitle,
                subtitle: enabled.where((c) => c != 'all').isEmpty
                    ? context.l10n.browseAllLanguages
                    : [for (final c in ref.watch(languageOrderProvider)) if (c != 'all') languageName(c)].join(', '),
                onTap: () => openSourceLanguages(context),
              ),
              _NavRow(
                icon: stethoscopeIcon,
                color: CupertinoColors.systemRed,
                title: context.l10n.browseMenuSourceHealth,
                subtitle: health.problemCount == 0
                    ? context.l10n.browseAllSourcesAnswering
                    : context.l10n.browseSourcesNotAnswering(health.problemCount),
                onTap: () => _push(const SourceHealthScreen()),
              ),
              _NavRow(
                icon: CupertinoIcons.arrow_right_arrow_left,
                color: CupertinoColors.systemPurple,
                title: context.l10n.browseMigrateTitles,
                subtitle: context.l10n.browseMigrateTitlesDetail,
                onTap: () => _push(const MigrationSourcesScreen()),
              ),
              // iOS: "Set up from your account" while the account has sources to copy (`sources-account-row`), else
              // the account page where this build has the account (`app.account.isAvailable`).
              if (ref.watch(sourcesAccountSetupProvider) case final setup?)
                Semantics(
                  identifier: 'sources-account-row',
                  child: _NavRow(
                    icon: CupertinoIcons.person_crop_circle,
                    color: CupertinoColors.systemOrange,
                    title: context.l10n.browseYorinAccount,
                    subtitle: context.l10n.browseYorinAccountDetail,
                    onTap: () => setup.open(context),
                  ),
                )
              else if (ref.watch(accountControllerProvider).available)
                _NavRow(
                  icon: CupertinoIcons.person_crop_circle,
                  color: CupertinoColors.systemOrange,
                  title: context.l10n.browseYorinAccount,
                  subtitle: ref.watch(accountControllerProvider).isSignedIn
                      ? context.l10n.browseYorinAccountDetail
                      : context.l10n.browseYorinAccountSignIn,
                  onTap:
                      widget.onOpenAccount ??
                      () => Navigator.of(context).push(
                        YorinPageRoute<void>(title: context.l10n.browseYorinAccount, builder: (_) => const AccountSettingsScreen()),
                      ),
                ),
            ],
          ),
        ),
      ] else
        _SearchResults(query: needle, tabs: tabs, onPush: _push, onUnverified: (entry) => _confirmUnverified(entry)),
    ];
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        previousPageTitle: context.l10n.browseSettingsBack,
        leading: widget.showsDone
            ? CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.commonDone, style: IosType.body.copyWith(color: palette.primary)),
              )
            : null,
        // iOS: a 32-point circle in the primary colour with a 15-point bold plus, "Add", `sources-add`. The filled
        // label draws its own background, so it stays off the bar's glass.
        trailing: PlainBarItem(
          child: Semantics(
            button: true,
            label: context.l10n.browseAdd,
            identifier: 'sources-add',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showAddSourceSheet(context, onChanged: () => reloadSourcesPage(ref)),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
                    child: SfSymbol(
                      'plus',
                      size: 15,
                      weight: FontWeight.w700,
                      fallback: CupertinoIcons.add,
                      color: palette.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      child: CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          CupertinoSliverRefreshControl(onRefresh: _refresh),
          SliverPadding(
            padding: EdgeInsets.only(bottom: 32).plusBottomInset(context),
            sliver: SliverList.list(children: children),
          ),
        ],
      ),
    );
  }

  /// iOS "Install an unverified source?".
  Future<void> _confirmUnverified(CatalogEntry entry) async {
    final install = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.browseInstallUnverifiedTitle),
        content: Text(context.l10n.browseInstallUnverifiedMessage),
        // SwiftUI puts the `.cancel` button first (left) in a two-button alert.
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(dialog.l10n.commonCancel),
          ),
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(true), child: Text(dialog.l10n.browseInstall)),
        ],
      ),
    );
    if (install == true) ref.read(installQueueProvider.notifier).enqueue([entry]);
  }
}

/// iOS `SourcesAddSheet`'s `onChanged` on this page: `model.load` without `reload`, so what is installed is read
/// again (the repositories just added invalidate their own lists).
void reloadSourcesPage(WidgetRef ref) {
  ref.invalidate(mihonInstalledProvider);
  ref.invalidate(aixInstalledProvider);
}

/// Pull to refresh: every repository read again (with what is installed and the updates), and the add-ons reloaded.
final sourceRepositoriesRefreshProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    await Future.wait([ref.read(sourceRepositoriesProvider).refresh(), ref.read(stremioHubProvider.notifier).reload()]);
  },
);

class _TabChip extends StatelessWidget {
  const _TabChip({required this.tab, required this.onTap});
  final SourcesTab tab;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = sourcesTabTextTint(context, tab);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // iOS: `Label(title, systemImage:)`, footnote semibold in the type's tint, a 36-point capsule at 8%.
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // `.font(.footnote.weight(.semibold))`: the symbol semibold at the footnote size.
            SfSymbol(sourcesTabSymbol(tab), size: 13, weight: FontWeight.w600, color: tint, fallback: _glyph(tab)),
            const SizedBox(width: 6),
            Text(tab.title, style: IosType.footnote.semibold.copyWith(color: tint)),
          ],
        ),
      ),
    );
  }
}

/// iOS `MediaMode.tint`: the accent, SwiftUI's dynamic `.pink` and `.purple` (#FF375F and #BF5AF2 in dark mode), and
/// the novels gold.
Color sourcesTabTint(BuildContext context, SourcesTab tab) => switch (tab) {
  SourcesTab.manga => context.palette.primary,
  SourcesTab.anime => CupertinoColors.systemPink.resolveFrom(context),
  SourcesTab.moviesTV => CupertinoColors.systemPurple.resolveFrom(context),
  SourcesTab.novels => YorinColors.novelsAccent,
};

/// iOS `MediaMode.textTint`: [sourcesTabTint] as text or an icon on the background, Novels' gold darkened in light
/// mode.
Color sourcesTabTextTint(BuildContext context, SourcesTab tab) => tab == SourcesTab.novels
    ? (context.isDark ? YorinColors.novelsAccent : YorinColors.novelsAccentTextLight)
    : sourcesTabTint(context, tab);

/// iOS `MediaMode.systemImage`.
String sourcesTabSymbol(SourcesTab tab) => switch (tab) {
  SourcesTab.manga => 'book.fill',
  SourcesTab.anime => 'play.rectangle.fill',
  SourcesTab.moviesTV => 'film.fill',
  SourcesTab.novels => 'book.closed.fill',
};

IconData _glyph(SourcesTab tab) => switch (tab) {
  SourcesTab.manga => CupertinoIcons.book_fill,
  SourcesTab.anime => CupertinoIcons.play_rectangle_fill,
  SourcesTab.moviesTV => CupertinoIcons.film_fill,
  SourcesTab.novels => CupertinoIcons.book_solid,
};

class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.xs, horizontal: Spacing.xs),
      child: Text(
        label,
        style: IosType.footnote.bold.copyWith(color: context.palette.readableAccent(context.palette.background)),
      ),
    ),
  );
}

/// A row of "For every type" (iOS `commonRow`): a 29-point settings icon, the title in semibold, a caption, the
/// chevron in the tertiary colour; 56 high.
class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      minHeight: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SettingsGlyph(icon: icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption.copyWith(color: secondaryLabel(context)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
        ],
      ),
    );
  }
}

/// One type's section (iOS `SettingsSourcesPage.section`): the type's tile, name and count, what its sources are,
/// on Manga and Anime what runs on this device, then one card with the repositories, the add-ons, "Add a repository
/// or server" and "Connect a Yorin server"; the server blocks other features add follow.
class _TabSection extends ConsumerWidget {
  const _TabSection({required this.tab, required this.tabs, required this.onPush});
  final SourcesTab tab;
  final List<SourcesTab> tabs;
  final void Function(Widget page) onPush;

  static String _blurb(L10n l10n, SourcesTab tab) => switch (tab) {
    SourcesTab.manga => l10n.browseBlurbManga,
    SourcesTab.anime => l10n.browseBlurbAnime,
    SourcesTab.moviesTV => l10n.browseBlurbMoviesTV,
    SourcesTab.novels => l10n.browseBlurbBooks,
  };

  static String _addLabel(L10n l10n, SourcesTab tab) => switch (tab) {
    SourcesTab.manga => l10n.browseEmptyAddRepoOrServer,
    SourcesTab.anime => l10n.browseEmptyAddRepoOrAddOn,
    SourcesTab.moviesTV => l10n.browseAddAnAddon,
    SourcesTab.novels => l10n.browseAddPluginsOrCatalog,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final tint = sourcesTabTint(context, tab);
    final installed = [
      for (final e in ref.watch(installedExtensionsProvider))
        if (e.tabs.contains(tab)) e,
    ];
    final repos = [
      for (final r in ref.watch(repoItemsProvider))
        if (r.tabs.contains(tab)) r,
    ];
    final catalog = ref.watch(catalogProvider);
    final addons = [
      for (final a in ref.watch(sourcesAddonItemsProvider))
        if (a.tabs.contains(tab)) a,
    ];
    final extras = ref.watch(sourcesTabExtrasProvider)[tab] ?? const [];
    final servers = [
      for (final s in ref.watch(sourcesServerItemsProvider))
        if (s.tabs.contains(tab)) s,
    ];
    final stremioCount = ref.watch(stremioHubProvider).addons.length;
    // iOS counts list items, one per installed extension package, not the sources inside each.
    final subtitle = switch (tab) {
      SourcesTab.manga => context.l10n.browseSourcesInstalled(installed.length),
      SourcesTab.novels =>
        SourcesLogic.summary([
              (installed.length, 'plugin'),
              (ref.watch(bookServerStoreProvider).servers.length, 'catalog'),
            ]) ??
            context.l10n.browseNothingYet,
      _ => SourcesLogic.summary([(installed.length, 'source'), (addons.length, 'add-on')]) ?? context.l10n.browseNothingYet,
    };
    final accent = palette.readableAccent(palette.background);
    Widget actionRow(IconData icon, String label, VoidCallback onTap) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(icon, size: 17, weight: 600, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label, style: IosType.subheadline.semibold.copyWith(color: accent)),
              ),
            ],
          ),
        ),
      ),
    );
    final other = tab == SourcesTab.anime ? SourcesTab.moviesTV : SourcesTab.anime;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: ShapeDecoration(
                  color: tint,
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: SfSymbol(
                  sourcesTabSymbol(tab),
                  size: 18,
                  weight: FontWeight.w600,
                  color: const Color(0xFFFFFFFF),
                  fallback: _glyph(tab),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        tab.title,
                        style: IosType.title3.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(subtitle, style: IosType.caption.copyWith(color: secondaryLabel(context))),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
          child: Text(_blurb(context.l10n, tab), style: IosType.footnote.copyWith(color: secondaryLabel(context))),
        ),
        // iOS (0.22.23): builds without the extension runtime (the public ones, for now) don't offer a switch with
        // nothing behind it.
        // On Android extensions run natively, as in the native app: the switch exists only for iOS, where it lets
        // Android-format extensions run.
        if (defaultTargetPlatform == TargetPlatform.iOS && (tab == SourcesTab.manga || tab == SourcesTab.anime) && ref.watch(mihonSupportedProvider))
          const OnThisDeviceSection(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SourcesCard(
            dividers: false,
            children: [
              if (repos.isNotEmpty) ...[
                _GroupLabel(tab == SourcesTab.novels ? context.l10n.browseGroupPluginRepos : context.l10n.browseGroupExtensionRepos),
                for (var i = 0; i < repos.length; i++) ...[
                  if (i > 0) const SourcesDivider(),
                  _RepoRow(
                    repo: repos[i],
                    progress: SourcesLogic.progress([
                      for (final e in catalog)
                        if (SourcesLogic.repositoryKey(e.repository) == SourcesLogic.repositoryKey(repos[i].url)) e,
                    ], tab: tab),
                    onTap: () => onPush(RepositoryPage(url: repos[i].url, tab: tab)),
                  ),
                ],
              ],
              if (servers.isNotEmpty) ...[
                _GroupLabel(tab == SourcesTab.novels ? context.l10n.browseGroupCatalogs : context.l10n.browseGroupServers),
                for (var i = 0; i < servers.length; i++) ...[
                  if (i > 0) const SourcesDivider(),
                  _ServerRow(item: servers[i]),
                ],
              ],
              if (addons.isNotEmpty) ...() {
                // iOS `addonBlock`: the sources (CloudStream ones under their repository's name), then REPOSITORIES.
                final split = splitAddonItems(addons, item: (a) => a);
                Widget row(SourcesAddonItem a) => _AddonRow(
                      item: a,
                      alsoIn: a.tabs.contains(other) && tabs.contains(other) ? context.l10n.browseAlsoIn(other.title) : null,
                      onPush: onPush,
                    );
                return [
                  const CloudStreamUpdateGate(child: CloudStreamBanner()),
                  if (split.plain.isNotEmpty || split.groups.isNotEmpty)
                    _GroupLabel(
                      context.l10n.browseGroupAddOns,
                      trailing: stremioCount > 1 ? (context.l10n.browseReorder, () => showAddonOrderSheet(context)) : null,
                    ),
                  for (var i = 0; i < split.plain.length; i++) ...[
                    if (i > 0) const SourcesDivider(),
                    row(split.plain[i]),
                  ],
                  for (final group in split.groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                      child: Text(group.name, style: IosType.footnote.semibold.copyWith(color: secondaryLabel(context))),
                    ),
                    for (var i = 0; i < group.items.length; i++) ...[
                      if (i > 0) const SourcesDivider(),
                      row(group.items[i]),
                    ],
                  ],
                  if (split.repos.isNotEmpty) ...[
                    _GroupLabel(context.l10n.browseGroupRepositories),
                    for (var i = 0; i < split.repos.length; i++) ...[
                      if (i > 0) const SourcesDivider(),
                      row(split.repos[i]),
                    ],
                  ],
                ];
              }(),
              if (repos.isNotEmpty || servers.isNotEmpty || addons.isNotEmpty)
                Container(height: 1 / 3, color: palette.separator),
              actionRow(
                CupertinoIcons.add,
                _addLabel(context.l10n, tab),
                () => showAddSourceSheet(context, onChanged: () => reloadSourcesPage(ref)),
              ),
              if (tab == SourcesTab.manga) ...[
                Container(height: 1 / 3, color: palette.separator),
                actionRow(serverRackIcon, context.l10n.browseConnectYorinServer, () => onPush(const YorinServerConnectScreen())),
              ],
            ],
          ),
        ),
        if (defaultTargetPlatform == TargetPlatform.android && (tab == SourcesTab.manga || tab == SourcesTab.anime))
          InstalledExtensionsGroup(tab: tab),
        for (final extra in extras) extra(context),
      ],
    );
  }
}

/// An add-on of the ADD-ONS group (iOS `addonRow`): its logo, name, kind badge, what it serves ("Also in Anime",
/// "Needs setting up again", "Off") and its switch.
class _AddonRow extends ConsumerWidget {
  const _AddonRow({required this.item, required this.alsoIn, required this.onPush});
  final SourcesAddonItem item;
  final String? alsoIn;
  final void Function(Widget page) onPush;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final addon = item.addon;
    final owner = addon == null ? null : ref.watch(stremioAddonOwnerProvider(addon.key));
    // iOS `addonLine`, orange whenever the item's health is a warning (its server paused, a failing check).
    final warn = _addonHealth(ref, item).tone == HealthTone.warn;
    final line = addon == null
        ? (alsoIn ?? item.detail)
        : addon.ref.needsSetup
        ? context.l10n.browseNeedsSetupAgain
        : !addon.ref.enabled
        ? context.l10n.commonOff
        : (alsoIn ?? item.detail);
    final showsSwitch = addon != null && !addon.ref.needsSetup && owner == null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => addon != null
                    ? pushStremioPage(context, StremioAddonPage(addonKey: addon.key))
                    : openAddonRepository(context, item),
                onLongPress: item.cloudStreamRepo != null
                    ? () => showCloudStreamRepoRowMenu(context, ref, item)
                    : item.pluginRepo != null
                    ? () => showPluginRepoRowMenu(context, ref, item)
                    : null,
                child: Row(
                  children: [
                    // iOS `SourceMark(showsDot: false)`: the bare logo, or the letter, at 40.
                    SourceIconView(name: item.name, url: item.iconUrl, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.body.semibold.copyWith(color: palette.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              SourceBadge(item.badge),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  line,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: IosType.caption.copyWith(
                                    color: warn ? CupertinoColors.systemOrange : secondaryLabel(context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            if (showsSwitch)
              Semantics(
                label: context.l10n.browseAddonOn(item.name),
                child: CupertinoSwitch(
                  value: addon.ref.enabled,
                  activeTrackColor: palette.primary,
                  onChanged: (on) => ref.read(stremioHubProvider.notifier).setEnabled(addon, on),
                ),
              )
            else
              Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
          ],
        ),
      ),
    );
  }
}

/// iOS `AddonOrderSheet`: the add-ons with drag handles; streams are listed in this order.
Future<void> showAddonOrderSheet(BuildContext context) =>
    showSourcesSheet<void>(context, title: context.l10n.browseAddonOrder, heightFactor: 0.6, builder: (_) => const _AddonOrderSheet());

class _AddonOrderSheet extends ConsumerWidget {
  const _AddonOrderSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final addons = ref.watch(stremioHubProvider).addons;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        SourcesCard(
          child: ReorderableList(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: addons.length,
            proxyDecorator: (child, _, _) => child,
            onReorderItem: (oldIndex, newIndex) {
              final list = [...addons];
              list.insert(newIndex, list.removeAt(oldIndex));
              ref.read(stremioHubProvider.notifier).reorder(list);
            },
            itemBuilder: (context, i) => Container(
              key: ValueKey(addons[i].key),
              decoration: BoxDecoration(
                color: palette.card(dark: context.isDark),
                border: i > 0
                    ? Border(
                        top: BorderSide(color: palette.separator, width: 1 / 3),
                      )
                    : null,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  StremioAddonLogo(url: ref.watch(stremioAddonIconProvider(addons[i].key)) ?? addons[i].manifest.logo, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      addons[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.body.copyWith(color: palette.onSurface),
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(CupertinoIcons.line_horizontal_3, size: 20, color: tertiaryLabel(context)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            context.l10n.browseAddonOrderFooter,
            style: IosType.footnote.copyWith(color: secondaryLabel(context)),
          ),
        ),
      ],
    );
  }
}

/// Search across every source of the types that are on (iOS `results`): what is installed, then what the
/// repositories offer in your languages (60 at most), or "Nothing matches".
class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.query, required this.tabs, required this.onPush, required this.onUnverified});
  final String query;
  final List<SourcesTab> tabs;
  final void Function(Widget page) onPush;
  final void Function(CatalogEntry entry) onUnverified;

  bool _matches(String name) => name.toLowerCase().contains(query.toLowerCase());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final secondary = secondaryLabel(context);
    final enabled = ref.watch(filterLanguagesProvider);
    final queue = ref.watch(installQueueProvider);
    final health = ref.watch(sourceHealthProvider);
    final catalog = {for (final e in ref.watch(uniqueCatalogProvider)) e.id: e};
    final installed = [
      for (final e in ref.watch(installedExtensionsProvider))
        if (e.tabs.any(tabs.contains) && _matches(e.name)) e,
    ];
    final addons = [
      for (final a in ref.watch(sourcesAddonItemsProvider))
        if (a.tabs.any(tabs.contains) && _matches(a.name)) a,
    ];
    final installedIds = {for (final e in installed) e.id};
    final offered = [
      for (final e in catalog.values)
        if (!e.installed &&
            !installedIds.contains(e.id) &&
            e.runnable &&
            e.runtime != CatalogRuntime.provider &&
            e.tabs.any(tabs.contains) &&
            _matches(e.name) &&
            SourcesLogic.isInLanguages(e.lang, enabled))
          e,
    ].take(60).toList();
    final total = installed.length + addons.length;
    if (total == 0 && offered.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(context.l10n.browseNothingMatches(query), style: IosType.subheadline.copyWith(color: secondary)),
      );
    }
    Widget card(List<Widget> rows) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SourcesCard(
        dividers: false,
        children: [
          for (var i = 0; i < rows.length; i++) ...[if (i > 0) const SourcesDivider(), rows[i]],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (total > 0) ...[
          SourcesSectionLabel(context.l10n.browseInstalledHeader(total)),
          card([
            for (final e in installed)
              _InstalledResultRow(
                name: e.name,
                iconUrl: e.iconUrl,
                icon: e.icon,
                badge: e.badge,
                detail: e.detail,
                health: installedHealthLine(health, e),
                onTap: () => showInstalledSourceSheet(context, e),
              ),
            // iOS draws the add-ons like the other installed rows: a chevron, no switch.
            for (final a in addons)
              _InstalledResultRow(
                name: a.name,
                iconUrl: a.iconUrl,
                badge: a.badge,
                detail: a.detail,
                health: _addonHealth(ref, a),
                onTap: () => a.addon != null
                    ? pushStremioPage(context, StremioAddonPage(addonKey: a.addon!.key))
                    : openAddonRepository(context, a),
              ),
          ]),
        ],
        if (offered.isNotEmpty) ...[
          SourcesSectionLabel(context.l10n.browseNotInstalledHeader(offered.length)),
          card([
            for (final e in offered)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Opacity(
                        opacity: 0.9,
                        child: SourceIconView(name: e.name, size: 40, url: e.iconUrl),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: IosType.body.semibold.copyWith(color: palette.onSurface),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SourceBadge(sourceBadge(e)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${e.detail} · ${context.l10n.browseFromRepo(Uri.tryParse(e.repository) == null ? e.repository : repositoryLabel(Uri.parse(e.repository)))}'
                              '${e.unverified ? ' · ${context.l10n.browseUnverifiedRepo}' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.caption.copyWith(
                                color: e.unverified ? CupertinoColors.systemOrange : secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SourceGetControl(
                        state: queue.stateOf(e.id),
                        onPressed: () =>
                            e.unverified ? onUnverified(e) : ref.read(installQueueProvider.notifier).enqueue([e]),
                      ),
                    ],
                  ),
                ),
              ),
          ]),
        ],
      ],
    );
  }
}

/// An add-on's health in the search results (iOS `addonItems`): "Paused" when its server is, "Needs its private link
/// on this device" when it needs setting up again.
SourceHealthLine _addonHealth(WidgetRef ref, SourcesAddonItem item) {
  final addon = item.addon;
  // iOS: a CloudStream repository of a paused server says Paused.
  if (item.cloudStreamRepo != null && item.paused) return SourceHealthLine(currentL10n().browsePaused, HealthTone.warn);
  if (addon == null) return SourceHealthLine.none;
  if (ref.watch(stremioAddonOwnerProvider(addon.key))?.isPaused == true) {
    return SourceHealthLine(currentL10n().browsePaused, HealthTone.warn);
  }
  return addonHealthLine(ref.watch(sourceHealthProvider), addon);
}

/// iOS `addonItems` health: the add-on's own health check (`StremioHub.health`), the last failure's reason, and
/// whether it needs its private link again.
SourceHealthLine addonHealthLine(SourceHealthState health, InstalledStremioAddon addon) {
  final id = stremioHealthId(addon.manifest.id);
  return SourceHealthLine.of(
    status: health.status(id),
    reason: SourceHealthLogic.errorSummary(health.records[id]),
    needsLink: addon.ref.needsSetup,
  );
}

/// An INSTALLED row of the search results (iOS `results`): the icon with its health dot, the name and kind badge,
/// the detail and health words, and a chevron; 60 high.
class _InstalledResultRow extends StatelessWidget {
  const _InstalledResultRow({
    required this.name,
    required this.badge,
    required this.detail,
    required this.health,
    required this.onTap,
    this.iconUrl,
    this.icon,
  });
  final String name;
  final String? iconUrl;
  final File? icon;
  final String badge;
  final String detail;
  final SourceHealthLine health;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      minHeight: 60,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SourceMark(
            name: name,
            url: iconUrl,
            data: icon == null ? null : SourceIconData(file: icon),
            tone: health.tone,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.body.semibold.copyWith(color: palette.onSurface),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SourceBadge(badge),
                  ],
                ),
                const SizedBox(height: 2),
                SourceMetaLine(detail: detail, health: health),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
        ],
      ),
    );
  }
}

/// iOS `groupLabel`: caption semibold, tracked, secondary, inside the card.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.title, {this.trailing});
  final String title;

  /// A button at the end ("Reorder").
  final (String, VoidCallback)? trailing;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: IosType.caption.semibold.copyWith(letterSpacing: 0.7, color: secondaryLabel(context)),
              ),
            ),
          ),
          if (trailing != null)
            GestureDetector(
              onTap: trailing.$2,
              child: Text(
                trailing.$1,
                style: IosType.caption.semibold.copyWith(color: palette.readableAccent(palette.background)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A server of the SERVERS group (iOS `serverRow`): its mark with the health dot, name, kind badge, the detail and
/// health, and a chevron; long-press to remove.
class _ServerRow extends StatelessWidget {
  const _ServerRow({required this.item});
  final SourcesServerItem item;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Consumer(
      builder: (context, ref, _) => GestureDetector(
        onLongPress: item.remove == null ? null : () => item.remove!(context, ref),
        child: PressableRow(
          onTap: () => item.open(context),
          minHeight: 60,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              // iOS `SourceMark(name:url:tone:)`: the dot is always drawn, grey until the health is known.
              SourceMark(name: item.name, tone: item.health.tone),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.body.semibold.copyWith(color: palette.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SourceBadge(item.tag),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SourceMetaLine(detail: item.detail, health: item.health),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A repository (iOS `repoRow`): its icon, name, "3 of 12 installed · 1 update", the progress bar and a chevron.
class _RepoRow extends StatelessWidget {
  const _RepoRow({required this.repo, required this.progress, required this.onTap});
  final RepoItem repo;
  final RepoProgress progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return PressableRow(
      onTap: onTap,
      minHeight: 60,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SourceIconView(name: repo.name, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  repo.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.body.semibold.copyWith(color: palette.onSurface),
                ),
                const SizedBox(height: 3),
                Text.rich(
                  TextSpan(
                    children: [
                      // iOS `repoRow`: always "3 of 12 installed", in the secondary colour.
                      TextSpan(
                        text: SourcesLogic.installedLine(progress),
                        style: TextStyle(color: secondaryLabel(context)),
                      ),
                      if (progress.updates > 0)
                        TextSpan(
                          text: ' · ${SourcesLogic.updatesLine(progress.updates)}',
                          style: TextStyle(fontWeight: FontWeight.w600, color: accent),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption,
                ),
                const SizedBox(height: 3),
                _ProgressBar(fraction: progress.fraction),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: SizedBox(
        height: 4,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: palette.onSurface.withValues(alpha: 0.1),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
              SizedBox(
                width: fraction <= 0 ? 0 : (constraints.maxWidth * fraction).clamp(4.0, constraints.maxWidth),
                child: DecoratedBox(
                  decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
