/// The settings page of an installed media source (iOS `MediaSourceSettingsView`): the fields its script declares in
/// `getSettings()`, a text field, a secret, a switch or a choice, saved as they change. Plain values live in the media
/// settings file, secrets in the platform's secure storage, and the script sees the new values at once. Wired as the
/// `mediaSourceSettingsBuilderProvider` override ([mediaSourceSettingsBuilder]).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../sources/media/media_models.dart';
import '../../sources/media/media_providers.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_menu.dart';
import '../media_sources/media_source_picker.dart' show UnverifiedBadge;
import '../../l10n/l10n.dart';

/// The builder `mediaSourceSettingsBuilderProvider` returns.
Widget Function(int sourceId) mediaSourceSettingsBuilder(Ref ref) =>
    (sourceId) => MediaSourceSettingsPage(sourceId: sourceId);

class MediaSourceSettingsPage extends ConsumerStatefulWidget {
  const MediaSourceSettingsPage({super.key, required this.sourceId});
  final int sourceId;

  @override
  ConsumerState<MediaSourceSettingsPage> createState() => _MediaSourceSettingsPageState();
}

class _MediaSourceSettingsPageState extends ConsumerState<MediaSourceSettingsPage> {
  Map<String, Object?>? _values;
  final _controllers = <String, TextEditingController>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final manager = await ref.read(mediaSourceManagerProvider.future);
      final values = await manager.settingValues(widget.sourceId);
      if (mounted) setState(() => _values = values);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _set(MediaSettingDef def, Object? value) async {
    setState(() => _values = {...?_values, def.key: value});
    try {
      final manager = await ref.read(mediaSourceManagerProvider.future);
      await manager.setSetting(value, key: def.key, id: widget.sourceId);
    } catch (error) {
      if (mounted) setState(() => _error = context.l10n.browseCouldNotSave(def.label, '$error'));
    }
  }

  TextEditingController _controller(MediaSettingDef def) => _controllers.putIfAbsent(def.key, () {
        final value = _values?[def.key] ?? def.defaultValue;
        return TextEditingController(text: value == null ? '' : '$value');
      });

  Future<void> _choose(MediaSettingDef def) async {
    final current = '${_values?[def.key] ?? def.defaultValue ?? ''}';
    await showYorinMenu(context, [for (final option in def.options) YorinMenuAction(label: option.label, selected: option.value == current, onTap: () { _set(def, option.value); })]);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final manager = ref.watch(mediaSourceManagerProvider).value;
    final definitions = manager?.settingDefinitions(widget.sourceId) ?? const <MediaSettingDef>[];
    // Hayase extensions and Seanime torrent providers are installed sources too, listed apart (they feed the stream lists).
    final installed = [
      ...?ref.watch(installedMediaSourcesProvider).value,
      ...?ref.watch(installedMediaOffersProvider).value,
    ].where((s) => s.id == widget.sourceId).firstOrNull;
    final name = installed?.entry.name ?? context.l10n.browseSourceFallbackTitle;
    final values = _values;
    final secrets = definitions.any((d) => d.isSecret);
    Widget labeled(String label, Widget value) => PressableRow(
          child: Row(children: [
            Text(label, style: IosType.body.copyWith(color: palette.onSurface)),
            const Spacer(),
            value,
          ]),
        );
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      // iOS: the source's name, inline.
      navigationBar: YorinNavigationBar(
        middle: Text(name),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(
        child: values == null
            ? (_error != null ? Center(child: Text(_error!, style: IosType.subheadline.copyWith(color: palette.secondaryText))) : const LoadingView())
            : ListView(
                padding: const EdgeInsets.only(top: Spacing.l, bottom: Spacing.xxl).plusBottomInset(context),
                children: [
                  if (definitions.isEmpty)
                    GroupedSection(children: [
                      PressableRow(
                        child: Text(context.l10n.browseSourceNoSettings, style: IosType.body.copyWith(color: palette.secondaryText)),
                      ),
                    ])
                  else
                    GroupedSection(
                      footer: secrets ? context.l10n.browseSecretsFooter : null,
                      children: [for (final def in definitions) _row(context, def, values)],
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
                      child: Text(_error!, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed)),
                    ),
                  if (installed != null)
                    GroupedSection(header: context.l10n.browseAbout, children: [
                      labeled(context.l10n.browseVersion, Text(installed.entry.version, style: IosType.body.copyWith(color: palette.secondaryText))),
                      labeled(
                        context.l10n.browseRepository,
                        Text(MediaSourceSettingsText.repositoryLabel(installed.entry.repository), style: IosType.body.copyWith(color: palette.secondaryText)),
                      ),
                      if (!installed.isVerified) labeled(context.l10n.browseIntegrity, const UnverifiedBadge()),
                    ]),
                ],
              ),
      ),
    );
  }

  Widget _row(BuildContext context, MediaSettingDef def, Map<String, Object?> values) {
    final palette = context.palette;
    final label = Text(def.label, style: IosType.body.copyWith(color: palette.onSurface));
    switch (def.kind) {
      case MediaSettingKind.bool:
        final on = (values[def.key] ?? def.defaultValue) == true;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.xs),
          child: Row(children: [Expanded(child: label), CupertinoSwitch(value: on, onChanged: (v) => _set(def, v))]),
        );
      case MediaSettingKind.choice:
        final current = '${values[def.key] ?? def.defaultValue ?? ''}';
        final shown = def.options.where((o) => o.value == current).firstOrNull?.label ?? current;
        return PressableRow(
          onTap: () => _choose(def),
          child: Row(children: [
            Expanded(child: label),
            Text(shown, style: IosType.body.copyWith(color: palette.secondaryText)),
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: palette.secondaryText),
          ]),
        );
      case MediaSettingKind.text || MediaSettingKind.secret:
        final secret = def.kind == MediaSettingKind.secret || def.isSecret;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.xs),
          child: Row(
            children: [
              Expanded(flex: 2, child: label),
              Expanded(
                flex: 3,
                child: CupertinoTextField(
                  controller: _controller(def),
                  obscureText: secret,
                  autocorrect: false,
                  enableSuggestions: !secret,
                  textAlign: TextAlign.end,
                  placeholder: secret ? context.l10n.browseNotSet : null,
                  decoration: null,
                  style: IosType.body.copyWith(color: palette.secondaryText),
                  onChanged: (text) => _set(def, text.isEmpty ? null : text),
                ),
              ),
            ],
          ),
        );
    }
  }
}

abstract final class MediaSourceSettingsText {
  /// A short name for a repository address (iOS `AppModel.repositoryLabel`): the GitHub repository for
  /// raw.githubusercontent links, the account for github.io pages, else the host.
  static String repositoryLabel(Uri url) {
    final host = url.host.isEmpty ? url.toString() : url.host;
    final parts = [for (final p in url.pathSegments) if (p.isNotEmpty) p];
    if (host == 'raw.githubusercontent.com' && parts.length >= 2) return parts[1];
    if (host.endsWith('.github.io')) return host.substring(0, host.length - '.github.io'.length);
    return host.startsWith('www.') ? host.substring(4) : host;
  }
}
