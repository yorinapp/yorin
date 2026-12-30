/// One source's settings (iOS `NovelPluginSettingsSheet`): a header with Browse and Update, Covers, Site access (a
/// check, the site in a web view, cookies), the plugin's own settings from `describe().pluginSettings`, then Show in
/// Browse and Uninstall. A change is saved at once (text on submit or when the field loses focus); `onChange` runs
/// after the sheet closes.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../sources/novel/novel_providers.dart';
import '../../../sources/novel/novel_repo.dart';
import '../../../sources/novel/novel_settings.dart';
import '../../browse/browse_prefs.dart' show pinnedSourcesProvider, sourcePrefsProvider, stringsSettingProvider;
import '../../browse/source_sections.dart' show languageName;
import '../../sources/sheet_frame.dart';
import '../../sources/source_widgets.dart';
import '../details/novel_catalog_service.dart';
import '../library/novel_components.dart';
import '../novel_hooks.dart';
import '../../../app/shell_navigation.dart' show ShellNavigation;
import 'novel_source_browse.dart' show NovelSourceBrowseScreen;
import 'novel_hub.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

/// Presents a source's settings; [onChange] runs after the sheet closes when a setting changed, [onRemoved] after an
/// uninstall or an update.
Future<void> showNovelPluginSettings(
  BuildContext context,
  WidgetRef ref,
  int sourceId, {
  NovelRepoEntry? update,
  VoidCallback? onRemoved,
  Future<void> Function()? onChange,
}) async {
  var changed = false;
  await showSourcesSheet<void>(
    context,
    title: '',
    heightFactor: 0.94,
    builder: (_) => NovelPluginSettingsBody(
      sourceId: sourceId,
      update: update,
      onRemoved: onRemoved ?? () {},
      onChanged: () => changed = true,
    ),
  );
  if (changed) await onChange?.call();
}

class NovelPluginSettingsBody extends ConsumerStatefulWidget {
  const NovelPluginSettingsBody({
    super.key,
    required this.sourceId,
    this.update,
    required this.onRemoved,
    required this.onChanged,
  });

  final int sourceId;
  final NovelRepoEntry? update;
  final VoidCallback onRemoved;
  final VoidCallback onChanged;

  @override
  ConsumerState<NovelPluginSettingsBody> createState() => _NovelPluginSettingsBodyState();
}

class _NovelPluginSettingsBodyState extends ConsumerState<NovelPluginSettingsBody> {
  final _values = <String, Object?>{};
  List<NovelSettingDefinition> _definitions = const [];
  bool _updating = false;
  bool _cookiesCleared = false;
  List<String> _browserHosts = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final facts = await ref.read(novelPluginFactsProvider(widget.sourceId).future);
    if (!mounted) return;
    final hub = ref.read(novelHubProvider);
    final store = hub.settingsStore(widget.sourceId);
    final plugin = hub.source(widget.sourceId);
    final gateway = ref.read(novelBrowserHostsProvider);
    setState(() {
      _definitions = facts?.settings ?? const [];
      for (final d in _definitions) {
        _values[d.key] = store?.value(d);
      }
      if (gateway != null && plugin != null) {
        _browserHosts = gateway.hostsFor(pluginId: plugin.pluginId, site: hub.effectiveSite(widget.sourceId) ?? plugin.site);
      }
    });
  }

  void _set(String key, Object? value) {
    setState(() => _values[key] = value);
    ref.read(novelHubProvider).settingsStore(widget.sourceId)?.save(value, key);
    widget.onChanged();
  }

  void _reset() {
    ref.read(novelHubProvider).settingsStore(widget.sourceId)?.reset(_definitions);
    setState(() {
      for (final d in _definitions) {
        _values[d.key] = d.defaultValue;
      }
    });
    widget.onChanged();
  }

  Future<void> _install(NovelRepoEntry entry) async {
    setState(() => _updating = true);
    try {
      await (await ref.read(novelSourceManagerProvider.future)).install(entry);
      widget.onChanged();
      widget.onRemoved();
    } catch (_) {}
    if (mounted) setState(() => _updating = false);
  }

  Future<void> _uninstall(InstalledNovelPlugin plugin) async {
    final sure = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(sheet.l10n.novelsPluginUninstallTitle(plugin.name)),
        message: Text(sheet.l10n.novelsPluginUninstallMessage),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(sheet.l10n.novelsPluginUninstall)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet), child: Text(sheet.l10n.commonCancel)),
      ),
    );
    if (sure != true) return;
    (await ref.read(novelSourceManagerProvider.future)).uninstall(plugin);
    widget.onChanged();
    widget.onRemoved();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _clearCookies(String site) async {
    final clear = ref.read(novelClearCookiesProvider);
    if (clear == null) return;
    final sure = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(sheet.l10n.novelsPluginClearCookiesTitle),
        message: Text(sheet.l10n.novelsPluginClearCookiesMessage),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(sheet.l10n.novelsPluginClearCookies)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet), child: Text(sheet.l10n.commonCancel)),
      ),
    );
    if (sure != true) return;
    await clear(site);
    await ref.read(novelSourceStateProvider).record(widget.sourceId);
    if (mounted) setState(() => _cookiesCleared = true);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.sourceId;
    ref.watch(novelPluginScanProvider);
    final hub = ref.watch(novelHubProvider);
    final plugin = hub.source(id);
    final palette = context.palette;
    final checks = ref.watch(novelSourceChecksProvider);
    final check = checks[id];
    final catalogFirst = ref.watch(novelCatalogFirstProvider).contains(id);
    final shown = !ref.watch(novelHiddenSourcesProvider).contains(id);
    final site = hub.effectiveSite(id);
    final facts = ref.watch(novelPluginFactsProvider(id)).value;
    final broken = hub.isBroken(id);
    final l10n = context.l10n;
    final meta = <String>[
      if (facts != null) facts.bookFiles ? l10n.novelsPluginBookFiles : l10n.novelsPluginWebNovels,
      if (plugin != null) ...[
        plugin.lang.toLowerCase() == 'multi' ? l10n.novelsPluginMultiLanguage : languageName(plugin.lang),
        'v${plugin.version}',
        if (Uri.tryParse(plugin.repository)?.host case final host? when host.isNotEmpty) host,
      ],
    ];
    Widget group(String? header, List<Widget> children, {String? footer}) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GroupedSection(header: header, children: children),
            if (footer != null) Transform.translate(offset: const Offset(0, -12), child: SectionFooter(footer)),
          ],
        );

    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 40).plusBottomInset(context),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.l),
          child: Column(
            children: [
              SourceIconView(name: plugin?.name ?? '?', url: plugin?.iconUrl, size: 72),
              const SizedBox(height: 8),
              Text(plugin?.name ?? hub.sourceName(id), textAlign: TextAlign.center, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
              const SizedBox(height: 4),
              Text(meta.join(' · '), textAlign: TextAlign.center, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  GestureDetector(
                    onTap: broken
                        ? null
                        : () {
                            // On the tab's stack under the sheet (iOS `Route.novelSource`).
                            final navigator = ShellNavigation.tabNavigator(context);
                            Navigator.of(context).pop();
                            navigator.push(
                              YorinPageRoute<void>(builder: (_) => NovelSourceBrowseScreen(sourceId: id)),
                            );
                          },
                    child: Opacity(
                      opacity: broken ? 0.4 : 1,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(color: context.novelsAccent, shape: const StadiumBorder()),
                        child: Text(l10n.novelsPluginBrowse, style: IosType.subheadline.bold.copyWith(color: context.novelsOnAccent)),
                      ),
                    ),
                  ),
                  if (widget.update case final update?)
                    GestureDetector(
                      onTap: _updating ? null : () => _install(update),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.1), shape: const StadiumBorder()),
                        child: _updating
                            ? const CupertinoActivityIndicator(radius: 9)
                            : Text(l10n.novelsPluginUpdateTo(update.version), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        // Covers
        GroupedSection(header: l10n.novelsPluginCovers, children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<bool>(
                    groupValue: catalogFirst,
                    backgroundColor: palette.onSurface.withValues(alpha: 0.08),
                    children: {
                      false: Text(l10n.novelsPluginSourceFirst, style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
                      true: Text(l10n.novelsPluginCatalogFirst, style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
                    },
                    onValueChanged: (on) async {
                      final key = NovelCoverKeys.catalogFirstSources;
                      final list = {...ref.read(stringsSettingProvider(key))}..remove('$id');
                      if (on == true) list.add('$id');
                      await ref.read(stringsSettingProvider(key).notifier).set(list.toList());
                      widget.onChanged();
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  catalogFirst
                      ? l10n.novelsPluginCatalogFirstFooter
                      : l10n.novelsPluginSourceFirstFooter,
                  style: IosType.caption.copyWith(color: palette.secondaryText),
                ),
              ],
            ),
          ),
        ]),
        // Site access
        group(l10n.novelsPluginSiteAccess, [
          PressableRow(
            child: Row(
              children: [
                Container(width: 9, height: 9, decoration: BoxDecoration(color: check == null ? const Color(0xFF34C759) : const Color(0xFFE8B34B), shape: BoxShape.circle)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(check == null ? l10n.novelsPluginNoCheckNeeded : l10n.novelsPluginNeedsCheck, style: IosType.subheadline.medium.copyWith(color: palette.onSurface)),
                      Text(
                        check == null ? l10n.novelsPluginLoadedNormally : l10n.novelsPluginConfirmHuman,
                        style: IosType.caption.copyWith(color: palette.secondaryText),
                      ),
                    ],
                  ),
                ),
                if (check != null)
                  NovelCapsuleButton(title: l10n.novelsPluginOpen, onPressed: () => openNovelWebPage(ref, check, check: true)),
              ],
            ),
          ),
          if (site != null && Uri.tryParse(site) != null && site.isNotEmpty) ...[
            PressableRow(
              onTap: () => openNovelWebPage(ref, Uri.parse(site)),
              child: Row(children: [
                Expanded(child: Text(l10n.novelsPluginOpenInWebView, style: IosType.body.copyWith(color: palette.onSurface))),
                Icon(CupertinoIcons.arrow_up_right, size: 14, color: palette.secondaryText),
              ]),
            ),
            if (ref.watch(novelClearCookiesProvider) != null)
              PressableRow(
                onTap: () => _clearCookies(site),
                child: Row(children: [
                  Expanded(
                    child: Text(_cookiesCleared ? l10n.novelsPluginCookiesCleared : l10n.novelsPluginClearCookiesRow, style: IosType.body.copyWith(color: palette.onSurface)),
                  ),
                ]),
              ),
          ],
          for (final host in _browserHosts)
            SwitchRow(
              title: l10n.novelsPluginLoadThroughBrowser(host),
              value: ref.read(novelBrowserHostsProvider)?.isOn(host) ?? false,
              onChanged: (on) => setState(() => ref.read(novelBrowserHostsProvider)?.setOn(host, on: on)),
            ),
        ],
            footer: _browserHosts.isEmpty
                ? null
                : l10n.novelsPluginLoadThroughBrowserFooter),
        if (_definitions.isNotEmpty)
          group(l10n.novelsPluginSettings, [
            for (final d in _definitions) _settingRow(context, d),
            PressableRow(
              onTap: _reset,
              child: Text(l10n.novelsPluginResetDefaults, style: IosType.body.copyWith(color: const Color(0xFFFF3B30))),
            ),
          ], footer: l10n.novelsPluginSettingsFooter),
        GroupedSection(children: [
          SwitchRow(
            title: l10n.browsePinned,
            value: ref.watch(pinnedSourcesProvider).contains('$id'),
            onChanged: (on) => ref.read(sourcePrefsProvider).setPinned(id, on),
          ),
          SwitchRow(
            title: l10n.novelsPluginShowInBrowse,
            value: shown,
            onChanged: (on) => ref.read(novelSourceStateProvider).setShownInBrowse(id, shown: on),
          ),
          if (plugin != null)
            PressableRow(
              onTap: () => _uninstall(plugin),
              child: Text(l10n.novelsPluginUninstall, style: IosType.body.copyWith(color: const Color(0xFFFF3B30))),
            ),
        ]),
      ],
    );
  }

  Widget _settingRow(BuildContext context, NovelSettingDefinition d) {
    final palette = context.palette;
    switch (d.kind) {
      case NovelSettingKind.text:
        return _TextSettingRow(
          label: d.label,
          value: _values[d.key] is String ? _values[d.key]! as String : '',
          onCommit: (text) {
            final saved = ref.read(novelHubProvider).settingsStore(widget.sourceId)?.value(d);
            if (saved != text) _set(d.key, text);
          },
        );
      case NovelSettingKind.toggle:
        return SwitchRow(title: d.label, value: _values[d.key] == true, onChanged: (on) => _set(d.key, on));
      case NovelSettingKind.select:
        final current = d.options.where((o) => o.value == _values[d.key]).firstOrNull;
        return PressableRow(
          onTap: () async {
            final choice = await showYorinChoices<String>(context, [for (final o in d.options) YorinMenuChoice(value: o.value, label: o.label, selected: o.value == _values[d.key])]);
            if (choice != null) _set(d.key, choice);
          },
          child: Row(children: [
            Expanded(child: Text(d.label, style: IosType.body.copyWith(color: palette.onSurface))),
            Text(current?.label ?? '', style: IosType.body.copyWith(color: palette.secondaryText)),
          ]),
        );
      case NovelSettingKind.checkboxGroup:
        final selected = _values[d.key] is List ? [for (final v in _values[d.key]! as List) if (v is String) v] : <String>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 8, Spacing.l, 0),
              child: Text(d.label, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ),
            for (final o in d.options)
              PressableRow(
                onTap: () => _set(d.key, selected.contains(o.value) ? ([...selected]..remove(o.value)) : [...selected, o.value]),
                child: Row(children: [
                  Expanded(child: Text(o.label, style: IosType.body.copyWith(color: palette.onSurface))),
                  if (selected.contains(o.value)) Icon(CupertinoIcons.checkmark, size: 18, color: palette.primary),
                ]),
              ),
          ],
        );
    }
  }
}

/// A text setting: saved on submit and when the field loses focus.
class _TextSettingRow extends StatefulWidget {
  const _TextSettingRow({required this.label, required this.value, required this.onCommit});
  final String label;
  final String value;
  final ValueChanged<String> onCommit;

  @override
  State<_TextSettingRow> createState() => _TextSettingRowState();
}

class _TextSettingRowState extends State<_TextSettingRow> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) widget.onCommit(_controller.text);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Text(widget.label, style: IosType.body.copyWith(color: palette.onSurface)),
            const SizedBox(width: 12),
            Expanded(
              child: CupertinoTextField(
                controller: _controller,
                focusNode: _focus,
                textAlign: TextAlign.end,
                autocorrect: false,
                decoration: null,
                style: IosType.body.copyWith(color: palette.onSurface),
                onSubmitted: widget.onCommit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
