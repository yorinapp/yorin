/// A manga source's settings (iOS `SourceSettingsView`): a JS source's declared settings as a form
/// (`PreferenceRow`), a Mihon extension's own screen (`LocalSourceSettingsView`), or "No settings".
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../sources/js/js_manga_source.dart';
import '../../sources/js/js_preferences.dart';
import '../../sources/manga_source.dart';
import '../../sources/mihon/mihon_source.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import '../sources/source_widgets.dart' show secondaryLabel;
import 'shim_settings_page.dart';
import 'source_preferences.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// The JS settings of [source], or empty.
List<JsSourcePref> jsSourcePrefs(MangaSource source) =>
    source is JsMangaSource ? JsSourcePref.parseAll(source.preferenceDescriptions) : const [];

/// The store a JS source keeps its settings in; null for other sources.
JsPreferenceStore? jsSourceStore(MangaSource source) => source is JsMangaSource ? source.loaded.preferences : null;

/// Whether [source] can have settings (iOS `source is ConfigurableSource`): a JS source that declares some, or a
/// Mihon extension (its screen is asked for when the page opens).
bool sourceHasSettings(MangaSource source) =>
    source is MihonSource ||
    source is RuntimeSettingsSource ||
    jsSourcePrefs(source).isNotEmpty ||
    (source is JsMangaSource && source.hasSettingsForm);

void pushSourceSettings(BuildContext context, MangaSource source) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => SourceSettingsPage(source: source)));

class SourceSettingsPage extends StatelessWidget {
  const SourceSettingsPage({super.key, required this.source});
  final MangaSource source;

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    // iOS `navigationTitle(displayName)`: "Name (EN)".
    final title = '${source.name} (${source.lang.toUpperCase()})';
    if (source is MihonSource) return MihonSourceSettingsPage(source: source, title: title);
    if (source is RuntimeSettingsSource) return _RuntimeSettingsPage(source: source, title: title);
    if (source is JsMangaSource && source.hasSettingsForm) return ShimSettingsPage(source: source, title: title);
    final prefs = jsSourcePrefs(source);
    final store = jsSourceStore(source);
    if (prefs.isEmpty || store == null) return _NoSettings(title: title);
    return SettingsPage(
      title: title,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [for (final pref in prefs) JsPrefRow(pref: pref, store: store)],
        ),
      ],
    );
  }
}

/// An Aidoku source's declared settings (iOS `SourceSettingsView`'s `Form` of `PreferenceRow`s), read from its
/// runtime when the page opens; "No settings" when it declares none.
class _RuntimeSettingsPage extends StatefulWidget {
  const _RuntimeSettingsPage({required this.source, required this.title});
  final RuntimeSettingsSource source;
  final String title;

  @override
  State<_RuntimeSettingsPage> createState() => _RuntimeSettingsPageState();
}

class _RuntimeSettingsPageState extends State<_RuntimeSettingsPage> {
  late final Future<List<Map<String, Object?>>> _load = widget.source.preferences().catchError((Object _) => const <Map<String, Object?>>[]);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, Object?>>>(
    future: _load,
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (data == null) {
        return CupertinoPageScaffold(
          backgroundColor: context.palette.background,
          navigationBar: YorinNavigationBar(middle: Text(widget.title)),
          child: const Center(child: CupertinoActivityIndicator()),
        );
      }
      final prefs = JsSourcePref.parseAll(data);
      if (prefs.isEmpty) return _NoSettings(title: widget.title);
      final store = RuntimePreferenceStore(widget.source, {
        for (final json in data)
          if (json['key'] is String && json.containsKey('value')) json['key']! as String: json['value'],
      });
      return SettingsPage(
        title: widget.title,
        children: [
          SettingsGroup(
            hasLeading: false,
            children: [for (final pref in prefs) JsPrefRow(pref: pref, store: store)],
          ),
        ],
      );
    },
  );
}

/// The values of a [RuntimeSettingsSource]'s settings, read once; each change goes to the source's runtime.
class RuntimePreferenceStore implements JsPreferenceStore {
  RuntimePreferenceStore(this.source, Map<String, Object?> values) : _values = {...values};
  final RuntimeSettingsSource source;
  final Map<String, Object?> _values;

  @override
  Object? get(String key) => _values[key];

  @override
  void set(String key, Object? value) {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
    source.setPreference(key, value).ignore();
  }
}

/// SwiftUI `ContentUnavailableView("No settings", systemImage: "gearshape")`.
class _NoSettings extends StatelessWidget {
  const _NoSettings({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(middle: Text(title)),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.gear, size: 48, color: secondaryLabel(context)),
            const SizedBox(height: 12),
            Text(context.l10n.browseNoSettings, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
          ],
        ),
      ),
    );
  }
}

/// iOS `PreferenceRow`: a switch, a menu picker, a multi-select that expands in place, or a text field. Each change
/// is written to the source's store at once.
class JsPrefRow extends StatefulWidget implements SettingsRowLeading {
  const JsPrefRow({super.key, required this.pref, required this.store});
  final JsSourcePref pref;
  final JsPreferenceStore store;

  @override
  bool get hasIcon => false;

  @override
  State<JsPrefRow> createState() => _JsPrefRowState();
}

class _JsPrefRowState extends State<JsPrefRow> {
  bool _open = false;
  late final TextEditingController _text = TextEditingController(
    text: switch (widget.pref) {
      final JsTextPref p => p.read(widget.store.get(p.key)),
      _ => '',
    },
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(Object? value) {
    widget.store.set(widget.pref.key, value);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final palette = context.palette;
    switch (widget.pref) {
      case final JsTogglePref p:
        return SettingsSwitchRow(
          title: p.title,
          subtitle: p.summary.isEmpty ? null : p.summary,
          value: p.read(store.get(p.key)),
          onChanged: _set,
        );
      case final JsListPref p:
        return SettingsPickerRow<String>(
          title: p.title,
          value: p.read(store.get(p.key)),
          options: [for (final e in p.entries) (e.value, e.title)],
          onChanged: _set,
        );
      case final JsMultiPref p:
        final current = p.read(store.get(p.key));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsRow(
              title: p.title,
              subtitle: p.summary.isEmpty ? null : p.summary,
              chevron: false,
              trailing: AnimatedRotation(
                turns: _open ? 0.25 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(CupertinoIcons.chevron_right, size: 14, color: palette.primary),
              ),
              onTap: () => setState(() => _open = !_open),
            ),
            if (_open)
              for (final entry in p.entries)
                SettingsSwitchRow(
                  title: entry.title,
                  value: current.contains(entry.value),
                  onChanged: (on) {
                    final next = {...current};
                    on ? next.add(entry.value) : next.remove(entry.value);
                    _set(next.toList());
                  },
                ),
          ],
        );
      case final JsTextPref p:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CupertinoTextField.borderless(
                controller: _text,
                placeholder: p.title,
                padding: EdgeInsets.zero,
                autocorrect: false,
                style: IosType.body.copyWith(color: palette.onSurface),
                onChanged: (text) => store.set(p.key, text),
              ),
              if (p.summary.isNotEmpty)
                Text(p.summary, style: IosType.caption.copyWith(color: palette.secondaryText)),
            ],
          ),
        );
    }
  }
}

/// iOS `LocalSourceSettingsView`: the screen a Mihon extension builds, drawn as Mihon draws it. Each change goes
/// through the extension (its change listener may refuse it), and the screen is read again after it.
class MihonSourceSettingsPage extends StatefulWidget {
  const MihonSourceSettingsPage({super.key, required this.source, required this.title});
  final MihonSource source;
  final String title;

  @override
  State<MihonSourceSettingsPage> createState() => _MihonSourceSettingsPageState();
}

class _MihonSourceSettingsPageState extends State<MihonSourceSettingsPage> {
  List<MihonPref>? _screen;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final parsed = parseMihonPreferences(await widget.source.preferences());
      if (mounted) setState(() => _screen = parsed.screen);
    } catch (error) {
      if (!mounted) return;
      // A source without settings answers "unsupported": iOS shows "No settings" for an empty screen.
      final text = '$error';
      setState(() {
        if (text.contains('unsupported')) {
          _screen = const [];
        } else {
          _loadError = text;
        }
      });
    }
  }

  Future<void> _set(String key, Object value) async {
    try {
      final parsed = parseMihonPreferences(await widget.source.preferences(set: {key: value}));
      if (!mounted) return;
      setState(() => _screen = parsed.screen);
      if (parsed.rejected.isNotEmpty) await _refused(context.l10n.browseValueRejected(widget.source.name));
    } catch (error) {
      if (mounted) await _refused('$error');
    }
  }

  Future<void> _refused(String message) => showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(context.l10n.browseNotChanged),
          content: Text(message),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
        ),
      );

  Future<void> _editText(MihonPref pref, MihonText text) async {
    final controller = TextEditingController(text: text.value);
    final save = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(pref.title),
        content: Column(
          children: [
            if (text.dialogMessage case final message? when message.isNotEmpty) Text(message),
            const SizedBox(height: 8),
            CupertinoTextField(controller: controller, autocorrect: false, placeholder: pref.title),
          ],
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.l10n.commonSave)),
        ],
      ),
    );
    final value = controller.text;
    controller.dispose();
    if (save == true) await _set(pref.key, value);
  }

  void _pushList(MihonPref pref, MihonList list) => Navigator.of(context).push(
        YorinPageRoute<void>(
          builder: (_) => _MihonChoicePage(
            title: pref.title,
            entries: list.entries,
            values: list.values,
            selected: {?list.value},
            multiple: false,
            onChanged: (values) {
              _set(pref.key, values.first);
              Navigator.of(context).pop();
            },
          ),
        ),
      );

  void _pushMulti(MihonPref pref, MihonMultiSelect multi) => Navigator.of(context).push(
        YorinPageRoute<void>(
          builder: (_) => _MihonChoicePage(
            title: pref.title,
            entries: multi.entries,
            values: multi.values,
            selected: multi.selected,
            multiple: true,
            onChanged: (values) => _set(pref.key, values),
          ),
        ),
      );

  Widget _row(MihonPref pref) {
    final enabled = pref.enabled;
    final detail = pref.detail;
    final row = switch (pref.kind) {
      final MihonToggle toggle => SettingsSwitchRow(
          title: pref.title,
          subtitle: detail,
          value: toggle.on,
          onChanged: enabled ? (on) => _set(pref.key, on) : null,
        ),
      final MihonList list => SettingsRow(title: pref.title, subtitle: detail, onTap: enabled ? () => _pushList(pref, list) : null),
      final MihonMultiSelect multi => SettingsRow(title: pref.title, subtitle: detail, onTap: enabled ? () => _pushMulti(pref, multi) : null),
      final MihonText text => SettingsRow(title: pref.title, subtitle: detail, chevron: false, onTap: enabled ? () => _editText(pref, text) : null),
      MihonInfo() || MihonCategory() => SettingsRow(title: pref.title, subtitle: detail, chevron: false),
    };
    return enabled ? row : Opacity(opacity: 0.45, child: row);
  }

  @override
  Widget build(BuildContext context) {
    final screen = _screen;
    final palette = context.palette;
    if (screen == null) {
      return CupertinoPageScaffold(
        backgroundColor: palette.background,
        navigationBar: YorinNavigationBar(middle: Text(widget.title)),
        child: Center(
          child: _loadError == null
              ? const CupertinoActivityIndicator()
              : Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.exclamationmark_triangle, size: 44, color: secondaryLabel(context)),
                      const SizedBox(height: 12),
                      Text(context.l10n.browseCouldNotOpenSettings, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 6),
                      Text(_loadError!, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                      CupertinoButton(onPressed: _load, child: Text(context.l10n.browseTryAgain)),
                    ],
                  ),
                ),
        ),
      );
    }
    if (screen.isEmpty) return _NoSettings(title: widget.title);
    final loose = [for (final p in screen) if (p.kind is! MihonCategory) p];
    return SettingsPage(
      title: widget.title,
      children: [
        if (loose.isNotEmpty) SettingsGroup(hasLeading: false, children: [for (final p in loose) _row(p)]),
        for (final p in screen)
          if (p.kind case final MihonCategory category)
            SettingsGroup(header: p.title, hasLeading: false, children: [for (final c in category.children) _row(c)]),
        // iOS `LocalSourceSettingsView`: "on this iPhone".
        SettingsFooter(
          context.l10n.browseExtensionSettingsFooter(widget.source.name, defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'other'),
        ),
      ],
    );
  }
}

/// A list's choices on their own page (SwiftUI `.pickerStyle(.navigationLink)`), or a multi-select's switches.
class _MihonChoicePage extends StatefulWidget {
  const _MihonChoicePage({
    required this.title,
    required this.entries,
    required this.values,
    required this.selected,
    required this.multiple,
    required this.onChanged,
  });

  final String title;
  final List<String> entries;
  final List<String> values;
  final Set<String> selected;
  final bool multiple;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_MihonChoicePage> createState() => _MihonChoicePageState();
}

class _MihonChoicePageState extends State<_MihonChoicePage> {
  late final Set<String> _selected = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final count = widget.entries.length < widget.values.length ? widget.entries.length : widget.values.length;
    final palette = context.palette;
    return SettingsPage(
      title: widget.title,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [
            for (var i = 0; i < count; i++)
              if (widget.multiple)
                SettingsSwitchRow(
                  title: widget.entries[i],
                  value: _selected.contains(widget.values[i]),
                  onChanged: (on) {
                    setState(() => on ? _selected.add(widget.values[i]) : _selected.remove(widget.values[i]));
                    // In the extension's own order.
                    widget.onChanged([for (final v in widget.values) if (_selected.contains(v)) v]);
                  },
                )
              else
                SettingsRow(
                  title: widget.entries[i],
                  chevron: false,
                  trailing: _selected.contains(widget.values[i]) ? Icon(CupertinoIcons.checkmark, size: 17, color: palette.primary) : null,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onChanged([widget.values[i]]);
                  },
                ),
          ],
        ),
      ],
    );
  }
}
