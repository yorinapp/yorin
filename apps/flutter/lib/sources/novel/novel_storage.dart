import '../runtime/json_file_store.dart';

/// The runtime's per-plugin key-value store (`@libs/storage`): JSON strings under string keys.
abstract interface class NovelPluginStorage {
  String? get(String key, {required String plugin});

  /// An empty [json] deletes the key.
  void set(String key, String json, {required String plugin});
  List<String> keys({required String plugin});
  void clear({required String plugin});
}

/// One map per plugin in a JSON file (iOS keeps them in a dedicated `UserDefaults` suite).
class FileNovelPluginStorage implements NovelPluginStorage {
  FileNovelPluginStorage(this._store);

  FileNovelPluginStorage.memory() : _store = JsonFileStore.memory();

  final JsonFileStore _store;

  static String _name(String plugin) => 'plugin.$plugin';

  Map<String, String> _values(String plugin) => {
        for (final MapEntry(:key, :value) in ((_store[_name(plugin)] as Map?) ?? const {}).entries) '$key': '$value',
      };

  @override
  String? get(String key, {required String plugin}) => _values(plugin)[key];

  @override
  void set(String key, String json, {required String plugin}) {
    final values = _values(plugin);
    if (json.isEmpty) {
      values.remove(key);
    } else {
      values[key] = json;
    }
    _store[_name(plugin)] = values.isEmpty ? null : values;
  }

  @override
  List<String> keys({required String plugin}) => _values(plugin).keys.toList()..sort();

  @override
  void clear({required String plugin}) => _store.remove(_name(plugin));
}
