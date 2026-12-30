/// The settings form of a Paperback, Mana, Suwatte or Seanime manga source (contracts/source-shims/README.md, "Manga
/// context": `getSettingsForm`, `setSetting`). The form's rows become the same rows a JS source's settings use
/// ([JsPrefRow]); a change goes to the source, which answers with the refreshed form because values change other rows.
/// `label` rows are text, `unsupported` ones are shown greyed.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';
import '../../sources/js/js_manga_source.dart';
import '../../sources/js/js_preferences.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'source_preferences.dart';
import 'source_settings_page.dart' show JsPrefRow;

/// One section of the form, its rows as [JsSourcePref]s, and the rows that are only text.
class ShimFormSection {
  const ShimFormSection({this.title, this.footer, this.prefs = const [], this.notes = const []});

  final String? title;
  final String? footer;
  final List<JsSourcePref> prefs;

  /// Rows the form can't change: `(title, greyed)`.
  final List<({String text, bool unsupported})> notes;
}

/// A source form as the app shows it: [sections] and the value of every row by key (as the source gave it).
class ShimForm {
  const ShimForm(this.sections, this.values, this.options);

  final List<ShimFormSection> sections;
  final Map<String, Object?> values;

  /// A select row's options by key: the displayed value text → the source's own value.
  final Map<String, Map<String, Object?>> options;

  factory ShimForm.parse(Map<String, Object?> json) {
    final sections = <ShimFormSection>[];
    final values = <String, Object?>{};
    final options = <String, Map<String, Object?>>{};
    for (final rawSection in (json['sections'] as List?) ?? const []) {
      if (rawSection is! Map) continue;
      final prefs = <JsSourcePref>[];
      final notes = <({String text, bool unsupported})>[];
      for (final raw in (rawSection['rows'] as List?) ?? const []) {
        if (raw is! Map) continue;
        final key = '${raw['key'] ?? ''}';
        final title = '${raw['title'] ?? key}';
        final subtitle = raw['subtitle'] == null ? '' : '${raw['subtitle']}';
        switch (raw['type']) {
          case 'toggle':
            values[key] = raw['value'] == true;
            prefs.add(JsTogglePref(key, title, subtitle, raw['value'] == true));
          case 'select':
            final entries = <PrefEntry>[];
            final byText = <String, Object?>{};
            for (final o in (raw['options'] as List?) ?? const []) {
              if (o is! Map) continue;
              entries.add((title: '${o['label'] ?? o['value']}', value: '${o['value']}'));
              byText['${o['value']}'] = o['value'];
            }
            options[key] = byText;
            values[key] = raw['value'];
            prefs.add(JsListPref(key, title, entries, '${raw['value'] ?? ''}'));
          case 'multiSelect':
            final entries = <PrefEntry>[];
            final byText = <String, Object?>{};
            for (final o in (raw['options'] as List?) ?? const []) {
              if (o is! Map) continue;
              entries.add((title: '${o['label'] ?? o['value']}', value: '${o['value']}'));
              byText['${o['value']}'] = o['value'];
            }
            options[key] = byText;
            values[key] = raw['value'];
            prefs.add(JsMultiPref(key, title, subtitle, entries, {for (final v in (raw['value'] as List?) ?? const []) '$v'}));
          case 'text':
            values[key] = raw['value'];
            prefs.add(JsTextPref(key, title, subtitle, raw['value'] == null ? '' : '${raw['value']}'));
          case 'stepper':
            // A stepper is a short list of numbers: one of min..max by step.
            final min = (raw['min'] as num?)?.toDouble() ?? 0;
            final max = (raw['max'] as num?)?.toDouble() ?? min;
            final step = ((raw['step'] as num?)?.toDouble() ?? 1) <= 0 ? 1.0 : (raw['step'] as num?)?.toDouble() ?? 1;
            final entries = <PrefEntry>[];
            final byText = <String, Object?>{};
            for (var v = min; v <= max + 1e-9 && entries.length < 200; v += step) {
              final shown = v == v.roundToDouble() ? '${v.toInt()}' : '$v';
              entries.add((title: shown, value: shown));
              byText[shown] = v == v.roundToDouble() ? v.toInt() : v;
            }
            options[key] = byText;
            values[key] = raw['value'];
            final current = raw['value'];
            prefs.add(JsListPref(key, title, entries, current is num && current == current.roundToDouble() ? '${current.toInt()}' : '$current'));
          case 'unsupported':
            notes.add((text: title, unsupported: true));
          default:
            notes.add((text: raw['subtitle'] == null ? title : '$title: ${raw['subtitle']}', unsupported: false));
        }
      }
      sections.add(ShimFormSection(
        title: rawSection['title'] == null ? null : '${rawSection['title']}',
        footer: rawSection['footer'] == null ? null : '${rawSection['footer']}',
        prefs: prefs,
        notes: notes,
      ));
    }
    return ShimForm(sections, values, options);
  }

  bool get isEmpty => sections.every((s) => s.prefs.isEmpty && s.notes.isEmpty);
}

/// The values a form shows, written through to the source.
class _FormStore implements JsPreferenceStore {
  _FormStore(this.form, this.write);

  ShimForm form;
  final void Function(String key, Object? value) write;

  @override
  Object? get(String key) {
    final value = form.values[key];
    final options = form.options[key];
    if (options == null || value == null) return value;
    if (value is List) return [for (final v in value) '$v'];
    return value is num && value == value.roundToDouble() ? '${value.toInt()}' : '$value';
  }

  @override
  void set(String key, Object? value) {
    final options = form.options[key];
    Object? converted = value;
    if (options != null) {
      converted = value is Iterable ? [for (final v in value) options['$v'] ?? v] : options['$value'] ?? value;
    }
    form.values[key] = converted;
    write(key, converted);
  }
}

class ShimSettingsPage extends StatefulWidget {
  const ShimSettingsPage({super.key, required this.source, required this.title});

  final JsMangaSource source;
  final String title;

  @override
  State<ShimSettingsPage> createState() => _ShimSettingsPageState();
}

class _ShimSettingsPageState extends State<ShimSettingsPage> {
  ShimForm? _form;
  Object? _error;
  _FormStore? _store;
  var _version = 0;

  @override
  void initState() {
    super.initState();
    _load(() => widget.source.settingsForm());
  }

  Future<void> _load(Future<Map<String, Object?>> Function() call) async {
    try {
      final form = ShimForm.parse(await call());
      if (!mounted) return;
      setState(() {
        _form = form;
        _store = _FormStore(form, _write);
        _version++;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _write(String key, Object? value) => _load(() => widget.source.setSetting(key, value));

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final store = _store;
    if (form == null || store == null) {
      return CupertinoPageScaffold(
        backgroundColor: context.palette.background,
        navigationBar: YorinNavigationBar(middle: Text(widget.title)),
        child: Center(child: _error == null ? const CupertinoActivityIndicator() : Text('$_error')),
      );
    }
    return SettingsPage(
      title: widget.title,
      children: [
        for (final section in form.sections)
          SettingsGroup(
            hasLeading: false,
            header: section.title,
            footer: section.footer,
            children: [
              for (final pref in section.prefs) JsPrefRow(key: ValueKey('$_version/${pref.key}'), pref: pref, store: store),
              for (final note in section.notes)
                SettingsValueRow(
                  title: note.text,
                  value: note.unsupported ? context.l10n.browseSettingNotSupported : '',
                ),
            ],
          ),
      ],
    );
  }
}
