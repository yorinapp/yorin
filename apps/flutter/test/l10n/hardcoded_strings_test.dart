// Fails when a user-visible English string is written straight into `Text(...)`, `title:` or `label:` in
// lib/features instead of coming from `context.l10n` (lib/l10n/README.md). A literal counts when, with its
// interpolations (`$x`, `${...}`) taken out, it still has a word of two or more letters; numbers, punctuation and
// `'${a}, ${b}'` joins pass. Comment lines are skipped.
//
// A string that must stay as it is (a brand name, sample data, a protocol string) goes in [_allowed] under its file,
// with the reason; a whole folder of content that is not translated goes in [_allowedDirs].
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Folders whose texts are deliberately not in Weblate.
const _allowedDirs = <String, String>{
  // Release notes and the animated What's new demos are dated, per-release content, written once for the update
  // they announce; the sheet's own chrome (header, switches, version line) is localized in core.arb.
  'lib/features/onboarding/whats_new/': 'release notes and What\'s new demos',
};

/// Literals (exactly as written between the quotes) allowed per file.
const _allowed = <String, Set<String>>{
  // Brand and service names.
  'lib/features/media_providers/ui/torbox_settings_screen.dart': {'TorBox'},
  'lib/features/settings/settings_sections.dart': {'TorBox'},
  'lib/features/settings/watching_player_section.dart': {'TorBox'},
  'lib/features/settings/about_screen.dart': {'Discord'},
  'lib/features/settings/discord/discord_settings.dart': {'Discord'},
  'lib/features/stremio/ui/import_ui.dart': {'Stremio'},
  'lib/features/servers/yorin_server_screens.dart': {'Suwayomi'},
  'lib/features/novels/books/book_catalog_screen.dart': {'Project Gutenberg'},
  'lib/features/reader/stylised_shot.dart': {'Yorin'},
  // Typeface samples ("Aa"), a URL placeholder, an id that is never shown.
  'lib/features/novels/reader/novel_pdf_screen.dart': {'Aa'},
  'lib/features/novels/reader/novel_reader_bars.dart': {'Aa'},
  'lib/features/browse/browse_sources_empty.dart': {'https://…'},
  'lib/features/settings/discord/discord_center.dart': {r'title:$tag:${TitleAliasRules.normalise(title)}'},
  // An accessibility label joined from localized parts with commas (the literal is cut at `?? ''`).
  'lib/features/account/continue_on/continue_on_widgets.dart': {r"$eyebrow, ${record.title ?? "},
};

final _literal = RegExp(r'''(?:\bText\(|\btitle:|\blabel:)\s*(?:const\s+)?r?('(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")''');
final _interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_]\w*');
final _word = RegExp(r'[A-Za-z]{2,}');

List<String> hardcodedStrings(Directory root) {
  final found = <String>[];
  final files = root.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final path = file.path.replaceAll('\\', '/');
    final relative = path.substring(path.indexOf('lib/features/'));
    if (_allowedDirs.keys.any(relative.startsWith)) continue;
    final allowed = _allowed[relative] ?? const <String>{};
    final lines = file.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('//') || trimmed.startsWith('*')) continue;
      for (final match in _literal.allMatches(line)) {
        final quoted = match.group(1)!;
        final text = quoted.substring(1, quoted.length - 1);
        if (!_word.hasMatch(text.replaceAll(_interpolation, ''))) continue;
        if (allowed.contains(text)) continue;
        found.add('$relative:${i + 1}: $quoted');
      }
    }
  }
  return found;
}

void main() {
  test('lib/features has no hardcoded user-visible strings in Text(...), title: or label:', () {
    final found = hardcodedStrings(Directory('lib/features'));
    expect(
      found,
      isEmpty,
      reason: 'Move these into lib/l10n/parts/<area>.arb and use context.l10n (lib/l10n/README.md), '
          'or, for a name or non-text string, add it to _allowed in test/l10n/hardcoded_strings_test.dart:\n'
          '${found.join('\n')}',
    );
  });

  test('every allowlist entry is still used', () {
    for (final entry in _allowed.entries) {
      final file = File(entry.key);
      expect(file.existsSync(), isTrue, reason: '${entry.key} is gone: drop it from _allowed');
      final source = file.readAsStringSync();
      for (final text in entry.value) {
        expect(source.contains("'$text'") || source.contains('"$text"'), isTrue,
            reason: '${entry.key} no longer has "$text": drop it from _allowed');
      }
    }
  });
}
