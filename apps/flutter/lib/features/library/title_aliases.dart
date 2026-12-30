/// The cached English titles (iOS `TitleAliases`): the `title_alias` rows keyed by kind and normalised title, and
/// what a label shows under Settings › Library › "English titles".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart' show MediaKind;
import '../../data/db/providers.dart';
import '../../data/db/yorin_database.dart';
import '../../data/settings/settings_providers.dart';
import '../../domain/media/title_alias_rules.dart';
import '../settings/settings_keys.dart';

/// Which names a title has an English alias for (iOS `TitleKind`).
enum TitleKind {
  manga,
  anime;

  /// Anime only for media entries: movies and TV show their title as it is (iOS `TitleAliases.kind`).
  static TitleKind? ofMedia(MediaKind kind) => kind == MediaKind.anime ? TitleKind.anime : null;
}

/// The cache, with the switch's state, as labels read it.
class TitleAliases {
  const TitleAliases({this.english = const {}, this.englishOn = false});

  /// English titles by `kind|normalised title`, whatever the switch.
  final Map<String, String> english;
  final bool englishOn;

  static String _id(TitleKind kind, String key) => '${kind.name}|$key';

  /// The cached English title of a series, whatever the switch.
  String? englishTitle(String title, TitleKind? kind) =>
      kind == null || english.isEmpty ? null : english[_id(kind, TitleAliasRules.normalise(title))];

  /// The title a label shows; `kind` null (movies, TV) shows it as it is.
  String display(String title, {TitleKind? kind = TitleKind.manga}) => TitleAliasRules.display(
        title: title,
        hasKind: kind != null,
        englishOn: englishOn,
        english: englishTitle(title, kind),
      );

  /// The series page's second line (iOS `otherName`): the original title while the English one is shown, otherwise
  /// the English one.
  String? otherName(String title, {TitleKind? kind = TitleKind.manga}) => TitleAliasRules.otherName(
        title: title,
        hasKind: kind != null,
        englishOn: englishOn,
        english: englishTitle(title, kind),
      );

  /// Reads every row of `title_alias` that has an English title.
  static Map<String, String> load(YorinDatabase db) => db.read((raw) => {
        for (final r in raw.select('SELECT title_key, kind, english FROM title_alias WHERE english IS NOT NULL'))
          '${r['kind']}|${r['title_key']}': r['english'] as String,
      });
}

/// The `title_alias` cache, re-read when the table changes.
final titleAliasCacheProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.watch(const {'title_alias'}, () => TitleAliases.load(db));
});

/// The cache with the "English titles" switch (iOS `TitleAliases.shared`): labels read `display`, searches
/// `englishTitle`.
final titleAliasesProvider = Provider<TitleAliases>((ref) => TitleAliases(
      english: ref.watch(titleAliasCacheProvider).value ?? const {},
      englishOn: ref.watch(boolSettingProvider(AppSettingKeys.englishTitles)),
    ));
