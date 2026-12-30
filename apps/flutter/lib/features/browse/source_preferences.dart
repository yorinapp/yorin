/// The settings a source declares, in the two forms the app runs:
/// - JS sources (iOS `SourcePreference`, from the script's `{type, key, title, summary, default, entries}`), kept in
///   the source's own store;
/// - Mihon extensions (iOS `LocalSourcePreference`), the screen the extension builds, read and set through the
///   extension host's `preferences` (`PreferencesJson`).
library;

import '../../l10n/l10n.dart';

/// One choice of a list: what the user sees, and what is stored.
typedef PrefEntry = ({String title, String value});

/// A JS source's setting (iOS `SourcePreference`). Unknown types are dropped, as iOS's `JSPreference.model` does.
sealed class JsSourcePref {
  const JsSourcePref(this.key, this.title, this.summary);
  final String key;
  final String title;
  final String summary;

  /// A switch or a one-of-many picker: fits on one row of the source sheet's card (iOS `fitsInlineRow`).
  bool get fitsInlineRow => this is JsTogglePref || this is JsListPref;

  static JsSourcePref? parse(Map<String, Object?> json) {
    final key = json['key'];
    final title = json['title'];
    if (key is! String || title is! String) return null;
    final summary = (json['summary'] as String?) ?? '';
    final value = json['default'];
    final entries = <PrefEntry>[
      for (final e in (json['entries'] as List<Object?>?) ?? const [])
        if (e is Map && e['title'] is String && e['value'] is String) (title: e['title'] as String, value: e['value'] as String),
    ];
    return switch ((json['type'], value)) {
      ('toggle', final bool v) => JsTogglePref(key, title, summary, v),
      ('list', final String v) => JsListPref(key, title, entries, v),
      ('multiselect', final List<Object?> v) => JsMultiPref(key, title, summary, entries, {for (final s in v) if (s is String) s}),
      ('text', final String v) => JsTextPref(key, title, summary, v),
      _ => null,
    };
  }

  static List<JsSourcePref> parseAll(List<Map<String, Object?>> descriptions) =>
      [for (final d in descriptions) ?parse(d)];
}

class JsTogglePref extends JsSourcePref {
  const JsTogglePref(super.key, super.title, super.summary, this.defaultValue);
  final bool defaultValue;
  bool read(Object? stored) => stored is bool ? stored : defaultValue;
}

class JsListPref extends JsSourcePref {
  const JsListPref(String key, String title, this.entries, this.defaultValue) : super(key, title, '');
  final List<PrefEntry> entries;
  final String defaultValue;
  String read(Object? stored) => stored is String ? stored : defaultValue;
}

class JsMultiPref extends JsSourcePref {
  const JsMultiPref(super.key, super.title, super.summary, this.entries, this.defaultValue);
  final List<PrefEntry> entries;
  final Set<String> defaultValue;
  Set<String> read(Object? stored) => stored is Iterable ? {for (final s in stored) '$s'} : defaultValue;
}

class JsTextPref extends JsSourcePref {
  const JsTextPref(super.key, super.title, super.summary, this.defaultValue);
  final String defaultValue;
  String read(Object? stored) => stored is String ? stored : defaultValue;
}

/// What a Mihon preference is (iOS `LocalSourcePreference.Kind`).
sealed class MihonPrefKind {
  const MihonPrefKind();
}

class MihonToggle extends MihonPrefKind {
  const MihonToggle(this.on);
  final bool on;
}

class MihonList extends MihonPrefKind {
  const MihonList(this.entries, this.values, this.value);
  final List<String> entries;
  final List<String> values;
  final String? value;

  /// The entry shown for the current value.
  String? get currentTitle {
    final index = value == null ? -1 : values.indexOf(value!);
    return index >= 0 && index < entries.length ? entries[index] : null;
  }
}

class MihonMultiSelect extends MihonPrefKind {
  const MihonMultiSelect(this.entries, this.values, this.selected);
  final List<String> entries;
  final List<String> values;
  final Set<String> selected;
}

class MihonText extends MihonPrefKind {
  const MihonText(this.value, this.dialogTitle, this.dialogMessage);
  final String value;
  final String? dialogTitle;
  final String? dialogMessage;
}

class MihonInfo extends MihonPrefKind {
  const MihonInfo();
}

class MihonCategory extends MihonPrefKind {
  const MihonCategory(this.children);
  final List<MihonPref> children;
}

/// One preference of a Mihon extension's screen. Hidden ones (`visible: false`) are left out when parsing.
class MihonPref {
  const MihonPref({required this.key, required this.title, this.summary, this.enabled = true, required this.kind});

  final String key;
  final String title;
  final String? summary;
  final bool enabled;
  final MihonPrefKind kind;

  static List<String> _strings(Object? value) => [for (final s in (value as List<Object?>?) ?? const []) '$s'];

  static MihonPref? parse(Map<String, Object?> json) {
    if (json['visible'] == false) return null;
    final key = (json['key'] as String?) ?? '';
    final title = (json['title'] as String?) ?? '';
    final kind = switch (json['type']) {
      'switch' || 'checkBox' => MihonToggle(json['value'] == true),
      'list' => MihonList(_strings(json['entries']), _strings(json['entryValues']), json['value'] as String?),
      'multiSelectList' => MihonMultiSelect(_strings(json['entries']), _strings(json['entryValues']), _strings(json['values']).toSet()),
      'editText' => MihonText((json['value'] as String?) ?? '', json['dialogTitle'] as String?, json['dialogMessage'] as String?),
      'category' => MihonCategory(parseAll(json['preferences'])),
      _ => const MihonInfo(),
    };
    return MihonPref(
      key: key,
      title: title,
      summary: json['summary'] as String?,
      enabled: json['enabled'] != false,
      kind: kind,
    );
  }

  static List<MihonPref> parseAll(Object? list) => [
        for (final item in (list as List<Object?>?) ?? const [])
          if (item is Map) ?parse(item.cast<String, Object?>()),
      ];

  /// Mihon's summaries: `%s` stands for the current value; with no summary, the value itself.
  String? summaryWith(String? current) {
    final text = summary;
    if (text == null || text.isEmpty) return current;
    return text.replaceAll('%s', current ?? '');
  }

  /// The line under the title, as iOS `LocalSourceSettingsView.row` draws it.
  String? get detail => switch (kind) {
        MihonToggle() => summaryWith(null),
        final MihonList list => summaryWith(list.currentTitle),
        final MihonMultiSelect multi => summaryWith(() {
            final chosen = [
              for (var i = 0; i < multi.values.length && i < multi.entries.length; i++)
                if (multi.selected.contains(multi.values[i])) multi.entries[i],
            ];
            return chosen.isEmpty ? currentL10n().browsePrefNone : chosen.join(', ');
          }()),
        final MihonText text => summaryWith(text.value.isEmpty ? null : text.value),
        MihonInfo() || MihonCategory() => summary,
      };
}

/// The host's answer to `preferences`: the screen, and the keys whose new value the source refused.
({List<MihonPref> screen, List<String> rejected}) parseMihonPreferences(Map<String, Object?> json) => (
      screen: MihonPref.parseAll(json['preferences']),
      rejected: [for (final k in (json['rejected'] as List<Object?>?) ?? const []) '$k'],
    );
