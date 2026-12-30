/// One section of the Sources hub: Sources has the manga Extensions page's structure (Manage repositories, updates,
/// installed, available by language) with type chips; Add-ons and Servers are other features' lists, mounted through
/// [MediaSourcesSectionPage.addons] and [MediaSourcesSectionPage.servers] (port of `MediaExtensionsView.swift`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../design/haptics.dart';

import '../../data/db/media_records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/states.dart';
import '../../sources/media/media_providers.dart';
import '../media_providers/ui/provider_widgets.dart';
import '../sources/sheet_frame.dart' show SectionFooter;
import '../sources/source_widgets.dart';
import 'media_extensions_model.dart';
import 'media_source_picker.dart' show UnverifiedBadge;
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../sources/runtime/http_client.dart' show SourceHttpClient;
import '../browse/swipe_actions.dart';
import '../onboarding/onboarding_pages.dart' show repositoryHub;
import '../sources/repository_siblings.dart' show repositoryLabel;
import '../sources/source_links.dart';
import '../sources/repositories.dart' show sourceRepositoriesProvider, installErrorText;
import '../../sources/mihon/mihon_sources.dart' show mihonSupportedProvider;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:url_launcher/url_launcher.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

enum MediaSourcesSegment {
  sources,
  addons,
  servers;

  String get title => switch (this) {
        sources => currentL10n().mediaSources,
        addons => currentL10n().mediaStremioAddons,
        servers => currentL10n().mediaYourServersFolders,
      };
}

class MediaSourcesSectionPage extends ConsumerStatefulWidget {
  const MediaSourcesSectionPage({
    super.key,
    required this.segment,
    this.addons,
    this.servers,
    this.onOpenSettings,
    this.onFindRepositories,
  });

  final MediaSourcesSegment segment;

  /// The Stremio add-ons list (the Stremio feature's sections), shown under "Add-ons".
  final WidgetBuilder? addons;

  /// The media servers, shared folders and Suwayomi servers lists.
  final WidgetBuilder? servers;

  /// Opens an installed source's settings (`MediaSourceSettingsView`).
  final void Function(BuildContext context, int sourceId, String name)? onOpenSettings;

  /// "Find repositories" (the community list).
  final VoidCallback? onFindRepositories;

  @override
  ConsumerState<MediaSourcesSectionPage> createState() => _MediaSourcesSectionPageState();
}

class _MediaSourcesSectionPageState extends ConsumerState<MediaSourcesSectionPage> {
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.segment == MediaSourcesSegment.sources) {
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(mediaExtensionsProvider.notifier).refresh());
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// iOS `navigate(.mediaSourcesSection(.addons))` from the repositories page.
  void _openAddons() => Navigator.of(context).push(
    YorinPageRoute<void>(
      builder: (_) => MediaSourcesSectionPage(
        segment: MediaSourcesSegment.addons,
        addons: widget.addons,
        servers: widget.servers,
        onOpenSettings: widget.onOpenSettings,
        onFindRepositories: widget.onFindRepositories,
      ),
    ),
  );

  Future<void> _tap(ExtensionRow row) async {
    final notifier = ref.read(mediaExtensionsProvider.notifier);
    if (row.installed && !row.hasUpdate) {
      notifier.uninstall(row.id);
    } else if (!row.entry.isVerified && !row.installed) {
      final ok = await showCupertinoDialog<bool>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(context.l10n.mediaInstallUnverifiedTitle),
          content: Text(context.l10n.mediaInstallUnverifiedMessage),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(false), child: Text(context.l10n.commonCancel)),
            CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(true), child: Text(context.l10n.mediaInstall)),
          ],
        ),
      );
      if (ok == true) notifier.install(row.entry);
    } else {
      notifier.install(row.entry);
    }
  }

  List<ExtensionRow> _matching(List<ExtensionRow> rows) {
    final q = _query.text.trim().toLowerCase();
    return q.isEmpty ? rows : rows.where((r) => r.entry.name.toLowerCase().contains(q)).toList();
  }

  String _typeTitle(String type) => switch (type) {
    'all' => context.l10n.mediaTypeAll,
    'tv' => context.l10n.mediaTypeTv,
    _ => type.isEmpty ? type : type[0].toUpperCase() + type.substring(1),
  };

  Widget _rows(String title, List<ExtensionRow> rows, MediaExtensionsState state) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return GroupedSection(
      header: title,
      children: [
        for (final row in rows)
          _ExtensionRowView(
            row: row,
            busy: state.busy.contains(row.id),
            onAction: () => _tap(row),
            onSettings: widget.onOpenSettings == null || !row.installed || !row.entry.hasSettings
                ? null
                : () => widget.onOpenSettings!(context, row.id, row.entry.name),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final segment = widget.segment;
    final palette = context.palette;
    if (segment == MediaSourcesSegment.addons) {
      return SettingsPage(title: segment.title, children: [if (widget.addons != null) Builder(builder: widget.addons!)]);
    }
    if (segment == MediaSourcesSegment.servers) {
      return SettingsPage(title: segment.title, children: [if (widget.servers != null) Builder(builder: widget.servers!)]);
    }
    final state = ref.watch(mediaExtensionsProvider);
    final notifier = ref.read(mediaExtensionsProvider.notifier);
    return SettingsPage(
      title: segment.title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.m),
          child: SearchFieldRow(controller: _query, placeholder: context.l10n.mediaSearchSources, onChanged: (_) => setState(() {})),
        ),
        GroupedSection(
          children: [
            PressableRow(
              onTap: () => Navigator.of(context).push(
                YorinPageRoute<void>(builder: (_) => MediaRepositoriesPage(onChange: () => notifier.refresh(reload: true), onFind: widget.onFindRepositories, onOpenAddons: _openAddons)),
              ),
              child: Row(
                children: [
                  Icon(CupertinoIcons.list_bullet, size: 20, color: palette.readableAccent(palette.background)),
                  const SizedBox(width: Spacing.m),
                  Expanded(child: Text(context.l10n.mediaManageRepositories, style: IosType.body.copyWith(color: palette.onSurface))),
                  Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
                ],
              ),
            ),
          ],
        ),
        SectionFooter(context.l10n.mediaSourcesFooter),
        if (state.types.length > 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.m),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final type in state.types)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _TypeChip(title: _typeTitle(type), selected: state.typeFilter == type, onTap: () => notifier.setTypeFilter(type)),
                    ),
                ],
              ),
            ),
          ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
            child: Row(
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: Color(0xFFFF9500)),
                const SizedBox(width: 8),
                Expanded(child: Text(state.error!, style: IosType.subheadline.copyWith(color: const Color(0xFFFF9500)))),
              ],
            ),
          ),
        for (final failure in state.failures)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.s),
            child: Row(
              children: [
                Icon(CupertinoIcons.wifi_exclamationmark, size: 14, color: palette.secondaryText),
                const SizedBox(width: 6),
                Expanded(child: Text(failure, style: IosType.footnote.copyWith(color: palette.secondaryText))),
              ],
            ),
          ),
        _rows(context.l10n.mediaUpdates, _matching(state.updates), state),
        _rows(context.l10n.mediaInstalled, _matching(state.installed), state),
        for (final section in state.available) _rows(section.title, _matching(section.rows), state),
        if (state.loading && state.rows.isEmpty)
          const Padding(padding: EdgeInsets.all(Spacing.xl), child: Center(child: CupertinoActivityIndicator()))
        else if (!state.loading && state.rows.isEmpty && state.error == null)
          EmptyStateView(
            icon: CupertinoIcons.cube_box,
            title: context.l10n.mediaNoSources,
            message: context.l10n.mediaNoRepositoriesYet,
            actions: [
              BorderedButton(
                label: context.l10n.mediaAddARepository,
                onPressed: () => Navigator.of(context).push(
                  YorinPageRoute<void>(builder: (_) => MediaRepositoriesPage(onChange: () => notifier.refresh(reload: true), onFind: widget.onFindRepositories, onOpenAddons: _openAddons)),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.title, required this.selected, required this.onTap});

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: ShapeDecoration(
          color: selected ? palette.primary : palette.onSurface.withValues(alpha: 0.08),
          shape: const StadiumBorder(),
        ),
        child: Text(title, style: IosType.subheadline.semibold.copyWith(color: selected ? palette.onPrimary : palette.onSurface)),
      ),
    );
  }
}

/// One source in the Extensions list: icon, name, language, version and type, badges, and its action.
class _ExtensionRowView extends StatelessWidget {
  const _ExtensionRowView({required this.row, required this.busy, required this.onAction, this.onSettings});

  final ExtensionRow row;
  final bool busy;
  final VoidCallback onAction;
  final VoidCallback? onSettings;

  String _actionTitle(L10n l10n) => row.hasUpdate ? l10n.mediaUpdate : (row.installed ? l10n.commonRemove : l10n.mediaInstall);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final entry = row.entry;
    final destructive = row.installed && !row.hasUpdate;
    final tint = destructive ? const Color(0xFFFF3B30) : palette.readableAccent(palette.background);
    final facts = [entry.lang.toUpperCase(), 'v${entry.version}', ...entry.types.map((t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1))].join(' · ');
    return PressableRow(
      minHeight: 56,
      child: Row(
        children: [
          SourceIconView(name: entry.name, url: entry.iconUrl?.toString(), size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface))),
                    if (entry.nsfw) ...[
                      const SizedBox(width: 6),
                      Text('18+', style: IosType.caption2.bold.copyWith(color: const Color(0xFFFF3B30))),
                    ],
                  ],
                ),
                Text(facts, style: IosType.caption.copyWith(color: palette.secondaryText)),
                if (!entry.isVerified) const Padding(padding: EdgeInsets.only(top: 3), child: UnverifiedBadge()),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (busy)
            const CupertinoActivityIndicator()
          else if (!entry.isSupported)
            Text(context.l10n.mediaNeedsUpdate, style: IosType.caption.copyWith(color: palette.secondaryText))
          else ...[
            if (onSettings != null)
              Semantics(
                button: true,
                label: context.l10n.mediaExtensionSettingsNamed(entry.name),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSettings,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Icon(CupertinoIcons.gear, size: 20, color: palette.readableAccent(palette.background)),
                  ),
                ),
              ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: ShapeDecoration(color: tint.withValues(alpha: 0.14), shape: const StadiumBorder()),
                child: Text(_actionTitle(context.l10n), style: IosType.subheadline.semibold.copyWith(color: tint)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Media repositories: add by URL (the format is detected), see each one's format, remove.
class MediaRepositoriesPage extends ConsumerStatefulWidget {
  const MediaRepositoriesPage({super.key, this.onChange, this.onFind, this.onOpenAddons});

  final VoidCallback? onChange;

  /// "Find repositories"; null opens the community list in the browser (iOS `FindRepositoriesButton`).
  final VoidCallback? onFind;

  /// "Open Add-ons and plugins" after an Aniyomi link (iOS `navigate(.mediaSourcesSection(.addons))`), called after
  /// this page is popped; null hides the button.
  final VoidCallback? onOpenAddons;

  @override
  ConsumerState<MediaRepositoriesPage> createState() => _MediaRepositoriesPageState();
}

class _MediaRepositoriesPageState extends ConsumerState<MediaRepositoriesPage> {
  final _text = TextEditingController();
  List<MediaSourceRepoRecord> _repos = const [];
  var _adding = false;
  String? _message;

  /// iOS `refusedKind`: what the last refused link was; an Aniyomi one offers "Open Add-ons and plugins".
  ApkFamily? _refused;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final manager = await ref.read(mediaSourceManagerProvider.future);
    final repos = await manager.repositories();
    if (mounted) setState(() => _repos = repos);
  }

  Future<void> _add() async {
    final result = MediaRepoInput.validate(_text.text, existing: [for (final r in _repos) r.url]);
    switch (result) {
      case RepoInputFailed(:final problem):
        setState(() => _message = problem.message);
        Haptics.play(HapticEvent.warning);
      case RepoInputOk(:final url):
        setState(() => _refused = null);
        // Android runs Mihon's and Aniyomi's extensions: such a repository joins the Anime or Manga extension
        // repositories as native does, and a failure says why.
        if (await _addDevice(url)) return;
        // iOS `RepositoryLinkCheck.kind(url:)`: a link the address already tells is refused before anything is fetched.
        final family = defaultTargetPlatform == TargetPlatform.android ? null : RepositoryLinkCheck.familyOfUrl(url.toString());
        if (family != null) {
          _refuse(family);
          return;
        }
        setState(() {
          _adding = true;
          _message = null;
        });
        try {
          final manager = await ref.read(mediaSourceManagerProvider.future);
          final index = await manager.addRepository(url);
          _text.clear();
          if (mounted) setState(() => _message = MediaExtensions.addedLine(index.name, index.entries.length));
          Haptics.play(HapticEvent.success);
          await _load();
          widget.onChange?.call();
        } catch (e) {
          final network = MediaRepoInput.networkErrorText(e);
          if (network != null) {
            if (mounted) setState(() => _message = network);
            Haptics.play(HapticEvent.failure);
          } else {
            if (defaultTargetPlatform == TargetPlatform.android) {
              if (mounted) setState(() => _message = context.l10n.browseCouldNotReadRepo(installErrorText(e)));
              Haptics.play(HapticEvent.failure);
            } else {
              _refuse(RepositoryLinkCheck.familyOf(url.toString(), await _body(url)));
            }
          }
        } finally {
          if (mounted) setState(() => _adding = false);
        }
    }
  }

  /// Android: a Mihon or Aniyomi extension repository (as its address or what it serves shows) is added to the
  /// device's repositories. True when [url] was one, added or not; false leaves it to the media sources.
  Future<bool> _addDevice(Uri url) async {
    if (defaultTargetPlatform != TargetPlatform.android || !ref.read(mihonSupportedProvider)) return false;
    final repositories = ref.read(sourceRepositoriesProvider);
    final address = DeviceRepositoryLink.normalise(url.toString());
    setState(() {
      _adding = true;
      _message = null;
    });
    try {
      final body = await repositories.fetch(address);
      if (SourceLinks.detectLink(address, fetched: body) != SourceLinkKind.unsupported) return false;
      try {
        final repo = await repositories.addDeviceRepository(address);
        _text.clear();
        final name = repo.name.isEmpty ? repositoryLabel(Uri.parse(address)) : repo.name;
        if (mounted) setState(() => _message = MediaExtensions.addedLine(name, repo.extensions.length));
        Haptics.play(HapticEvent.success);
        widget.onChange?.call();
      } catch (e) {
        if (mounted) setState(() => _message = context.l10n.browseCouldNotReadRepo(installErrorText(e)));
        Haptics.play(HapticEvent.failure);
      }
      return true;
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  /// Explains why the link can't be added (iOS `refuse`). [family] null is `.unusable`.
  void _refuse(ApkFamily? family) {
    if (!mounted) return;
    setState(() {
      _refused = family;
      _message = RepositoryLinkCheck.message(family, field: RepositoryField.media);
    });
    Haptics.play(HapticEvent.failure);
  }

  /// What the link serves, fetched again to explain a failed add; null for an error status or no answer.
  static Future<List<int>?> _body(Uri url) async {
    try {
      final response = await SourceHttpClient().get(url, ensureSuccess: false);
      return response.status >= 200 && response.status < 300 ? response.bytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _remove(MediaSourceRepoRecord repo) async {
    final manager = await ref.read(mediaSourceManagerProvider.future);
    final url = Uri.tryParse(repo.url);
    if (url == null) return;
    final installed = [
      for (final s in manager.installedSources())
        if (_same(s.entry.repository.toString(), repo.url)) s,
    ];
    var uninstall = false;
    if (installed.isNotEmpty) {
      if (!mounted) return;
      final choice = await showCupertinoModalPopup<int>(
        context: context,
        builder: (sheet) => CupertinoActionSheet(
          title: Text(context.l10n.mediaRemoveRepoTitle(repo.name.isEmpty ? context.l10n.mediaThisRepository : repo.name)),
          message: Text(context.l10n.mediaRemoveRepoMessage),
          actions: [
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.of(sheet).pop(1),
              child: Text(context.l10n.mediaRemoveWithSources(installed.length)),
            ),
            CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(2), child: Text(context.l10n.mediaRemoveKeepSources)),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(), child: Text(context.l10n.commonCancel)),
        ),
      );
      if (choice == null) return;
      uninstall = choice == 1;
    }
    if (uninstall) {
      for (final s in installed) {
        await manager.uninstall(s.id);
      }
    }
    await manager.removeRepository(url);
    await _load();
    widget.onChange?.call();
  }

  static bool _same(String a, String b) {
    String norm(String s) {
      var v = s.toLowerCase();
      while (v.endsWith('/')) {
        v = v.substring(0, v.length - 1);
      }
      return v.replaceFirst('http://', 'https://');
    }

    return norm(a) == norm(b);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SettingsPage(
      title: context.l10n.mediaRepositories,
      children: [
        GroupedSection(
          header: context.l10n.mediaAddHeader,
          children: [
            Padding(
              padding: const EdgeInsets.all(Spacing.m),
              child: FieldBox(controller: _text, placeholder: 'https://…/index.json', keyboardType: TextInputType.url, onSubmitted: (_) => _add()),
            ),
            ListenableBuilder(
              listenable: _text,
              builder: (_, _) {
                final empty = _text.text.trim().isEmpty;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _adding || empty ? null : _add,
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    child: _adding
                        ? const CupertinoActivityIndicator()
                        : Text(context.l10n.mediaAddRepository, style: IosType.body.copyWith(color: empty ? palette.secondaryText : palette.primary)),
                  ),
                );
              },
            ),
            if (_refused == ApkFamily.aniyomi && widget.onOpenAddons != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenAddons!();
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  child: Text(context.l10n.mediaOpenAddonsPlugins, style: IosType.body.copyWith(color: palette.primary)),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
          child: Text(
            _message ?? context.l10n.mediaRepoFieldFooter,
            style: IosType.footnote.copyWith(color: _message != null ? const Color(0xFFFF9500) : palette.secondaryText),
          ),
        ),
        GroupedSection(
          header: context.l10n.mediaRepositories,
          children: [
            for (final repo in _repos)
              // iOS: a trailing swipe "Remove" and a context-menu "Remove" (trash).
              SwipeActionsRow(
                actions: [SwipeAction(label: context.l10n.commonRemove, color: CupertinoColors.systemRed, onTap: () => _remove(repo))],
                child: YorinContextMenu(
                  entries: () => [
                    YorinMenuAction(label: context.l10n.commonRemove, icon: CupertinoIcons.trash, symbol: 'trash', destructive: true, onTap: () => _remove(repo)),
                  ],
                  previewBackground: palette.card(dark: context.isDark),
                  child: PressableRow(
                    minHeight: 56,
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            repo.name.isEmpty ? (Uri.tryParse(repo.url) == null ? repo.url : repositoryLabel(Uri.parse(repo.url))) : repo.name,
                            style: IosType.body.copyWith(color: palette.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Text(repo.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(color: palette.secondaryText)),
                          const SizedBox(height: 2),
                          Text(MediaRepoInput.formatLabel(repo.kind), style: IosType.caption.copyWith(color: palette.secondaryText)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_repos.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Text(context.l10n.mediaNoRepositories, style: IosType.body.copyWith(color: palette.secondaryText)),
              ),
          ],
        ),
        // iOS: `FindRepositoriesButton()` in the section footer, always: a borderless subheadline button.
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.xl),
          child: Align(
            alignment: Alignment.centerLeft,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              onPressed: widget.onFind ?? () => launchUrl(repositoryHub, mode: LaunchMode.externalApplication),
              child: Text(context.l10n.mediaFindRepositories, style: IosType.subheadline.copyWith(color: palette.primary)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Used by the hub's empty states.
class SourcesHubExplainer extends StatelessWidget {
  const SourcesHubExplainer({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GroupedSection(
      children: [
        Padding(
          padding: const EdgeInsets.all(Spacing.l),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: palette.readableAccent(palette.background)),
              const SizedBox(width: Spacing.m),
              Expanded(child: Text(text, style: IosType.subheadline.copyWith(color: palette.secondaryText))),
            ],
          ),
        ),
      ],
    );
  }
}
