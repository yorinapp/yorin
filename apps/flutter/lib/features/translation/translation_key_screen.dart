/// Settings > Translation > a provider's key: the key (kept in secure storage, shown as its last four characters
/// once saved), the model (typed or picked from the provider's list) and, for Ollama, LM Studio and Other, the
/// server address.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/translation/translation_engines.dart';
import '../../data/translation/translation_secrets.dart';
import '../../data/translation/translation_settings.dart';
import '../../design/theme.dart';
import '../../domain/translation/providers.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_icon.dart';
import '../settings/widgets/settings_page.dart';
import 'translation_keys_screen.dart';
import 'translation_service.dart';

/// The provider's display name; "Other" is localised.
String translationProviderName(L10n l10n, TranslationProvider p) =>
    p.id == 'custom' ? l10n.translationOtherProvider : p.name;

class TranslationKeyScreen extends ConsumerStatefulWidget {
  const TranslationKeyScreen({super.key, required this.provider});

  final TranslationProvider provider;

  @override
  ConsumerState<TranslationKeyScreen> createState() => _TranslationKeyScreenState();
}

class _TranslationKeyScreenState extends ConsumerState<TranslationKeyScreen> {
  final _key = TextEditingController();
  final _model = TextEditingController();
  final _base = TextEditingController();
  String _saved = '';
  List<String> _models = const [];
  bool _loadingModels = false;
  bool _used = false;

  TranslationProvider get p => widget.provider;

  @override
  void initState() {
    super.initState();
    _used = ref.read(stringSettingProvider(TranslationKeys.provider)) == p.id;
    if (_used) {
      _model.text = ref.read(stringSettingProvider(TranslationKeys.model));
      _base.text = ref.read(stringSettingProvider(TranslationKeys.baseUrl));
    }
    ref.read(translationKeyStoreProvider).read(p.id).then((k) {
      if (mounted && k != null) setState(() => _saved = k);
    });
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _base.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = ref.read(translationKeyStoreProvider);
    final typed = _key.text.trim();
    if (typed.isNotEmpty) {
      await store.write(p.id, typed);
      _saved = typed;
    }
    // Saving makes this the provider in use, with its model and address.
    await ref.read(stringSettingProvider(TranslationKeys.provider).notifier).set(p.id);
    await ref.read(stringSettingProvider(TranslationKeys.model).notifier).set(_model.text.trim());
    await ref
        .read(stringSettingProvider(TranslationKeys.baseUrl).notifier)
        .set(p.baseUrlEditable ? _base.text.trim() : '');
    ref.invalidate(translationKeysShownProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    await ref.read(translationKeyStoreProvider).delete(p.id);
    ref.invalidate(translationKeysShownProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loadModels() async {
    setState(() => _loadingModels = true);
    final key = _key.text.trim().isNotEmpty ? _key.text.trim() : _saved;
    final list = await listProviderModels(
      ref.read(translationTransportProvider),
      p,
      baseUrl: p.baseUrlEditable ? _base.text.trim() : '',
      key: key,
    );
    if (mounted) {
      setState(() {
        _models = list;
        _loadingModels = false;
      });
    }
  }

  Widget _field(TextEditingController c, String placeholder, {bool secret = false, bool url = false}) {
    final palette = context.palette;
    return SettingsRowBody(
      minHeight: SettingsMetrics.rowHeight,
      child: CupertinoTextField(
        controller: c,
        placeholder: placeholder,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: url ? TextInputType.url : TextInputType.text,
        decoration: null,
        padding: EdgeInsets.zero,
        style: TextStyle(color: palette.onSurface, fontSize: 17),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = translationProviderName(l10n, p);
    final needsKey = p.key != 'none';
    final (glyph, tile) = translationProviderTile(l10n, p, logoSize: 34, fontSize: 28);
    return SettingsPage(
      title: l10n.translationKeyTitle(name),
      children: [
        // The provider's logo (or monogram) above the fields.
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Center(
            child: SettingsIcon(icon: CupertinoIcons.lock_fill, color: tile, size: 56, glyph: Center(child: glyph)),
          ),
        ),
        if (needsKey)
          SettingsGroup(
            header: l10n.translationApiKey,
            footer: _saved.isEmpty ? null : l10n.translationKeySaved(translationKeyLastFour(_saved)),
            hasLeading: false,
            children: [
              _field(_key, _saved.isEmpty ? l10n.translationApiKey : translationKeyLastFour(_saved), secret: true),
              if (p.keyUrl != null)
                SettingsButtonRow(
                  title: l10n.translationGetKey,
                  onTap: () => launchUrl(Uri.parse(p.keyUrl!), mode: LaunchMode.externalApplication),
                ),
            ],
          ),
        if (p.baseUrlEditable)
          SettingsGroup(
            header: l10n.translationBaseUrl,
            hasLeading: false,
            children: [_field(_base, p.baseUrl.isEmpty ? 'https://…/v1' : p.baseUrl, url: true)],
          ),
        if (p.family != 'deepl')
          SettingsGroup(
            header: l10n.translationModel,
            hasLeading: false,
            children: [
              _field(_model, p.defaultModel.isEmpty ? l10n.translationModel : p.defaultModel),
              if (p.modelsPath != null)
                SettingsButtonRow(
                  title: _loadingModels ? l10n.translationTranslating : l10n.translationPickModel,
                  onTap: _loadingModels ? null : _loadModels,
                ),
              for (final m in _models)
                SettingsRow(
                  title: m,
                  chevron: false,
                  trailing: m == _model.text.trim() ? const Icon(CupertinoIcons.checkmark, size: 18) : null,
                  onTap: () => setState(() => _model.text = m),
                ),
            ],
          ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsButtonRow(title: l10n.commonSave, onTap: _save),
            if (_saved.isNotEmpty) SettingsButtonRow(title: l10n.translationRemoveKey, destructive: true, onTap: _remove),
          ],
        ),
      ],
    );
  }
}

/// The saved keys' last four characters by provider id, for the settings list; invalidate after a change.
final translationKeysShownProvider = FutureProvider<Map<String, String>>((ref) async {
  final store = ref.watch(translationKeyStoreProvider);
  final out = <String, String>{};
  for (final p in translationProviders) {
    if (p.mode != 'key') continue;
    final k = await store.read(p.id);
    if (k != null) out[p.id] = translationKeyLastFour(k);
  }
  return out;
});
