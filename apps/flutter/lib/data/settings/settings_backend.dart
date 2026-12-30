import 'package:shared_preferences/shared_preferences.dart';

/// Where settings live: a flat key-value map of the five setting kinds. Keys are the setting names, without the
/// storage prefix.
abstract interface class SettingsBackend {
  Object? read(String name);
  Set<String> get names;
  Future<void> write(String name, Object value);
  Future<void> remove(String name);
}

/// The settings in `shared_preferences`, each under `yorin.<name>` (docs/flutter-rewrite.md section 3).
class SharedPreferencesSettingsBackend implements SettingsBackend {
  SharedPreferencesSettingsBackend(this._prefs);

  static const prefix = 'yorin.';

  final SharedPreferences _prefs;

  static Future<SharedPreferencesSettingsBackend> open() async =>
      SharedPreferencesSettingsBackend(await SharedPreferences.getInstance());

  @override
  Object? read(String name) => _prefs.get('$prefix$name');

  @override
  Set<String> get names => {
    for (final key in _prefs.getKeys())
      if (key.startsWith(prefix)) key.substring(prefix.length),
  };

  @override
  Future<void> write(String name, Object value) async {
    final key = '$prefix$name';
    final ok = switch (value) {
      final bool v => await _prefs.setBool(key, v),
      final int v => await _prefs.setInt(key, v),
      final double v => await _prefs.setDouble(key, v),
      final String v => await _prefs.setString(key, v),
      final List<String> v => await _prefs.setStringList(key, v),
      _ => throw ArgumentError.value(value, 'value', 'not a setting kind'),
    };
    if (!ok) throw StateError('Could not save setting $name');
  }

  @override
  Future<void> remove(String name) => _prefs.remove('$prefix$name');
}

/// Settings held in memory only: for tests and previews.
class MemorySettingsBackend implements SettingsBackend {
  MemorySettingsBackend([Map<String, Object>? initial]) : _values = {...?initial};

  final Map<String, Object> _values;

  @override
  Object? read(String name) => _values[name];

  @override
  Set<String> get names => _values.keys.toSet();

  @override
  Future<void> write(String name, Object value) async => _values[name] = value;

  @override
  Future<void> remove(String name) async => _values.remove(name);
}
