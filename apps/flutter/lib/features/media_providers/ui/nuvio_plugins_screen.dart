/// Extensions & Add-ons › Plugins: Nuvio-format plugin repositories (`docs/NUVIO_PLUGINS.md`) and SkyStream ones
/// (`docs/CLOUDSTREAM_SKYSTREAM.md`). Add a repository by its link; each provider has a switch; Update downloads the
/// manifest and scripts again; Remove drops it. The user's TMDB key (optional) lets plugins find titles that have no
/// TMDB id (port of `NuvioPluginsView`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/states.dart';
import '../../../domain/media/media_language.dart';
import '../../cloudstream_companion/companion_hub.dart' show cloudStreamCompanionProvider;
import '../../cloudstream_companion/companion_ui.dart' show addCloudStreamRepository;
import '../../sources/sheet_frame.dart';
import '../../sources/source_links.dart';
import '../core/nuvio_manifest.dart';
import '../core/skystream.dart';
import '../nuvio_plugins.dart';
import '../providers.dart';
import 'provider_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';


/// "SkyStream · v1.0 · host" under a repository.
String nuvioFacts(NuvioManifest? manifest, String url) => [
  if (manifest?.isSkyStream ?? false) 'SkyStream',
  if (manifest?.version != null) 'v${manifest!.version}',
  if (Uri.tryParse(url)?.host case final host? when host.isNotEmpty) host,
].join(' · ');

class NuvioPluginsScreen extends ConsumerStatefulWidget {
  const NuvioPluginsScreen({super.key});

  @override
  ConsumerState<NuvioPluginsScreen> createState() => _NuvioPluginsScreenState();
}

class _NuvioPluginsScreenState extends ConsumerState<NuvioPluginsScreen> {
  String? _busy;
  String? _error;

  Future<void> _update(NuvioPlugins plugins, NuvioRepoState repo) async {
    setState(() {
      _busy = repo.url;
      _error = null;
    });
    try {
      await plugins.update(repo.url);
    } catch (e) {
      _error = SkyStream.errorText(e);
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _confirmRemove(NuvioPlugins plugins, NuvioRepoState repo) async {
    final remove = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(context.l10n.mediaRemoveThisRepository),
        message: Text(context.l10n.mediaPluginsDeleted),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(sheet).pop(true),
            child: Text(context.l10n.commonRemove),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (remove ?? false) plugins.remove(repo.url);
  }

  Future<void> _editKey(NuvioPlugins plugins) async {
    final controller = TextEditingController();
    final save = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.mediaTmdbApiKey),
        content: Padding(
          padding: const EdgeInsets.only(top: Spacing.s),
          child: Column(
            children: [
              Text(context.l10n.mediaTmdbKeyPrompt),
              const SizedBox(height: Spacing.s),
              CupertinoTextField(controller: controller, placeholder: context.l10n.mediaApiKey, obscureText: true, autocorrect: false),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(dialog).pop(true), child: Text(context.l10n.commonSave)),
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(false), child: Text(context.l10n.commonCancel)),
        ],
      ),
    );
    final text = controller.text;
    controller.dispose();
    if (save ?? false) await plugins.setTmdbKey(text);
  }

  @override
  Widget build(BuildContext context) {
    final pluginsAsync = ref.watch(nuvioPluginsProvider);
    final repos = ref.watch(nuvioReposProvider).value ?? const <NuvioRepoState>[];
    final plugins = pluginsAsync.value;
    return SettingsPage(
      title: context.l10n.mediaPlugins,
      previousTitle: context.l10n.mediaSources,
      children: [
        if (plugins == null)
          pluginsAsync.hasError ? ErrorStateView(message: describeError(pluginsAsync.error!)) : const LoadingView()
        else ...[
          TintedActionButton(
            icon: CupertinoIcons.add,
            label: context.l10n.mediaAddRepository,
            onPressed: () => showNuvioAddRepositorySheet(context),
          ),
          SectionFooter(context.l10n.mediaPluginsNote),
          if (_error != null) GroupedSection(children: [WarningLine(_error!)]),
          for (final repo in repos) _repoSection(plugins, repo),
          if (repos.isEmpty)
            EmptyStateView(
              icon: CupertinoIcons.square_grid_2x2,
              title: context.l10n.mediaNoPlugins,
              message: context.l10n.mediaNoPluginsMessage,
            ),
          GroupedSection(
            children: [ValueRow(title: context.l10n.mediaTmdbApiKey, value: plugins.tmdbKey == null ? context.l10n.mediaNotSet : context.l10n.mediaSaved, onTap: () => _editKey(plugins))],
          ),
          SectionFooter(context.l10n.mediaTmdbFooter),
        ],
      ],
    );
  }

  Widget _repoSection(NuvioPlugins plugins, NuvioRepoState repo) {
    final palette = context.palette;
    final manifest = plugins.manifest(repo);
    final accent = palette.readableAccent(palette.background);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupedSection(
          header: manifest?.name ?? repo.url,
          children: [
            for (final entry in manifest?.providers ?? const <NuvioProviderEntry>[]) _ProviderRow(plugins: plugins, repo: repo, entry: entry),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
              child: Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _busy == null ? () => _update(plugins, repo) : null,
                    child: SizedBox(
                      height: 36,
                      child: _busy == repo.url
                          ? const CupertinoActivityIndicator()
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.refresh, size: 16, color: accent),
                                const SizedBox(width: 6),
                                Text(context.l10n.mediaUpdate, style: IosType.body.copyWith(color: accent)),
                              ],
                            ),
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _confirmRemove(plugins, repo),
                    child: SizedBox(
                      height: 36,
                      child: Center(child: Text(context.l10n.commonRemove, style: IosType.body.copyWith(color: const Color(0xFFFF3B30)))),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Transform.translate(
          offset: const Offset(0, -Spacing.m),
          child: SectionFooter(nuvioFacts(manifest, repo.url)),
        ),
      ],
    );
  }
}

/// A provider: name, what it serves and its state, the switch (off and disabled where it can't run).
class _ProviderRow extends StatelessWidget {
  const _ProviderRow({required this.plugins, required this.repo, required this.entry});

  final NuvioPlugins plugins;
  final NuvioRepoState repo;
  final NuvioProviderEntry entry;

  String _subtitle(NuvioProviderState? state, L10n l10n) {
    if (!entry.enabled) return l10n.mediaTurnedOffByRepo;
    if (entry.disabled(plugins.platform)) return l10n.mediaNotAvailableOn(_platformName(plugins.platform, l10n));
    final error = state?.error;
    if (error != null) return state?.sha256 == null ? error : l10n.mediaKeptPreviousScript(error);
    final types = entry.supportedTypes.isEmpty
        ? l10n.mediaMoviesTv
        : entry.supportedTypes.map((t) => t == NuvioMediaType.movie ? l10n.mediaTypeMovies : l10n.mediaTypeTv).join(', ');
    final parts = [
      types,
      if (entry.version != null) 'v${entry.version}',
      if (entry.contentLanguage.isNotEmpty) entry.contentLanguage.map(MediaLanguage.displayName).join(', '),
      if (entry.hasSettings) l10n.mediaDefaultSettings,
    ];
    return parts.join(' · ');
  }

  static String _platformName(String platform, L10n l10n) => switch (platform) {
    'ios' => 'iOS',
    'android' => 'Android',
    _ => l10n.mediaThisDevice,
  };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = plugins.state(repo, entry.id);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            AddonLogo(name: entry.name, url: entry.logo),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  Text(
                    _subtitle(state, context.l10n),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: state?.error != null ? const Color(0xFFFF9500) : palette.secondaryText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Spacing.s),
            CupertinoSwitch(
              value: plugins.isEnabled(repo, entry),
              activeTrackColor: palette.primary,
              onChanged: plugins.usable(entry) ? (on) => plugins.setEnabled(repoUrl: repo.url, id: entry.id, on: on) : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// The Add sheet: the link field (Paste when empty, Preview when filled), the repository's card with its providers,
/// the third-party note and Add (or Update when it is already added).
Future<void> showNuvioAddRepositorySheet(BuildContext context) =>
    showSourcesSheet<void>(context, title: context.l10n.mediaAddRepository, heightFactor: 0.9, doneLabel: context.l10n.commonCancel, builder: (_) => const NuvioAddRepositoryView());

class NuvioAddRepositoryView extends ConsumerStatefulWidget {
  const NuvioAddRepositoryView({super.key});

  @override
  ConsumerState<NuvioAddRepositoryView> createState() => _NuvioAddRepositoryViewState();
}

class _NuvioAddRepositoryViewState extends ConsumerState<NuvioAddRepositoryView> {
  final _link = TextEditingController();
  var _previews = <NuvioRepositoryPreview>[];
  var _skipped = <({String link, String why})>[];
  var _loading = false;
  var _adding = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _load(NuvioPlugins plugins) async {
    final text = _link.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _previews = [];
      _skipped = [];
    });
    final previews = <NuvioRepositoryPreview>[];
    final skipped = <({String link, String why})>[];
    String? error;
    final family = RepositoryLinkCheck.familyOfUrl(text);
    if (family != null) {
      error = switch (family) {
        ApkFamily.aniyomi => context.l10n.mediaAniyomiRepo,
        ApkFamily.mihon => context.l10n.mediaMihonRepo,
      };
    } else {
      try {
        for (final item in await plugins.previews(text)) {
          if (item.preview != null) {
            previews.add(item.preview!);
          } else {
            skipped.add((link: item.link, why: SkyStream.errorText(item.error ?? 'unknown')));
          }
        }
        if (previews.isEmpty) {
          error = skipped.isEmpty
              ? currentL10n().mediaNotUsableRepo
              : skipped.map((s) => '${s.link}: ${s.why}').join('\n');
        }
      } catch (e) {
        error = SkyStream.errorText(e);
      }
    }
    if (!mounted) return;
    // A CloudStream repository goes to the CloudStream add-on that runs its extensions (native `CloudStreamLinkHost`).
    if (previews.isEmpty && ref.read(cloudStreamCompanionProvider.notifier).supported && await _isCloudStream(text)) {
      if (!mounted) return;
      setState(() => _loading = false);
      final added = await addCloudStreamRepository(context, ref, text);
      if (added && mounted) Navigator.of(context).pop();
      return;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _previews = previews;
      _skipped = skipped;
      _error = error;
    });
  }

  Future<bool> _isCloudStream(String link) async => await ref.read(cloudStreamCompanionProvider.notifier).readLink(link) != null;

  Future<void> _paste(NuvioPlugins plugins) async {
    if (_link.text.isEmpty) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      _link.text = data?.text ?? '';
    }
    await _load(plugins);
  }

  Future<void> _add(NuvioPlugins plugins) async {
    if (_previews.isEmpty) return;
    setState(() => _adding = true);
    for (final preview in _previews) {
      await plugins.add(url: preview.url, manifest: preview.manifest, text: preview.text);
    }
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final plugins = ref.watch(nuvioPluginsProvider).value;
    if (plugins == null) return const LoadingView();
    final added = _previews.isNotEmpty && _previews.every((p) => plugins.repos.any((r) => r.url == p.url));
    return ListView(
      padding: const EdgeInsets.all(Spacing.xl).plusBottomInset(context),
      children: [
        Text(
          context.l10n.mediaPasteRepoHint,
          style: IosType.subheadline.copyWith(color: palette.secondaryText),
        ),
        const SizedBox(height: Spacing.l),
        ListenableBuilder(
          listenable: _link,
          builder: (_, _) => FieldBox(
            controller: _link,
            placeholder: 'https://…/manifest.json, repo.json or github.com/…',
            keyboardType: TextInputType.url,
            onSubmitted: (_) => _load(plugins),
            suffix: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _paste(plugins),
              child: Text(_link.text.isEmpty ? context.l10n.mediaPaste : context.l10n.mediaPreview, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
            ),
          ),
        ),
        if (_error != null) WarningLine(_error!, padding: const EdgeInsets.only(top: Spacing.l)),
        if (_loading) const Padding(padding: EdgeInsets.only(top: 20), child: Center(child: CupertinoActivityIndicator())),
        if (_previews.isNotEmpty) ...[
          for (final preview in _previews) _card(context, plugins, preview),
          for (final item in _skipped)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.s),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(CupertinoIcons.exclamationmark_triangle, size: 14, color: palette.secondaryText),
                  const SizedBox(width: 6),
                  Expanded(child: Text('${item.link}: ${item.why}', style: IosType.caption.copyWith(color: palette.secondaryText))),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: Spacing.l),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(CupertinoIcons.shield, size: 16, color: palette.secondaryText),
                const SizedBox(width: 8),
                Expanded(child: Text(context.l10n.mediaPluginsNote, style: IosType.footnote.copyWith(color: palette.secondaryText))),
              ],
            ),
          ),
          const SizedBox(height: Spacing.l),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _adding ? null : () => _add(plugins),
            child: Container(
              height: 50,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
              child: _adding
                  ? CupertinoActivityIndicator(color: palette.onPrimary)
                  : Text(
                      added
                          ? context.l10n.mediaUpdateRepositories(_previews.length)
                          : context.l10n.mediaAddRepositories(_previews.length),
                      style: IosType.headline.copyWith(color: palette.onPrimary),
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _card(BuildContext context, NuvioPlugins plugins, NuvioRepositoryPreview preview) {
    final palette = context.palette;
    final manifest = preview.manifest;
    final usable = manifest.providers.where(plugins.usable).toList();
    final hidden = manifest.providers.length - usable.length;
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.l),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(manifest.name, style: IosType.headline.copyWith(color: palette.onSurface)),
            const SizedBox(height: Spacing.xs),
            Text(nuvioFacts(manifest, preview.url), style: IosType.caption.copyWith(color: palette.secondaryText)),
            if (manifest.description != null) ...[
              const SizedBox(height: Spacing.s),
              Text(manifest.description!, maxLines: 4, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
            ],
            const SizedBox(height: Spacing.s),
            Text(
              context.l10n.mediaPluginCount(usable.length) + (hidden > 0 ? context.l10n.mediaPluginsHidden(hidden) : ''),
              style: IosType.subheadline.copyWith(color: palette.onSurface),
            ),
            for (final entry in usable.take(8))
              Text('• ${entry.name}', style: IosType.caption.copyWith(color: palette.secondaryText)),
          ],
        ),
      ),
    );
  }
}
