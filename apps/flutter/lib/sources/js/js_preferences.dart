import 'dart:convert';
import 'dart:io';

/// A source's stored settings: bool, String or `List<String>` (a set) values. Scripts read and write them
/// synchronously through `__host.prefGet` / `prefSet`.
abstract interface class JsPreferenceStore {
  Object? get(String key);

  /// Null removes the key.
  void set(String key, Object? value);
}

class MemoryJsPreferenceStore implements JsPreferenceStore {
  final _values = <String, Object?>{};

  @override
  Object? get(String key) => _values[key];

  @override
  void set(String key, Object? value) => value == null ? _values.remove(key) : _values[key] = value;
}

/// Settings of one source in a JSON file (`<id>.json`), read once and written through on each change.
class FileJsPreferenceStore implements JsPreferenceStore {
  FileJsPreferenceStore(this.file) : _values = _read(file);

  final File file;
  final Map<String, Object?> _values;

  static Map<String, Object?> _read(File file) {
    try {
      return (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>();
    } on Object {
      return {};
    }
  }

  @override
  Object? get(String key) => _values[key];

  @override
  void set(String key, Object? value) {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value is Set ? value.toList() : value;
    }
    file.parent.createSync(recursive: true);
    final temporary = File('${file.path}.tmp')..writeAsStringSync(jsonEncode(_values));
    temporary.renameSync(file.path);
  }
}

/// The JSON a script reads for [value]; null for nothing stored or a type scripts don't use.
String? preferenceToJson(Object? value) => switch (value) {
      bool() || num() || String() => jsonEncode(value),
      Iterable() => jsonEncode([for (final item in value) '$item']),
      _ => null,
    };

/// The value to store for the [json] a script wrote: string lists, strings and booleans; anything else removes it.
Object? preferenceFromJson(String json) {
  final Object? value;
  try {
    value = jsonDecode(json);
  } on FormatException {
    return null;
  }
  return switch (value) {
    List() => [for (final item in value) if (item is String) item],
    String() || bool() => value,
    _ => null,
  };
}
