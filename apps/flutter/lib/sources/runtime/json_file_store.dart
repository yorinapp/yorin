import 'dart:convert';
import 'dart:io';

/// A small JSON object saved in one file, read once and written after every change (atomically, through a temp
/// file). The runtime's stand-in for the `UserDefaults` keys the iOS app uses (User-Agents by host, routed hosts,
/// cookies, plugin storage). A null [file] keeps everything in memory (tests).
class JsonFileStore {
  JsonFileStore(this.file) : _values = _read(file);

  JsonFileStore.memory() : file = null, _values = {};

  final File? file;
  final Map<String, Object?> _values;

  Object? operator [](String key) => _values[key];

  void operator []=(String key, Object? value) {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
    _save();
  }

  Iterable<String> get keys => _values.keys;

  void remove(String key) {
    if (!_values.containsKey(key)) return;
    _values.remove(key);
    _save();
  }

  void clear() {
    _values.clear();
    _save();
  }

  static Map<String, Object?> _read(File? file) {
    if (file == null || !file.existsSync()) return {};
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, Object?>) return decoded;
    } on FormatException {
      // Unreadable: kept aside below, so the next write does not destroy what is left of it.
    } on FileSystemException {
      return {};
    }
    _keepAside(file);
    return {};
  }

  /// Moves an unreadable file to `<name>.corrupt` (replacing an older one) before it is overwritten.
  static void _keepAside(File file) {
    try {
      file.renameSync('${file.path}.corrupt');
    } on FileSystemException {
      // Nothing more to save.
    }
  }

  void _save() {
    final target = file;
    if (target == null) return;
    try {
      target.parent.createSync(recursive: true);
      final temp = File('${target.path}.tmp');
      temp.writeAsStringSync(jsonEncode(_values), flush: true);
      temp.renameSync(target.path);
    } on FileSystemException {
      // A full disk loses the latest change, not the app.
    }
  }
}
