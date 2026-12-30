import 'dart:convert';

import '../media/media_json.dart';
import 'novel_models.dart';
import 'novel_storage.dart';

enum NovelSettingKind {
  /// `Text` (and every type the app does not know): a string.
  text,

  /// `Switch`: a bool.
  toggle,

  /// `Select`: one of the options, a string.
  select,

  /// `CheckboxGroup`: any of the options, a list of strings.
  checkboxGroup,
}

/// One setting a plugin declares in `describe().pluginSettings` (LNReader `PluginSettings`), ready for a form.
class NovelSettingDefinition {
  const NovelSettingDefinition({
    required this.key,
    required this.label,
    required this.kind,
    this.options = const [],
    this.defaultValue,
  });

  final String key;
  final String label;
  final NovelSettingKind kind;
  final List<NovelFilterOption> options;

  /// The declared `value`: what the plugin reads while nothing is saved.
  final Object? defaultValue;

  String get id => key;

  /// The declared settings in key order; an empty list means the plugin has no settings screen.
  static List<NovelSettingDefinition> definitions(Object? pluginSettings) {
    final object = jsonObject(pluginSettings);
    if (object == null) return const [];
    final keys = object.keys.toList()..sort();
    return [
      for (final key in keys)
        if (jsonObject(object[key]) case final entry?)
          () {
            final kind = switch (entry['type']) {
              'Switch' => NovelSettingKind.toggle,
              'Select' => NovelSettingKind.select,
              'CheckboxGroup' => NovelSettingKind.checkboxGroup,
              _ => NovelSettingKind.text,
            };
            return NovelSettingDefinition(
              key: key,
              label: jsonString(entry['label']) ?? key,
              kind: kind,
              options: _options(entry['options']),
              defaultValue: entry.containsKey('value') ? entry['value'] : _fallback(kind),
            );
          }(),
    ];
  }

  static Object? _fallback(NovelSettingKind kind) => switch (kind) {
        NovelSettingKind.text || NovelSettingKind.select => '',
        NovelSettingKind.toggle => false,
        NovelSettingKind.checkboxGroup => const <Object?>[],
      };
}

/// One plugin's saved setting values in its own storage (per plugin id). A value is saved as the JSON text
/// `{"created": <ISO date>, "value": v}`, as the LNReader storage library writes it; no entry means the default.
class NovelPluginSettingsStore {
  const NovelPluginSettingsStore(this.pluginId, this._storage);

  final String pluginId;
  final NovelPluginStorage _storage;

  /// The saved value, or null when nothing (or something unreadable) is saved.
  Object? saved(String key) {
    final text = _storage.get(key, plugin: pluginId);
    if (text == null) return null;
    try {
      final envelope = jsonDecode(text);
      return envelope is Map ? envelope['value'] : null;
    } on FormatException {
      return null;
    }
  }

  /// The saved value, or the declared default.
  Object? value(NovelSettingDefinition definition) => saved(definition.key) ?? definition.defaultValue;

  void save(Object? value, String key, {DateTime? now}) => _storage.set(
        key,
        jsonEncode({'created': (now ?? DateTime.now()).toUtc().toIso8601String(), 'value': value}),
        plugin: pluginId,
      );

  /// Deletes the saved values of these settings; the plugin reads its declared defaults again.
  void reset(List<NovelSettingDefinition> definitions) {
    for (final definition in definitions) {
      _storage.set(definition.key, '', plugin: pluginId);
    }
  }
}

enum NovelFilterKind {
  /// `Picker`: one of the options, a string.
  picker,

  /// `Switch`: a bool.
  toggle,

  /// `Checkbox`: any of the options, a list of strings.
  checkbox,

  /// `XCheckbox`: each option included or excluded, `{include: [], exclude: []}`.
  excludable,

  /// `Text`: a string.
  text,
}

/// One filter a plugin declares in `describe().filters` (LNReader filter types), ready for a filter sheet.
class NovelFilterDefinition {
  const NovelFilterDefinition({
    required this.key,
    required this.label,
    required this.kind,
    required this.typeName,
    this.options = const [],
    this.defaultValue,
  });

  final String key;
  final String label;
  final NovelFilterKind kind;

  /// The `type` string the plugin expects back.
  final String typeName;
  final List<NovelFilterOption> options;
  final Object? defaultValue;

  String get id => key;

  /// The definitions in key order; types the app cannot show (`MultiText`, unknown ones) are left out.
  static List<NovelFilterDefinition> definitions(Object? filters) {
    final object = jsonObject(filters);
    if (object == null) return const [];
    final keys = object.keys.toList()..sort();
    final out = <NovelFilterDefinition>[];
    for (final key in keys) {
      final entry = jsonObject(object[key]);
      final typeName = entry?['type'];
      if (entry == null || typeName is! String) continue;
      final kind = switch (typeName) {
        'Picker' => NovelFilterKind.picker,
        'Switch' => NovelFilterKind.toggle,
        'Checkbox' => NovelFilterKind.checkbox,
        'XCheckbox' => NovelFilterKind.excludable,
        'Text' => NovelFilterKind.text,
        _ => null,
      };
      if (kind == null) continue;
      out.add(NovelFilterDefinition(
        key: key,
        label: jsonString(entry['label']) ?? key,
        kind: kind,
        typeName: typeName,
        options: _options(entry['options']),
        defaultValue: entry.containsKey('value') ? entry['value'] : _default(kind),
      ));
    }
    return out;
  }

  static Object? _default(NovelFilterKind kind) => switch (kind) {
        NovelFilterKind.picker || NovelFilterKind.text => '',
        NovelFilterKind.toggle => false,
        NovelFilterKind.checkbox => const <Object?>[],
        NovelFilterKind.excludable => const {'include': <Object?>[], 'exclude': <Object?>[]},
      };

  /// The values to send: only the ones that differ from the defaults (the plugin fills in the rest).
  static Map<String, NovelFilterValue> changed(Map<String, Object?> values, List<NovelFilterDefinition> definitions) {
    final result = <String, NovelFilterValue>{};
    for (final definition in definitions) {
      if (!values.containsKey(definition.key)) continue;
      final value = values[definition.key];
      if (jsonEncode(value) == jsonEncode(definition.defaultValue)) continue;
      if (definition.kind == NovelFilterKind.text && value == '') continue;
      result[definition.key] = NovelFilterValue(type: definition.typeName, value: value);
    }
    return result;
  }
}

List<NovelFilterOption> _options(Object? json) => [
      if (json is List)
        for (final option in json)
          if (jsonString(jsonObject(option)?['value']) case final value?)
            NovelFilterOption(label: jsonString(jsonObject(option)?['label']) ?? value, value: value),
    ];
