/// Lenient readers for the JSON media sources return (MangaKit's `JSONValue` accessors): a number written as a string
/// is still a number, a missing optional field is null. Values are what `jsonDecode` produces.
library;

/// A string, or a number written as one (`12`, not `12.0`). Null for anything else.
String? jsonString(Object? value) => switch (value) {
      final String text => text,
      final num number => _format(number),
      _ => null,
    };

/// A non-empty [jsonString].
String? jsonNonEmpty(Object? value) {
  final text = jsonString(value);
  return text == null || text.isEmpty ? null : text;
}

double? jsonDouble(Object? value) => switch (value) {
      final num number => number.toDouble(),
      final String text => double.tryParse(text.trim()),
      _ => null,
    };

int? jsonInt(Object? value) {
  final number = jsonDouble(value);
  return number == null || !number.isFinite ? null : number.truncate();
}

bool? jsonBool(Object? value) => switch (value) {
      final bool flag => flag,
      final num number => number != 0,
      final String text => const {'true', '1', 'yes'}.contains(text.toLowerCase()),
      _ => null,
    };

/// Strings of a list, skipping anything that is not one.
List<String> jsonStrings(Object? value) =>
    value is List ? [for (final item in value) ?jsonString(item)] : const [];

Map<String, Object?>? jsonObject(Object? value) => value is Map<String, Object?>
    ? value
    : value is Map
        ? {for (final MapEntry(:key, :value) in value.entries) '$key': value}
        : null;

/// [object] without [keys]: what a model keeps as `extra`.
Map<String, Object?> jsonRemoving(Map<String, Object?>? object, Set<String> keys) =>
    {for (final MapEntry(:key, :value) in (object ?? const {}).entries) if (!keys.contains(key)) key: value};

/// The value at a dotted path (`episodes.0.url`), as the extension repo's `tests.json` paths.
Object? jsonAtPath(Object? root, String path) {
  if (path.isEmpty) return root;
  var current = root;
  for (final part in path.split('.')) {
    final index = int.tryParse(part);
    if (index != null && current is List) {
      current = index >= 0 && index < current.length ? current[index] : null;
    } else if (part == 'length' && current is List) {
      current = current.length;
    } else {
      current = current is Map ? current[part] : null;
    }
  }
  return current;
}

String _format(num number) {
  if (number is int) return '$number';
  if (number.roundToDouble() == number && number.abs() < 1e15) return '${number.toInt()}';
  return '$number';
}
