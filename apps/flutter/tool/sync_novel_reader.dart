// Copies the novel reader's web bundle and its fonts into the app's assets (P19b wiring): the built page from
// `shared/novel-reader/dist` and the iOS app's reader fonts from `apps/ios/Resources/NovelFonts`.
//
//   dart run tool/sync_novel_reader.dart          copy
//   dart run tool/sync_novel_reader.dart --check  exit 1 when assets/novel_reader is out of date (CI)
//
// Run from apps/flutter.
import 'dart:io';

import 'package:path/path.dart' as p;

const target = 'assets/novel_reader';
const copies = <(String, String, List<String>)>[
  ('../../shared/novel-reader/dist', target, ['reader.html', 'novel-reader.css', 'novel-reader.js']),
  (
    '../ios/Resources/NovelFonts',
    '$target/fonts',
    [
      'Newsreader.ttf',
      'Newsreader-Italic.ttf',
      'AtkinsonHyperlegible-Regular.ttf',
      'AtkinsonHyperlegible-Bold.ttf',
      'AtkinsonHyperlegible-Italic.ttf',
      'OFL-Newsreader.txt',
      'OFL-AtkinsonHyperlegible.txt',
    ],
  ),
];

void main(List<String> args) {
  final check = args.contains('--check');
  var stale = false;
  for (final (from, to, names) in copies) {
    Directory(to).createSync(recursive: true);
    for (final name in names) {
      final source = File(p.join(from, name));
      if (!source.existsSync()) {
        stderr.writeln('Not found: ${source.path} (run from apps/flutter)');
        exit(2);
      }
      final dest = File(p.join(to, name));
      final same = dest.existsSync() && _equal(source.readAsBytesSync(), dest.readAsBytesSync());
      if (same) continue;
      stale = true;
      if (check) {
        stderr.writeln('Out of date: ${dest.path}');
      } else {
        source.copySync(dest.path);
        stdout.writeln('Copied ${dest.path}');
      }
    }
  }
  if (check && stale) exit(1);
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
