// Merges the English source strings, lib/l10n/parts/*.arb (one file per area, edited by developers), into
// lib/l10n/app_en.arb, the template Weblate translates. See lib/l10n/README.md.
//
//   dart run tool/merge_arb.dart          # writes lib/l10n/app_en.arb
//   dart run tool/merge_arb.dart --check  # exits 1 when app_en.arb is out of date
//
// Then `flutter gen-l10n` (or any build, `generate: true`) regenerates lib/l10n/app_localizations*.dart.
import 'dart:convert';
import 'dart:io';

/// Thrown for a part that is not valid ARB, a key without a description, or one key with two different texts.
class ArbMergeException implements Exception {
  ArbMergeException(this.message);
  final String message;
  @override
  String toString() => 'merge_arb: $message';
}

final _keyPattern = RegExp(r'^[a-z][a-zA-Z0-9]*$');

/// The merged app_en.arb text of every `*.arb` in [partsDir]: `@@locale` first, then each key followed by its
/// `@key` metadata, sorted by key. A key may appear in several parts only with the same text (its first part's
/// metadata, by file name, is kept).
String mergeArbParts(Directory partsDir) {
  final files = partsDir.listSync().whereType<File>().where((f) => f.path.endsWith('.arb')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final messages = <String, String>{};
  final metadata = <String, Object?>{};
  final origin = <String, String>{};
  for (final file in files) {
    final name = file.uri.pathSegments.last;
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } on FormatException catch (error) {
      throw ArbMergeException('$name is not valid JSON: ${error.message}');
    }
    if (decoded is! Map<String, Object?>) throw ArbMergeException('$name is not a JSON object');
    for (final entry in decoded.entries) {
      final key = entry.key;
      if (key.startsWith('@@')) continue;
      if (key.startsWith('@')) {
        if (!decoded.containsKey(key.substring(1))) throw ArbMergeException('$name: $key has no message');
        continue;
      }
      if (!_keyPattern.hasMatch(key)) throw ArbMergeException('$name: "$key" is not lowerCamelCase');
      final text = entry.value;
      if (text is! String) throw ArbMergeException('$name: "$key" is not a string');
      final meta = decoded['@$key'];
      if (meta is! Map<String, Object?> || (meta['description'] as String? ?? '').trim().isEmpty) {
        throw ArbMergeException('$name: "$key" needs "@$key": {"description": ...}');
      }
      final previous = messages[key];
      if (previous != null) {
        if (previous != text) {
          throw ArbMergeException('"$key" differs in ${origin[key]} ("$previous") and $name ("$text")');
        }
        continue;
      }
      messages[key] = text;
      metadata[key] = meta;
      origin[key] = name;
    }
  }
  final merged = <String, Object?>{'@@locale': 'en'};
  for (final key in messages.keys.toList()..sort()) {
    merged[key] = messages[key];
    merged['@$key'] = metadata[key];
  }
  return '${const JsonEncoder.withIndent('  ').convert(merged)}\n';
}

void main(List<String> args) {
  final root = File.fromUri(Platform.script).parent.parent;
  final parts = Directory('${root.path}/lib/l10n/parts');
  final target = File('${root.path}/lib/l10n/app_en.arb');
  final String merged;
  try {
    merged = mergeArbParts(parts);
  } on ArbMergeException catch (error) {
    stderr.writeln(error);
    exit(2);
  }
  final current = target.existsSync() ? target.readAsStringSync() : '';
  if (args.contains('--check')) {
    if (current != merged) {
      stderr.writeln('lib/l10n/app_en.arb is out of date: run `dart run tool/merge_arb.dart`.');
      exit(1);
    }
    return;
  }
  if (current != merged) target.writeAsStringSync(merged);
  final keys = (jsonDecode(merged) as Map<String, Object?>).keys.where((k) => !k.startsWith('@')).length;
  stdout.writeln('lib/l10n/app_en.arb: $keys keys');
}
