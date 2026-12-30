/// Android's SharedPreferences files (`shared_prefs/<name>.xml`), read straight from disk by the one-time importer.
///
/// `shared_preferences` only sees its own `flutter.`-prefixed keys, so the old app's files are parsed here. The
/// format is the one `android.app.SharedPreferencesImpl` writes through `XmlUtils.writeMapXml`:
///
/// ```xml
/// <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
/// <map>
///     <string name="app_date_format">dd/MM</string>
///     <boolean name="download_new" value="true" />
///     <int name="remove_after_read_slots" value="-1" />
///     <long name="__APP_STATE_last_catalogue_source" value="2499283573021220255" />
///     <float name="x" value="1.5" />
///     <set name="pinned_catalogues"><string>1</string></set>
/// </map>
/// ```
///
/// No Flutter imports.
library;

import 'dart:io';

/// One preferences file's values: `String`, `bool`, `int` (int and long), `double` (float) and `Set<String>`.
class SharedPrefsFile {
  const SharedPrefsFile(this.values);

  static const empty = SharedPrefsFile({});

  final Map<String, Object> values;

  bool get isEmpty => values.isEmpty;

  /// Reads `<dir>/<name>.xml`; an absent or unreadable file is [empty].
  static SharedPrefsFile read(String dir, String name) {
    final file = File('$dir${Platform.pathSeparator}$name.xml');
    if (!file.existsSync()) return empty;
    try {
      return SharedPrefsFile(parseSharedPrefsXml(file.readAsStringSync()));
    } on Object {
      return empty;
    }
  }

  Object? operator [](String key) => values[key];

  String? string(String key) => values[key] is String ? values[key] as String : null;
  bool? boolean(String key) => values[key] is bool ? values[key] as bool : null;

  /// An int or long.
  int? integer(String key) => values[key] is int ? values[key] as int : null;

  /// A float, or an int widened.
  double? decimal(String key) => switch (values[key]) {
    final double v => v,
    final int v => v.toDouble(),
    _ => null,
  };

  /// A string set, sorted so the import is deterministic.
  List<String>? stringSet(String key) {
    final v = values[key];
    return v is Set<String> ? (v.toList()..sort()) : null;
  }

  bool contains(String key) => values.containsKey(key);
}

/// Parses the XML of one SharedPreferences file. Unknown tags are skipped; a malformed document throws
/// [FormatException].
Map<String, Object> parseSharedPrefsXml(String xml) {
  final values = <String, Object>{};
  final map = RegExp(r'<map\s*>([\s\S]*)</map\s*>').firstMatch(xml);
  if (map == null) {
    if (RegExp(r'<map\s*/>').hasMatch(xml)) return values;
    throw const FormatException('Not a SharedPreferences file: no <map>');
  }
  final body = map.group(1)!;
  // Self-closing value tags (boolean, int, long, float, and `<null name=".." />`), and paired ones (string, set).
  final element = RegExp(
    r'<(string|set|boolean|int|long|float|null)((?:\s+[A-Za-z_:][\w:.-]*\s*=\s*(?:"[^"]*"|'
    "'[^']*'"
    r'))*)\s*(/>|>([\s\S]*?)</\1\s*>)',
  );
  for (final m in element.allMatches(body)) {
    final tag = m.group(1)!;
    final attrs = _attributes(m.group(2) ?? '');
    final name = attrs['name'];
    if (name == null) continue;
    final inner = m.group(4);
    switch (tag) {
      case 'string':
        values[name] = decodeXmlText(inner ?? '');
      case 'boolean':
        final v = attrs['value'];
        if (v != null) values[name] = v == 'true';
      case 'int' || 'long':
        final v = int.tryParse(attrs['value'] ?? '');
        if (v != null) values[name] = v;
      case 'float':
        final v = double.tryParse(attrs['value'] ?? '');
        if (v != null) values[name] = v;
      case 'set':
        values[name] = {
          for (final s in RegExp(r'<string\s*>([\s\S]*?)</string\s*>|<string\s*/>').allMatches(inner ?? ''))
            decodeXmlText(s.group(1) ?? ''),
        };
      case 'null':
        break;
    }
  }
  return values;
}

Map<String, String> _attributes(String text) => {
  for (final m in RegExp(r'''([A-Za-z_:][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')''').allMatches(text))
    m.group(1)!: decodeXmlText(m.group(2) ?? m.group(3) ?? ''),
};

/// XML character and entity references (`&amp;`, `&#10;`, `&#x1F600;`) decoded.
String decodeXmlText(String text) {
  if (!text.contains('&')) return text;
  return text.replaceAllMapped(RegExp(r'&(#x[0-9A-Fa-f]+|#[0-9]+|amp|lt|gt|quot|apos);'), (m) {
    final ref = m.group(1)!;
    switch (ref) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
    }
    final code = ref.startsWith('#x') ? int.tryParse(ref.substring(2), radix: 16) : int.tryParse(ref.substring(1));
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
}
