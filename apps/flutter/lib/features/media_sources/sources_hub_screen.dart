/// Sources: where streams come from, as big cards in plain words, each with what it's for, its live status and Add;
/// tapping a card opens that section's page (port of `SourcesHubView.swift`). Replaces the old Sources · Add-ons ·
/// Servers tabs.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../media_providers/core/nuvio_manifest.dart';
import '../media_providers/providers.dart';
import '../media_providers/torrent/torrent_settings.dart';
import '../media_providers/ui/nuvio_plugins_screen.dart';
import '../media_providers/ui/provider_widgets.dart';
import '../media_providers/ui/torbox_settings_screen.dart';
import '../media_providers/ui/torrent_settings_screen.dart';
import '../servers/jellyfin_hub.dart';
import '../servers/share_hub.dart';
import '../servers/suwayomi_hub.dart';
import '../sources/sheet_frame.dart' show SectionFooter;
import '../stremio/data/stremio_hub.dart';
import 'media_extensions_model.dart';
import 'media_extensions_screen.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// What the hub's cards open that other features own: the Stremio add-ons and servers lists, their add sheets, the
/// manage-sources page and the suwayomi explainer. A null callback hides that card's Add button.
class SourcesHubActions {
  const SourcesHubActions({
    this.addons,
    this.servers,
    this.addAddon,
    this.addServer,
    this.addRepository,
    this.addPlugin,
    this.manageSources,
    this.findRepositories,
    this.openSourceSettings,
    this.suwayomiExplainer,
  });

  final WidgetBuilder? addons;
  final WidgetBuilder? servers;
  final void Function(BuildContext context)? addAddon;
  final void Function(BuildContext context)? addServer;

  /// Defaults to the repositories page.
  final void Function(BuildContext context)? addRepository;

  /// Defaults to the add-repository sheet of the plugins screen.
  final void Function(BuildContext context)? addPlugin;
  final void Function(BuildContext context)? manageSources;
  final VoidCallback? findRepositories;
  final void Function(BuildContext context, int sourceId, String name)? openSourceSettings;

  /// "Manga from your Suwayomi server" explainer under the servers card while none is added.
  final WidgetBuilder? suwayomiExplainer;
}

class SourcesHubScreen extends ConsumerStatefulWidget {
  const SourcesHubScreen({
    super.key,
    this.actions = const SourcesHubActions(),
    this.showsDone = true,
    this.initialSegment,
  });

  final SourcesHubActions actions;

  /// In a sheet (onboarding) it has Done; pushed on a tab, Back.
  final bool showsDone;

  /// Opens that section straight away (onboarding's "add a source" step).
  final MediaSourcesSegment? initialSegment;

  @override
  ConsumerState<SourcesHubScreen> createState() => _SourcesHubScreenState();
}

class _SourcesHubScreenState extends ConsumerState<SourcesHubScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(mediaExtensionsProvider.notifier).refresh();
      ref.read(stremioHubProvider.notifier).start();
      final segment = widget.initialSegment;
      if (segment != null && mounted) _open(segment);
    });
  }

  void _open(MediaSourcesSegment segment) => Navigator.of(context).push(
    YorinPageRoute<void>(
      builder: (_) => MediaSourcesSectionPage(
        segment: segment,
        addons: widget.actions.addons,
        servers: widget.actions.servers,
        onOpenSettings: widget.actions.openSourceSettings,
        onFindRepositories: widget.actions.findRepositories,
      ),
    ),
  );

  void _push(WidgetBuilder builder) => Navigator.of(context).push(YorinPageRoute<void>(builder: builder));

  // MARK: Status lines

  _Status _sourcesStatus(MediaExtensionsState model) {
    final installed = model.rows.where((r) => r.installed).length;
    if (installed == 0) return _Status(model.loading ? context.l10n.mediaChecking : context.l10n.mediaSourcesNoneYet);
    final updates = model.rows.where((r) => r.hasUpdate).length;
    return _Status(updates > 0 ? context.l10n.mediaInstalledWithUpdates(installed, updates) : context.l10n.mediaInstalledCount(installed), highlighted: updates > 0);
  }

  _Status _addonsStatus(StremioHubState hub) {
    if (!hub.hasStreamAddons) return _Status(context.l10n.mediaNoStreamAddonYet);
    final count = hub.addons.length;
    return _Status(context.l10n.mediaAddonCount(count));
  }

  _Status _pluginsStatus() {
    final plugins = ref.watch(nuvioPluginsProvider).value;
    ref.watch(nuvioReposProvider);
    if (plugins == null || plugins.repos.isEmpty) return _Status(context.l10n.mediaPluginsNoneYet);
    final repos = plugins.repos.length;
    final seen = <String>{};
    final providers = [...plugins.providers(NuvioMediaType.movie), ...plugins.providers(NuvioMediaType.tv)].where((p) => seen.add(p.key)).length;
    return _Status(context.l10n.mediaRepoProviderCount(repos, providers));
  }

  _Status _serversStatus() {
    final servers = ref.watch(jellyfinHubProvider.select((s) => s.records));
    final shares = ref.watch(shareHubProvider.select((s) => s.records));
    final suwayomi = ref.watch(suwayomiHubProvider.select((s) => s.records));
    if (servers.isEmpty && shares.isEmpty && suwayomi.isEmpty) {
      return _Status(context.l10n.mediaServersNoneYet);
    }
    final hub = ref.read(jellyfinHubProvider.notifier);
    final parts = <String>[];
    if (servers.length == 1) {
      parts.add('${servers.first.kind.title} · ${hub.isSignedIn(servers.first) ? context.l10n.mediaSignedIn : context.l10n.mediaSignedOut}');
    } else if (servers.length > 1) {
      parts.add(context.l10n.mediaServerCount(servers.length));
    }
    if (shares.isNotEmpty) parts.add(context.l10n.mediaFolderCount(shares.length));
    if (suwayomi.isNotEmpty) parts.add(suwayomi.length == 1 ? 'Suwayomi' : context.l10n.mediaSuwayomiServers(suwayomi.length));
    return _Status(parts.join(' · '));
  }

  _Status _streamingStatus() {
    final torrents = ref.watch(torrentSettingsProvider).enabled ? context.l10n.mediaTorrentsOn : context.l10n.mediaTorrentsOff;
    final torbox = ref.watch(torBoxStateProvider).value?.connected ?? false ? context.l10n.mediaTorBoxConnected : context.l10n.mediaTorBoxNotSetUp;
    return _Status('$torrents · $torbox');
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(mediaExtensionsProvider);
    final hub = ref.watch(stremioHubProvider);
    final actions = widget.actions;
    final suwayomiEmpty = ref.watch(suwayomiHubProvider.select((s) => s.records.isEmpty));
    final palette = context.palette;
    return SettingsPage(
      title: context.l10n.mediaSources,
      leading: widget.showsDone
          ? CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(context.l10n.commonDone, style: const TextStyle(fontWeight: FontWeight.w600)),
            )
          : null,
      trailing: actions.manageSources == null
          ? null
          : Semantics(
              button: true,
              label: context.l10n.mediaManageSources,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => actions.manageSources!(context),
                child: Icon(CupertinoIcons.slider_horizontal_3, size: 22, color: palette.readableAccent(palette.background)),
              ),
            ),
      children: [
        _HubCard(
          icon: CupertinoIcons.cube_box_fill,
          color: const Color(0xFFFF9500),
          title: context.l10n.mediaSources,
          purpose: context.l10n.mediaSourcesPurpose,
          status: _sourcesStatus(model),
          addTitle: context.l10n.mediaAddRepository,
          add: () => actions.addRepository != null
              ? actions.addRepository!(context)
              : _push((_) => MediaRepositoriesPage(onChange: () => ref.read(mediaExtensionsProvider.notifier).refresh(reload: true), onFind: actions.findRepositories, onOpenAddons: () => _open(MediaSourcesSegment.addons))),
          onOpen: () => _open(MediaSourcesSegment.sources),
        ),
        _HubCard(
          icon: CupertinoIcons.square_grid_2x2_fill,
          color: const Color(0xFFAF52DE),
          title: context.l10n.mediaStremioAddons,
          purpose: context.l10n.mediaAddonsPurpose,
          status: _addonsStatus(hub),
          addTitle: actions.addAddon == null ? null : context.l10n.mediaAddAddon,
          add: actions.addAddon == null ? null : () => actions.addAddon!(context),
          onOpen: () => _open(MediaSourcesSegment.addons),
        ),
        _HubCard(
          icon: CupertinoIcons.square_stack_3d_up_fill,
          color: const Color(0xFF5856D6),
          title: context.l10n.mediaPluginsTitle,
          purpose: context.l10n.mediaPluginsPurpose,
          status: _pluginsStatus(),
          addTitle: context.l10n.mediaAddRepository,
          add: () => actions.addPlugin != null ? actions.addPlugin!(context) : showNuvioAddRepositorySheet(context),
          onOpen: () => _push((_) => const NuvioPluginsScreen()),
        ),
        _HubCard(
          icon: CupertinoIcons.device_desktop,
          color: const Color(0xFF30B0C7),
          title: context.l10n.mediaYourServersFolders,
          purpose: context.l10n.mediaServersPurpose,
          status: _serversStatus(),
          addTitle: actions.addServer == null ? null : context.l10n.mediaAddServer,
          add: actions.addServer == null ? null : () => actions.addServer!(context),
          onOpen: () => _open(MediaSourcesSegment.servers),
        ),
        if (suwayomiEmpty && actions.suwayomiExplainer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.m),
            child: Builder(builder: actions.suwayomiExplainer!),
          ),
        _HubCard(
          icon: CupertinoIcons.bolt_horizontal_fill,
          color: const Color(0xFF34C759),
          title: context.l10n.mediaStreamingSetup,
          purpose: context.l10n.mediaStreamingSetupPurpose,
          status: _streamingStatus(),
          onOpen: () => _push((_) => const StreamingSetupScreen()),
        ),
      ],
    );
  }
}

class _Status {
  const _Status(this.text, {this.highlighted = false});

  final String text;
  final bool highlighted;
}

class _HubCard extends StatelessWidget {
  const _HubCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.purpose,
    required this.status,
    this.addTitle,
    this.add,
    required this.onOpen,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String purpose;
  final _Status status;
  final String? addTitle;
  final VoidCallback? add;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 12),
      child: Semantics(
        button: true,
        hint: context.l10n.mediaOpensTitle(title),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpen,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(18)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(44 * Radii.iconFraction)),
                  child: Icon(icon, size: 24, color: const Color(0xFFFFFFFF)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: IosType.headline.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 4),
                      Text(purpose, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                      const SizedBox(height: 6),
                      Text(
                        status.text,
                        style: IosType.caption.semibold.copyWith(color: status.highlighted ? accent : palette.secondaryText),
                      ),
                      if (addTitle != null && add != null) ...[
                        const SizedBox(height: 6),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: add,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.14), shape: const StadiumBorder()),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.add, size: 14, color: accent),
                                const SizedBox(width: 4),
                                Text(addTitle!, style: IosType.subheadline.semibold.copyWith(color: accent)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Streaming setup: torrent streaming and TorBox, one tap each.
class StreamingSetupScreen extends StatelessWidget {
  const StreamingSetupScreen({super.key});

  Widget _row(BuildContext context, String title, String detail, IconData icon, Color color, WidgetBuilder page) {
    final palette = context.palette;
    return PressableRow(
      minHeight: 56,
      onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: page)),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
            child: Icon(icon, size: 17, color: const Color(0xFFFFFFFF)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                Text(detail, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: context.l10n.mediaStreamingSetup,
    previousTitle: context.l10n.mediaSources,
    children: [
      GroupedSection(
        children: [
          _row(context, context.l10n.mediaTorrentStreaming, context.l10n.mediaTorrentStreamingDetail, CupertinoIcons.arrow_down_circle_fill, const Color(0xFFFF9500), (_) => const TorrentSettingsScreen()),
          _row(context, 'TorBox', context.l10n.mediaTorBoxDetail, CupertinoIcons.bolt_fill, const Color(0xFF34C759), (_) => const TorBoxSettingsScreen()),
        ],
      ),
      SectionFooter(context.l10n.mediaStreamingSetupFooter),
    ],
  );
}
