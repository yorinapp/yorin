/// Extensions & Add-ons > Add-ons (port of `StremioAddonsUI.swift`): the installed add-ons with a switch, a health dot
/// and drag-to-reorder, the Add sheet with its preview card, and the add-on page. Also the Add-ons section of Browse >
/// Sources in Movies & TV (`browse-moviestv-*.png`).
library;

import '../../cloudstream_companion/companion_ui.dart' show CloudStreamBanner, CloudStreamUpdateGate;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../domain/media/cloudstream_anime.dart' show CloudStreamModes;
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/source_image.dart';
import '../../../design/widgets/states.dart';
import '../../sources/sheet_frame.dart';
import '../../sources/source_health.dart';
import '../../sources/source_widgets.dart';
import '../../browse/browse_mode_content.dart' show browseSourcesQueryProvider;
import '../../browse/browse_prefs.dart' show hiddenSourcesProvider;
import '../../browse/source_browse_choices.dart';
import '../../sources/sources_settings_screen.dart'
    show SourcesAddonItem, addonHealthLine, openAddonRepository, showCloudStreamRepoRowMenu, sourcesAddonItemsProvider;
import '../../../sources/runtime/yorin_server/cloudstream_repo_logic.dart' show CloudStreamRepoLogic;
import '../../../design/widgets/yorin_menu.dart';
import 'stremio_addon_browse.dart';
import '../core/anime_stremio.dart';
import '../core/stremio_addons.dart';
import '../core/stremio_client.dart';
import '../core/stremio_routes.dart';
import '../data/stremio_hub.dart';
import 'stremio_nav.dart';
import 'tv_discover_model.dart';
import '../core/tv_discover_rows.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../settings/widgets/settings_icon.dart' show PuzzlePieceGlyph;
import '../../../design/widgets/yorin_alert.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../../../l10n/l10n.dart';

/// An add-on's logo tile (corner a quarter of the size), or the hub glyph without a logo.
class StremioAddonLogo extends StatelessWidget {
  const StremioAddonLogo({super.key, this.url, this.size = 36});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    // iOS `StremioAddonLogo`: `puzzlepiece.extension.fill` on the purple tile.
    final fallback = Center(child: SizedBox.square(dimension: size * 0.5, child: const PuzzlePieceGlyph()));
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size / 4),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFAF52DE), Color(0xFF8E3CC0)],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: url == null || url!.isEmpty
            ? fallback
            : Padding(
                padding: EdgeInsets.all(size * 0.1),
                child: Image(
                  image: sourceImageProvider(url!, cacheWidth: decodeWidth(context, size)),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => fallback,
                  frameBuilder: (context, child, frame, sync) => frame == null && !sync ? fallback : child,
                ),
              ),
      ),
    );
  }
}

Color _dotColor(SourceHealthDot dot) => switch (dot) {
  SourceHealthDot.green => const Color(0xFF34C759),
  SourceHealthDot.amber => const Color(0xFFFF9500),
  SourceHealthDot.red => const Color(0xFFFF3B30),
};

/// A logo with the health dot at its corner (the Browse source rows; iOS `SourceMark(name:url:tone: item.health.tone)`):
/// the bare logo with 22% corners, or the first letter on the theme colour, never the add-on tile. The 12-pt dot is
/// always drawn, grey (`.quiet`) until the add-on has a health record.
class _LogoWithDot extends ConsumerWidget {
  const _LogoWithDot({required this.addon, this.url});
  final InstalledStremioAddon addon;

  /// A CloudStream add-on's repository icon, in place of the manifest's logo.
  final String? url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = addonHealthLine(ref.watch(sourceHealthProvider), addon).tone;
    return SourceMark(name: addon.name, url: url ?? addon.manifest.logo, tone: tone);
  }
}

/// The add-ons and plugin repositories Browse › Sources lists for a kind whose name contains [query] (iOS
/// `BrowseSourcesView.addons`: `.addon` and `.pluginRepo` items of the tab that match). [animeOnly] keeps the add-ons
/// that take anime ids.
({List<InstalledStremioAddon> addons, List<SourcesAddonItem> repos}) stremioBrowseListedAddons(
  WidgetRef ref, {
  required String query,
  bool animeOnly = false,
}) {
  final hub = ref.watch(stremioHubProvider);
  final text = query.trim().toLowerCase();
  // Aniyomi extensions on this device are Anime sources; their add-on form only feeds Discover (iOS
  // `SourcesPageModel.addonItems` drops `LocalAniyomiAddons`).
  final local = {for (final a in ref.watch(stremioLocalAddonsProvider)) a.manifestUrl};
  final addons = [
    for (final a in hub.addons)
      if (!local.contains(a.key) &&
          (text.isEmpty || a.name.toLowerCase().contains(text)) &&
          CloudStreamModes.addonListed(
            anime: animeOnly,
            servesAnime: AnimeStremio.support(a.manifest) != AnimeStremioSupport.none ||
                ref.watch(stremioAddonAnimeKindProvider(a.ref.manifestUrl)) != null,
            types: ref.watch(stremioAddonExtensionTypesProvider(a.key)),
          ))
        a,
  ];
  // iOS `SourcesPageModel.addonItems`: the Nuvio and SkyStream plugin repositories and the CloudStream repositories of
  // the Yorin servers follow the add-ons, in Anime and Movies & TV alike.
  final repos = [
    for (final item in ref.watch(sourcesAddonItemsProvider))
      if (item.isRepository && (text.isEmpty || item.name.toLowerCase().contains(text))) item,
  ];
  return (addons: addons, repos: repos);
}

/// Browse > Sources in Anime and Movies & TV: the "Add-ons" section, a row per installed add-on with the STREMIO badge
/// and what it serves; a tap opens the add-on page. The mode's source list puts it after the sources and servers.
class StremioBrowseAddonsSection extends ConsumerStatefulWidget {
  const StremioBrowseAddonsSection({super.key, this.filter, this.animeOnly = false});

  /// The Browse search field's text: only add-ons whose name contains it show. Null follows Browse's search field
  /// (`browseSourcesQueryProvider`).
  final String? filter;

  /// Anime lists only the add-ons that take anime ids (iOS `SourcesLogic.addonTabs(servesAnime:)`).
  final bool animeOnly;

  @override
  ConsumerState<StremioBrowseAddonsSection> createState() => _StremioBrowseAddonsSectionState();
}

class _StremioBrowseAddonsSectionState extends ConsumerState<StremioBrowseAddonsSection> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(stremioHubProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final String searched = widget.filter ?? ref.watch(browseSourcesQueryProvider);
    final listed = stremioBrowseListedAddons(ref, query: searched, animeOnly: widget.animeOnly);
    // Add-ons hidden from Browse (Hide from Browse, synced) are left out; Manage sources and Settings show them again.
    final hiddenKeys = ref.watch(hiddenSourcesProvider);
    final addons = [for (final a in listed.addons) if (!hiddenKeys.contains(a.key)) a];
    final repos = listed.repos;
    if (addons.isEmpty && repos.isEmpty) return const SizedBox.shrink();
    final items = {for (final i in ref.watch(sourcesAddonItemsProvider)) i.id: i};
    // iOS `addonSections`: the add-ons (CloudStream ones under their repository's name), then the repositories apart.
    final split = CloudStreamRepoLogic.grouped(
      addons,
      group: (a) => items['addon:${a.key}']?.group,
      isLead: (_) => false,
    );
    // The same inset-grouped card as the sources above it (Browse's `List`; iOS `addonRow`: insets 4 + padding 2).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Native `CloudStreamBanner`: the add-on that runs CloudStream extensions is not installed.
        const CloudStreamUpdateGate(child: CloudStreamBanner()),
        if (split.plain.isNotEmpty)
          SourcesSection(
            header: context.l10n.browseAddons,
            separatorIndent: 68,
            children: [for (final addon in split.plain) _BrowseAddonRow(addon: addon, item: items['addon:${addon.key}'])],
          ),
        for (final group in split.groups)
          SourcesSection(
            header: group.name,
            separatorIndent: 68,
            children: [for (final addon in group.items) _BrowseAddonRow(addon: addon, item: items['addon:${addon.key}'])],
          ),
        if (repos.isNotEmpty)
          SourcesSection(
            header: context.l10n.browseManagedRepositories,
            separatorIndent: 68,
            children: [for (final repo in repos) _BrowseRepoRow(item: repo)],
          ),
      ],
    );
  }
}

/// An add-on row of Browse › Sources (iOS `addonRow`): an add-on with catalogs opens its titles, a stream-only one its
/// settings; a long press offers Add-on settings.
class _BrowseAddonRow extends ConsumerWidget {
  const _BrowseAddonRow({required this.addon, this.item});
  final InstalledStremioAddon addon;
  final SourcesAddonItem? item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final owner = ref.watch(stremioAddonOwnerProvider(addon.key));
    void settings() => pushStremioPage(context, StremioAddonPage(addonKey: addon.key));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => showYorinMenu(context, [
        ...sourceBrowseChoices(context, ref, [addon.key]),
        YorinMenuAction(label: context.l10n.browseAddonSettings, icon: CupertinoIcons.gear, symbol: 'gearshape', onTap: settings),
      ]),
      child: PressableRow(
        onTap: () => addon.manifest.catalogs.isNotEmpty
            ? pushStremioPage(context, StremioAddonBrowseScreen(addonKey: addon.key))
            : settings(),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
        minHeight: 44,
        child: Row(
          children: [
            _LogoWithDot(addon: addon, url: item?.iconUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(addon.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      SourceBadge(owner == null ? 'STREMIO' : 'CLOUDSTREAM'),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          addon.servesLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.caption.copyWith(color: palette.secondaryText),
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
    );
  }
}

/// A plugin or CloudStream repository row of Browse › Sources: it opens the plugins or the repository's extensions; a
/// CloudStream one offers Remove repository on a long press.
class _BrowseRepoRow extends ConsumerWidget {
  const _BrowseRepoRow({required this.item});
  final SourcesAddonItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: item.cloudStreamRepo == null ? null : () => showCloudStreamRepoRowMenu(context, ref, item),
      child: PressableRow(
        onTap: () => openAddonRepository(context, item),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
        minHeight: 44,
        child: Row(
          children: [
            SourceMark(name: item.name, tone: item.paused ? HealthTone.warn : HealthTone.quiet),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      SourceBadge(item.badge),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          item.paused ? context.l10n.browsePaused : item.detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.caption.copyWith(color: item.paused ? CupertinoColors.systemOrange : palette.secondaryText),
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
    );
  }
}

/// Extensions & Add-ons > Add-ons, as sections: a full-width tinted "Add add-on" button, then the installed add-ons
/// (long-press and drag to reorder, a switch each, a health dot), with the order's footer.
class StremioAddonsSections extends ConsumerStatefulWidget {
  const StremioAddonsSections({super.key});

  @override
  ConsumerState<StremioAddonsSections> createState() => _StremioAddonsSectionsState();
}

class _StremioAddonsSectionsState extends ConsumerState<StremioAddonsSections> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(stremioHubProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final hub = ref.watch(stremioHubProvider);
    final notifier = ref.read(stremioHubProvider.notifier);
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.xl),
          child: GestureDetector(
            onTap: () => showStremioAddSheet(context),
            child: Container(
              height: 48,
              decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.add, size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text(context.l10n.browseAddAddon, style: IosType.body.semibold.copyWith(color: accent)),
                ],
              ),
            ),
          ),
        ),
        if (hub.addons.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 6),
            child: Padding(
              padding: const EdgeInsets.only(left: Spacing.l),
              child: SectionHeaderText(context.l10n.browseInstalledHeaderPlain),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: palette.card(dark: context.isDark),
                child: ReorderableList(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: hub.addons.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final list = [...hub.addons];
                    list.insert(newIndex, list.removeAt(oldIndex));
                    notifier.reorder(list);
                  },
                  proxyDecorator: (child, _, _) => child,
                  itemBuilder: (context, index) {
                    final addon = hub.addons[index];
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey(addon.key),
                      index: index,
                      child: _AddonRow(addon: addon, divider: index > 0),
                    );
                  },
                ),
              ),
            ),
          ),
          SectionFooter(context.l10n.browseStreamsOrder),
        ],
      ],
    );
  }
}

/// An installed add-on: logo, name with a health dot, what it serves (or "Needs setting up again" in orange), switch.
class _AddonRow extends ConsumerWidget {
  const _AddonRow({required this.addon, required this.divider});
  final InstalledStremioAddon addon;
  final bool divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final status = ref.watch(sourceHealthStatusProvider(stremioHealthId(addon.manifest.id)));
    final dot = status.dot;
    final owner = ref.watch(stremioAddonOwnerProvider(addon.key));
    // iOS: a List row (minHeight 44) behind a NavigationLink, so a chevron after the switch, and the separator inset
    // to the text.
    final row = PressableRow(
        onTap: () => pushStremioPage(context, StremioAddonPage(addonKey: addon.key)),
        minHeight: 44,
        child: Row(
          children: [
            StremioAddonLogo(url: ref.watch(stremioAddonIconProvider(addon.key)) ?? addon.manifest.logo),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(addon.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                      ),
                      if (dot != null && dot != SourceHealthDot.green) ...[
                        const SizedBox(width: 6),
                        Semantics(
                          label: dot.label,
                          child: Container(width: 7, height: 7, decoration: BoxDecoration(color: _dotColor(dot), shape: BoxShape.circle)),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    addon.ref.needsSetup ? context.l10n.browseNeedsSetupAgain : addon.servesLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: addon.ref.needsSetup ? const Color(0xFFFF9500) : palette.secondaryText),
                  ),
                ],
              ),
            ),
            if (owner == null)
              CupertinoSwitch(
                value: addon.ref.enabled,
                activeTrackColor: palette.primary,
                onChanged: (value) => ref.read(stremioHubProvider.notifier).setEnabled(addon, value),
              ),
            const SizedBox(width: Spacing.s),
            Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: tertiaryLabel(context)),
          ],
        ),
      );
    if (!divider) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: Spacing.l + 36 + Spacing.m),
          child: Container(height: 0.5, color: palette.separator),
        ),
        row,
      ],
    );
  }
}

/// Opens the Add sheet: a hint, a rounded field (Paste when empty, Preview when filled; Go previews), the preview card
/// and Install (or Update add-on when one with the same id is installed).
Future<void> showStremioAddSheet(BuildContext context, {String initialLink = ''}) => showSourcesSheet<void>(
  context,
  title: context.l10n.browseAddAddon,
  doneLabel: context.l10n.commonCancel,
  heightFactor: 0.7,
  builder: (_) => StremioAddAddonSheet(initialLink: initialLink),
);

class StremioAddAddonSheet extends ConsumerStatefulWidget {
  const StremioAddAddonSheet({super.key, this.initialLink = ''});
  final String initialLink;

  @override
  ConsumerState<StremioAddAddonSheet> createState() => _StremioAddAddonSheetState();
}

class _StremioAddAddonSheetState extends ConsumerState<StremioAddAddonSheet> {
  late final _link = TextEditingController(text: widget.initialLink);
  StremioAddonPreview? _preview;
  var _loading = false;
  var _installing = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final text = _link.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
    });
    try {
      final preview = await ref.read(stremioHubProvider.notifier).preview(text);
      if (mounted) setState(() => _preview = preview);
    } on StremioNotAnAddon {
      if (mounted) setState(() => _error = context.l10n.browseNotAStremioAddon);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _install(StremioAddonPreview preview) async {
    setState(() => _installing = true);
    try {
      await ref.read(stremioHubProvider.notifier).install(preview);
      await HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final preview = _preview;
    final hub = ref.watch(stremioHubProvider);
    final replacing = preview != null && hub.addons.any((a) => a.manifest.id == preview.manifest.id);
    return ListView(
      padding: const EdgeInsets.all(20).plusBottomInset(context),
      children: [
        Text(
          context.l10n.browsePasteAddonLink,
          style: IosType.subheadline.copyWith(color: palette.secondaryText),
        ),
        const SizedBox(height: 16),
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(
                child: CupertinoTextField.borderless(
                  controller: _link,
                  placeholder: 'https://…/manifest.json',
                  padding: EdgeInsets.zero,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  textInputAction: TextInputAction.go,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _load(),
                  style: IosType.body.copyWith(color: palette.onSurface),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: () async {
                  if (_link.text.isEmpty) {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    _link.text = data?.text ?? '';
                  }
                  await _load();
                },
                child: Text(_link.text.isEmpty ? context.l10n.browsePaste : context.l10n.browsePreview, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: Color(0xFFFF9500)),
              const SizedBox(width: 6),
              Expanded(child: Text(_error!, style: IosType.footnote.copyWith(color: const Color(0xFFFF9500)))),
            ],
          ),
        ],
        if (_loading) const Padding(padding: EdgeInsets.only(top: 20), child: Center(child: CupertinoActivityIndicator())),
        if (preview != null) ...[
          const SizedBox(height: 16),
          StremioPreviewCard(preview: preview),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _installing ? null : () => _install(preview),
            child: Container(
              height: 50,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: palette.primary.withValues(alpha: _installing ? 0.5 : 1), shape: const StadiumBorder()),
              child: Text(replacing ? context.l10n.browseUpdateAddon : context.l10n.browseInstall, style: IosType.headline.copyWith(color: palette.onPrimary)),
            ),
          ),
        ],
      ],
    );
  }
}

/// The preview card: 48 logo, name, `v1.2.0 · host`, description (4 lines), capsules for types (grey) and resources
/// (tinted), an orange line when configuration is required.
class StremioPreviewCard extends StatelessWidget {
  const StremioPreviewCard({super.key, required this.preview});
  final StremioAddonPreview preview;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final manifest = preview.manifest;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StremioAddonLogo(url: manifest.logo, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(manifest.name, style: IosType.headline.copyWith(color: palette.onSurface)),
                    Text(
                      'v${manifest.version} · ${StremioSecrets.host(preview.url)}',
                      style: IosType.caption.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (manifest.description != null && manifest.description!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(manifest.description!, maxLines: 4, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final type in manifest.types) _capsule(context, TvDiscoverText.typeName(type), tinted: false),
              for (final resource in manifest.resourceNames) _capsule(context, _capitalize(resource), tinted: true),
            ],
          ),
          if (manifest.configurationRequired) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(CupertinoIcons.gear_solid, size: 13, color: Color(0xFFFF9500)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    context.l10n.browseAddonNeedsSetup,
                    style: IosType.footnote.copyWith(color: const Color(0xFFFF9500)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _capitalize(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

  Widget _capsule(BuildContext context, String title, {required bool tinted}) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: tinted ? palette.primary.withValues(alpha: 0.14) : palette.onSurface.withValues(alpha: 0.07),
      ),
      child: Text(title, style: IosType.caption.medium.copyWith(color: tinted ? accent : palette.secondaryText)),
    );
  }
}

/// The add-on page: centred logo, name, version and host, Built in, description; Enabled, Configure and Paste a new
/// link for configurable add-ons; "Show on Discover" per catalog; Types, Provides, Health; Remove add-on.
class StremioAddonPage extends ConsumerWidget {
  const StremioAddonPage({super.key, required this.addonKey});
  final String addonKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final addon = ref.watch(stremioHubProvider.select((s) => s.byKey(addonKey)));
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(addon?.name ?? context.l10n.browseAddon),
        backgroundColor: palette.background.withValues(alpha: 0.92),
      ),
      child: addon == null
          ? Center(child: EmptyStateView(icon: CupertinoIcons.cube, title: context.l10n.browseAddonRemoved))
          : _content(context, ref, addon),
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, InstalledStremioAddon addon) {
    final palette = context.palette;
    final hub = ref.read(stremioHubProvider.notifier);
    final manifest = addon.manifest;
    final owner = ref.watch(stremioAddonOwnerProvider(addon.key));
    final isLocal = ref.read(stremioLocalAddonsProvider).any((l) => l.manifestUrl == addon.key);
    final discover = ref.watch(tvDiscoverPrefsProvider);
    final catalogs = [
      for (final c in manifest.catalogs)
        if (TvDiscoverRows.rowId(manifest.id, c) case final rowId?) (c, rowId),
    ];
    final health = ref.watch(sourceHealthProvider);
    return ListView(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 56, bottom: Spacing.xxl).plusBottomInset(context),
      children: [
        _intro(context, addon),
        if (isLocal)
          GroupedSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Text(
                  context.l10n.browseAniyomiOnDevice(defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'other'),
                  style: IosType.footnote.copyWith(color: palette.secondaryText),
                ),
              ),
            ],
          )
        else ...[
          if (owner != null) ...[
            GroupedSection(
              children: [
                Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Row(
                    children: [
                      // SF `server.rack` (native StremioAddonPage's owner Label).
                      SfSymbol('server.rack', size: 18, color: owner.isPaused ? const Color(0xFFFF9500) : palette.onSurface, fallback: serverRackIcon),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          owner.isCompanion
                              ? (owner.isPaused ? context.l10n.browseCsPausedLong : context.l10n.browseCsViaAddon)
                              : (owner.isPaused ? context.l10n.browsePausedNotAnswering(owner.name) : context.l10n.browseRunsOn(owner.name)),
                          style: IosType.body.copyWith(color: owner.isPaused ? const Color(0xFFFF9500) : palette.onSurface),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SectionFooter(owner.isCompanion ? context.l10n.browseCsManagedLong : context.l10n.browseManagedByServer),
          ],
          if (owner == null)
            GroupedSection(
              children: [
                SwitchRow(title: context.l10n.browseEnabled, value: addon.ref.enabled, onChanged: (value) => hub.setEnabled(addon, value)),
                if (manifest.configurable) ...[
                  _action(
                    context,
                    context.l10n.browseConfigure,
                    addon.ref.needsSetup
                        ? null
                        : () => ref.read(stremioOpenUrlProvider)(StremioRoutes.configureUrl(addon.ref.manifestUrl)),
                  ),
                  _action(context, context.l10n.browsePasteNewLink, () => showStremioAddSheet(context)),
                ],
              ],
            ),
        ],
        if (catalogs.isNotEmpty)
          GroupedSection(
            header: context.l10n.browseShowOnDiscover,
            children: [
              for (final (catalog, rowId) in catalogs)
                SwitchRow(
                  title: catalog.name,
                  subtitle: TvDiscoverText.typeName(catalog.type),
                  value: !discover.hidden.contains(rowId),
                  onChanged: (_) => ref.read(tvDiscoverPrefsProvider.notifier).toggle(rowId),
                ),
            ],
          ),
        GroupedSection(
          header: context.l10n.browseAbout,
          children: [
            _labeled(context, context.l10n.browseTypes, manifest.types.map(TvDiscoverText.typeName).join(', ')),
            _labeled(context, context.l10n.browseProvides, addon.servesLine),
            _labeled(context, context.l10n.browseHealth, _healthText(ref, addon, health)),
          ],
        ),
        if (owner == null && !isLocal)
          GroupedSection(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _confirmRemoval(context, ref, addon),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
                  alignment: Alignment.centerLeft,
                  child: Text(context.l10n.browseRemoveAddon, style: IosType.body.copyWith(color: const Color(0xFFFF3B30))),
                ),
              ),
            ],
          ),
      ],
    );
  }

  /// Centred logo, name, version and host, "Built in", the description.
  Widget _intro(BuildContext context, InstalledStremioAddon addon) {
    final palette = context.palette;
    final manifest = addon.manifest;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
      child: Column(
        children: [
          Consumer(
            builder: (context, ref, _) => StremioAddonLogo(url: ref.watch(stremioAddonIconProvider(addon.key)) ?? manifest.logo, size: 72),
          ),
          const SizedBox(height: 8),
          Text(manifest.name, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          const SizedBox(height: 8),
          Text(
            'v${manifest.version} · ${StremioSecrets.host(addon.ref.manifestUrl)}',
            style: IosType.footnote.copyWith(color: palette.secondaryText),
          ),
          if (addon.isBuiltIn) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.08)),
              child: Text(context.l10n.browseBuiltIn, style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
            ),
          ],
          if (manifest.description != null && manifest.description!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(manifest.description!, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          ],
          if (addon.ref.needsSetup) ...[
            const SizedBox(height: 8),
            Text(context.l10n.browseNeedsSetupAgain, style: IosType.footnote.semibold.copyWith(color: const Color(0xFFFF9500))),
          ],
        ],
      ),
    );
  }

  Widget _action(BuildContext context, String label, VoidCallback? onTap) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: IosType.body.copyWith(color: onTap == null ? palette.secondaryText : palette.readableAccent(palette.background)),
        ),
      ),
    );
  }

  Widget _labeled(BuildContext context, String label, String value) {
    final palette = context.palette;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
      child: Row(
        children: [
          Text(label, style: IosType.body.copyWith(color: palette.onSurface)),
          const SizedBox(width: Spacing.l),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: IosType.body.copyWith(color: palette.secondaryText)),
          ),
        ],
      ),
    );
  }

  /// "Working", "Not used yet", "Some requests failed", "Not responding" (+ the last error).
  String _healthText(WidgetRef ref, InstalledStremioAddon addon, SourceHealthState health) {
    final id = stremioHealthId(addon.manifest.id);
    final status = health.status(id);
    final summary = SourceHealthLogic.errorSummary(health.records[id]);
    final base = switch (status) {
      SourceHealthStatus.unknown => currentL10n().browseNotUsedYet,
      SourceHealthStatus.healthy => currentL10n().browseLineWorking,
      SourceHealthStatus.degraded || SourceHealthStatus.needsCloudflare => currentL10n().browseSomeRequestsFailed,
      SourceHealthStatus.failing || SourceHealthStatus.dead => currentL10n().browseNotResponding,
    };
    if (status == SourceHealthStatus.healthy || status == SourceHealthStatus.unknown || summary == null) return base;
    return '$base · $summary';
  }

  Future<void> _confirmRemoval(BuildContext context, WidgetRef ref, InstalledStremioAddon addon) async {
    final remove = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(context.l10n.browseRemoveNameQuestion(addon.manifest.name)),
        content: Text(context.l10n.browseTitlesStay),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(context).pop(false), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.of(context).pop(true), child: Text(context.l10n.browseRemoveAddon)),
        ],
      ),
    );
    if (remove != true) return;
    await ref.read(stremioHubProvider.notifier).remove(addon);
    if (context.mounted) Navigator.of(context).maybePop();
  }
}
