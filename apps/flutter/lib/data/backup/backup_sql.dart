/// Small helpers the backup export and restore share: column reads that tolerate SQLite's loose typing, the
/// genre and scanlator encodings of the iOS schema, and the novel volume conversions. No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart';

import '../db/scanlator_filter.dart';

int colInt(Object? v) => v == null ? 0 : (v as num).toInt();
int? colIntOrNull(Object? v) => v == null ? null : (v as num).toInt();
double colDouble(Object? v) => v == null ? 0 : (v as num).toDouble();
bool colBool(Object? v) => colInt(v) != 0;
String colString(Object? v) => v == null ? '' : v as String;

/// A bool as SQLite stores it (GRDB writes 1 and 0).
int sqlBool(bool v) => v ? 1 : 0;

/// The genres in a stored `genre` column: split on commas, trimmed of spaces and tabs, empties dropped (iOS
/// `SManga.genres`; Swift's `.whitespaces` leaves line breaks alone).
List<String> splitGenres(String? genre) {
  if (genre == null || genre.isEmpty) return const [];
  return [
    for (final part in genre.split(','))
      if (_trimSpaces(part) case final g when g.isNotEmpty) g,
  ];
}

String _trimSpaces(String s) {
  bool space(int c) =>
      c == 0x20 ||
      c == 0x09 ||
      c == 0xA0 ||
      c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200A) ||
      c == 0x202F ||
      c == 0x205F ||
      c == 0x3000;
  var start = 0, end = s.length;
  while (start < end && space(s.codeUnitAt(start))) {
    start++;
  }
  while (end > start && space(s.codeUnitAt(end - 1))) {
    end--;
  }
  return s.substring(start, end);
}

/// Genres as the schema stores them, null when there are none.
String? joinGenres(List<String> genres) =>
    genres.isEmpty ? null : genres.join(', ');

/// `mangas.filtered_scanlators`: J2K's `[a][b]` encoding, shared with the chapter list ([ScanlatorFilter.decode]).
Set<String> decodeScanlators(String? stored) => ScanlatorFilter.decode(stored);

/// The stored form, sorted so equal sets store equally; null when empty ([ScanlatorFilter.encode]).
String? encodeScanlators(Iterable<String> scanlators) =>
    ScanlatorFilter.encode(scanlators);

/// `novel_chapter.volume` (a number, -1 for none) as the backup's volume name (iOS `novelVolumeName`).
String novelVolumeName(double volume) {
  if (volume < 0) return '';
  if (volume == volume.roundToDouble()) return volume.toInt().toString();
  return volume.toString();
}

/// The first number in a volume name ("2", "Volume 2", "Vol. 2.5"), -1 when there is none (iOS
/// `novelVolumeNumber`).
double novelVolumeNumber(String name) {
  bool digit(int i) =>
      i < name.length &&
      name.codeUnitAt(i) >= 0x30 &&
      name.codeUnitAt(i) <= 0x39;
  var start = 0;
  while (start < name.length && !digit(start)) {
    start++;
  }
  if (start >= name.length) return -1;
  var end = start;
  var dot = false;
  while (end < name.length) {
    if (digit(end)) {
      end++;
    } else if (name[end] == '.' && !dot && digit(end + 1)) {
      dot = true;
      end++;
    } else {
      break;
    }
  }
  return double.tryParse(name.substring(start, end)) ?? -1;
}

/// A cover that is a web address; a local file path never travels (iOS `remoteCover`).
String? remoteCover(String? url) {
  final trimmed = url == null ? null : _trimSpaces(url);
  if (trimmed == null || trimmed.isEmpty) return null;
  if (trimmed.startsWith('/') ||
      trimmed.startsWith('~') ||
      trimmed.toLowerCase().startsWith('file:')) {
    return null;
  }
  return trimmed;
}

String? nonEmpty(String? s) => s == null || s.isEmpty ? null : s;

/// Runs [body] in a savepoint: an exception rolls it back and is rethrown, so one failing entry leaves no half
/// rows while the rest of the restore still commits.
T inSavepoint<T>(Database db, T Function() body) {
  db.execute('SAVEPOINT backup_entry');
  try {
    final result = body();
    db.execute('RELEASE backup_entry');
    return result;
  } catch (_) {
    db.execute('ROLLBACK TO backup_entry');
    db.execute('RELEASE backup_entry');
    rethrow;
  }
}
