/// The account sync contract's rows, merge rule, times and keys (iOS `MangaData/Cloud/CloudRow.swift`,
/// `contracts/fixtures/sync/README.md`). No Flutter imports.
library;

import 'cloud_json.dart';

/// Milliseconds since 1970.
typedef Millis = int;

/// The three synced tables (`library_items`, `progress`, `categories` on the server).
enum CloudTable {
  library,
  progress,
  categories;

  static CloudTable? fromName(String? name) {
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// One row of the sync contract: its keys, its `data`, when it last changed (server clock, ms) and whether it is a
/// tombstone.
class CloudRow {
  CloudRow({
    required this.table,
    this.itemKey = '',
    this.unitKey = '',
    this.categoryKey = '',
    this.kind,
    JsonMap? data,
    required this.updatedAt,
    this.deleted = false,
  }) : data = data ?? <String, Object?>{};

  final CloudTable table;

  /// `manga:<sourceId>:<url>`, `media:<sourceId>:<url>` or `novel:<sourceId>:<url>` (library and progress).
  String itemKey;

  /// `ch:<url>` (manga and novel chapters) or `ep:<season>:<number>` (progress only).
  String unitKey;

  /// `<kind>:<lowercased name>` (categories only).
  String categoryKey;

  /// `manga`, `anime`, `movie`, `tv` or `novel` (library only).
  String? kind;
  JsonMap data;
  Millis updatedAt;
  bool deleted;

  CloudRow copy({Millis? updatedAt, JsonMap? data, bool? deleted}) => CloudRow(
    table: table,
    itemKey: itemKey,
    unitKey: unitKey,
    categoryKey: categoryKey,
    kind: kind,
    data: data ?? Map.of(this.data),
    updatedAt: updatedAt ?? this.updatedAt,
    deleted: deleted ?? this.deleted,
  );

  /// The row's identity within its table.
  String get key => switch (table) {
    CloudTable.library => itemKey,
    CloudTable.progress => '$itemKey\n$unitKey',
    CloudTable.categories => categoryKey,
  };

  /// `data.position_ms`, 0 when missing (the progress tie-break).
  int get positionMs => Cj.integer(data['position_ms']) ?? 0;

  /// A row as the server sends it (and as `merge-cases.json` writes it); null without its keys or time.
  static CloudRow? fromJson(CloudTable table, JsonMap json) {
    final time = CloudTime.parse(Cj.string(json['updated_at']) ?? '');
    if (time == null) return null;
    final row = CloudRow(
      table: table,
      itemKey: Cj.string(json['item_key']) ?? '',
      unitKey: Cj.string(json['unit_key']) ?? '',
      categoryKey: Cj.string(json['category_key']) ?? '',
      kind: Cj.string(json['kind']),
      data: Map.of(Cj.object(json['data']) ?? const {}),
      updatedAt: time,
      deleted: Cj.boolean(json['deleted']) ?? false,
    );
    switch (table) {
      case CloudTable.library:
        if (row.itemKey.isEmpty) return null;
      case CloudTable.progress:
        if (row.itemKey.isEmpty || row.unitKey.isEmpty) return null;
      case CloudTable.categories:
        if (row.categoryKey.isEmpty) return null;
    }
    return row;
  }

  /// The row as `sync_push` takes it.
  JsonMap toJson() {
    final json = <String, Object?>{
      'data': data,
      'updated_at': CloudTime.format(updatedAt),
      'deleted': deleted,
    };
    switch (table) {
      case CloudTable.library:
        json['item_key'] = itemKey;
        json['kind'] = kind ?? 'manga';
      case CloudTable.progress:
        json['item_key'] = itemKey;
        json['unit_key'] = unitKey;
      case CloudTable.categories:
        json['category_key'] = categoryKey;
    }
    return json;
  }

  @override
  bool operator ==(Object other) =>
      other is CloudRow &&
      other.table == table &&
      other.itemKey == itemKey &&
      other.unitKey == unitKey &&
      other.categoryKey == categoryKey &&
      other.kind == kind &&
      other.updatedAt == updatedAt &&
      other.deleted == deleted &&
      Cj.equals(other.data, data);

  @override
  int get hashCode => Object.hash(table, itemKey, unitKey, categoryKey, kind, updatedAt, deleted, Cj.hash(data));

  @override
  String toString() => 'CloudRow(${table.name} $key @$updatedAt${deleted ? ' deleted' : ''})';
}

/// The merge rule every Yorin app and the server share (`README`, "Merge rule").
abstract final class CloudMerge {
  /// Whether [incoming] replaces [local].
  static bool incomingWins(CloudRow? local, CloudRow incoming) {
    // A tombstone for something this device never had is ignored.
    if (local == null) return !incoming.deleted;
    if (incoming.updatedAt > local.updatedAt) return true;
    if (incoming.table == CloudTable.progress && incoming.updatedAt == local.updatedAt) {
      return incoming.positionMs > local.positionMs;
    }
    return false;
  }
}

/// ISO 8601 times as the contract writes them (UTC, milliseconds) and as Postgres sends them back (any fraction,
/// `Z` or a `+hh:mm` offset).
abstract final class CloudTime {
  static String format(Millis millis) {
    final seconds = (millis / 1000).floor();
    final fraction = millis - seconds * 1000;
    final days = (seconds / 86400).floor();
    final secondOfDay = seconds - days * 86400;
    final (year, month, day) = civil(days);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${year.toString().padLeft(4, '0')}-${two(month)}-${two(day)}T${two(secondOfDay ~/ 3600)}:'
        '${two(secondOfDay ~/ 60 % 60)}:${two(secondOfDay % 60)}.${fraction.toString().padLeft(3, '0')}Z';
  }

  /// Days since 1970-01-01 (Howard Hinnant's `days_from_civil`).
  static int daysFromCivil(int year, int month, int day) {
    final y = month <= 2 ? year - 1 : year;
    final era = (y >= 0 ? y : y - 399) ~/ 400;
    final yoe = y - era * 400;
    final doy = (153 * (month > 2 ? month - 3 : month + 9) + 2) ~/ 5 + day - 1;
    final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
    return era * 146097 + doe - 719468;
  }

  /// The date of a day since 1970-01-01 (`civil_from_days`).
  static (int, int, int) civil(int days) {
    final z = days + 719468;
    final era = (z >= 0 ? z : z - 146096) ~/ 146097;
    final doe = z - era * 146097;
    final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
    final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
    final mp = (5 * doy + 2) ~/ 153;
    final d = doy - (153 * mp + 2) ~/ 5 + 1;
    final m = mp < 10 ? mp + 3 : mp - 9;
    final y = yoe + era * 400 + (m <= 2 ? 1 : 0);
    return (y, m, d);
  }

  static Millis? parse(String input) {
    // yyyy-MM-ddTHH:mm:ss[.fraction](Z|±hh[:mm]); Postgres may use a space for the T.
    final text = input.trim();
    if (text.length < 19) return null;
    int? number(int start, int end) => end <= text.length ? int.tryParse(text.substring(start, end)) : null;
    final year = number(0, 4), month = number(5, 7), day = number(8, 10);
    final hour = number(11, 13), minute = number(14, 16), second = number(17, 19);
    if (year == null || month == null || day == null || hour == null || minute == null || second == null) {
      return null;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    var index = 19;
    var millis = 0;
    if (index < text.length && text[index] == '.') {
      index++;
      final digits = StringBuffer();
      while (index < text.length && _isDigit(text.codeUnitAt(index))) {
        digits.write(text[index]);
        index++;
      }
      millis = int.tryParse('${digits}000'.substring(0, 3)) ?? 0;
    }
    var offsetSeconds = 0;
    if (index < text.length) {
      final sign = text[index];
      if (sign == '+' || sign == '-') {
        final rest = text.substring(index + 1).replaceAll(':', '');
        final hours = int.tryParse(rest.length >= 2 ? rest.substring(0, 2) : rest) ?? 0;
        final minutes = rest.length >= 4 ? int.tryParse(rest.substring(2, 4)) ?? 0 : 0;
        offsetSeconds = (hours * 3600 + minutes * 60) * (sign == '-' ? -1 : 1);
      } else if (sign != 'Z' && sign != 'z') {
        return null;
      }
    }
    final seconds = daysFromCivil(year, month, day) * 86400 + hour * 3600 + minute * 60 + second - offsetSeconds;
    return seconds * 1000 + millis;
  }

  static bool _isDigit(int c) => c >= 48 && c <= 57;
}

/// Media kinds as the contract names them (`MediaKind` raw values 0 anime, 1 movie, 2 tv, 3 other).
enum CloudMediaKind {
  anime(0),
  movie(1),
  tv(2),
  other(3);

  const CloudMediaKind(this.code);
  final int code;

  static CloudMediaKind fromCode(int? code) =>
      values.firstWhere((k) => k.code == code, orElse: () => CloudMediaKind.anime);
}

/// The contract's keys (`README`, "Keys"): source id + the source's relative URL.
abstract final class CloudKeys {
  static String manga(int source, String url) => 'manga:$source:$url';
  static String media(int source, String url) => 'media:$source:$url';
  static String novel(int source, String url) => 'novel:$source:$url';

  /// A novel item key's source id and URL (which may itself hold colons, `sha256:<hex>` for a local book).
  static ({int source, String url})? parseNovel(String key) {
    final parts = _split3(key);
    if (parts == null || parts.$1 != 'novel') return null;
    final source = int.tryParse(parts.$2);
    if (source == null) return null;
    return (source: source, url: parts.$3);
  }

  static String chapter(String url) => 'ch:$url';

  /// Movies are always `ep:0:1`.
  static const movie = 'ep:0:1';

  /// `ep:<season>:<number>`, shared by sub, dub and every URL of one episode. Without a season (-1) the episode is
  /// season 1. Null when the episode has no number.
  static String? episode({
    required CloudMediaKind kind,
    required double season,
    double mediaSeason = -1,
    required double number,
  }) {
    if (kind == CloudMediaKind.movie) return movie;
    if (number < 0) return null;
    final resolved = season >= 0 ? season : (mediaSeason >= 0 ? mediaSeason : 1);
    return 'ep:${resolved.truncate()}:${format(number)}';
  }

  static String category(String kind, String name) => '$kind:${name.toLowerCase()}';

  /// `3` for 3.0, `12.5` for 12.5.
  static String format(double number) {
    if (number.roundToDouble() == number && number.abs() < 1e15) return number.toInt().toString();
    return number.toString();
  }

  /// An item key's parts: whether it is manga, the source id and the URL (which may itself hold colons).
  static ({bool manga, int source, String url})? parseItem(String key) {
    final parts = _split3(key);
    if (parts == null) return null;
    final source = int.tryParse(parts.$2);
    if (source == null) return null;
    return switch (parts.$1) {
      'manga' => (manga: true, source: source, url: parts.$3),
      'media' => (manga: false, source: source, url: parts.$3),
      _ => null,
    };
  }

  /// A category key's kind and lowercased name.
  static ({String kind, String name})? parseCategory(String key) {
    final colon = key.indexOf(':');
    if (colon < 0) return null;
    return (kind: key.substring(0, colon), name: key.substring(colon + 1));
  }

  /// The contract's kind for a media entry. "Other" travels as anime.
  static String kindOf(CloudMediaKind kind) => switch (kind) {
    CloudMediaKind.anime || CloudMediaKind.other => 'anime',
    CloudMediaKind.tv => 'tv',
    CloudMediaKind.movie => 'movie',
  };

  static CloudMediaKind mediaKind(String? kind) => switch (kind) {
    'tv' => CloudMediaKind.tv,
    'movie' => CloudMediaKind.movie,
    _ => CloudMediaKind.anime,
  };

  static const mediaCategoryKind = 'anime';
  static const mangaCategoryKind = 'manga';
  static const novelCategoryKind = 'novel';

  /// `a:b:rest` split at the first two colons (Swift's `split(maxSplits: 2, omittingEmptySubsequences: false)`).
  static (String, String, String)? _split3(String key) {
    final first = key.indexOf(':');
    if (first < 0) return null;
    final second = key.indexOf(':', first + 1);
    if (second < 0) return null;
    return (key.substring(0, first), key.substring(first + 1, second), key.substring(second + 1));
  }
}
