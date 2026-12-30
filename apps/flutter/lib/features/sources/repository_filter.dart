/// The repository page's search and chips (iOS `RepositoryFilter`): what is shown out of a repository's lists.
library;

import '../browse/source_sections.dart' show languageName;
import 'sources_catalog.dart';
import 'sources_logic.dart';

enum RepositoryStatus { all, installed, updates, notInstalled }

enum RepositoryLanguageKind { yours, all, only }

/// Which languages the page lists: the user's, every one, or one code (iOS `RepositoryFilter.Language`).
class RepositoryLanguage {
  const RepositoryLanguage.yours() : kind = RepositoryLanguageKind.yours, code = null;
  const RepositoryLanguage.all() : kind = RepositoryLanguageKind.all, code = null;
  const RepositoryLanguage.only(String this.code) : kind = RepositoryLanguageKind.only;

  final RepositoryLanguageKind kind;
  final String? code;

  bool get isYours => kind == RepositoryLanguageKind.yours;

  @override
  bool operator ==(Object other) => other is RepositoryLanguage && other.kind == kind && other.code == code;

  @override
  int get hashCode => Object.hash(kind, code);
}

class RepositoryFilter {
  const RepositoryFilter({
    this.query = '',
    this.status = RepositoryStatus.all,
    this.language = const RepositoryLanguage.yours(),
    this.showsAdult = false,
  });

  final String query;
  final RepositoryStatus status;
  final RepositoryLanguage language;
  final bool showsAdult;

  RepositoryFilter copyWith({String? query, RepositoryStatus? status, RepositoryLanguage? language, bool? showsAdult}) =>
      RepositoryFilter(
        query: query ?? this.query,
        status: status ?? this.status,
        language: language ?? this.language,
        showsAdult: showsAdult ?? this.showsAdult,
      );

  bool get isDefault => this == const RepositoryFilter();

  @override
  bool operator ==(Object other) =>
      other is RepositoryFilter &&
      other.query == query &&
      other.status == status &&
      other.language == language &&
      other.showsAdult == showsAdult;

  @override
  int get hashCode => Object.hash(query, status, language, showsAdult);

  static const _from = 'àáâãäåāăąçćčďđèéêëēėęěìíîïīįłñńňòóôõöøōőŕřśšşșťţțùúûüūůűųýÿźžż';
  static const _to = 'aaaaaaaaacccddeeeeeeeeiiiiiilnnnooooooooorrssssttttuuuuuuuuyyzzz';

  /// Lower case, no accents, so "Pokemon" finds "Pokémon".
  static String fold(String text) {
    final lower = text.toLowerCase();
    final out = StringBuffer();
    for (final unit in lower.runes) {
      final char = String.fromCharCode(unit);
      final at = _from.indexOf(char);
      out.write(at < 0 ? char : _to[at]);
    }
    return out.toString();
  }

  /// Keeps the entries of [lists] that pass the chips and the search. [lists] already holds the user's languages for
  /// `yours` (see [languagesForLists]).
  RepoLists apply(RepoLists lists) {
    final needle = fold(query.trim());
    final wanted = language.kind == RepositoryLanguageKind.only ? SourcesLogic.languageKey(language.code!) : null;
    bool keep(CatalogEntry item) {
      if (item.nsfw && !showsAdult) return false;
      if (wanted != null && SourcesLogic.languageKey(item.lang) != wanted) return false;
      if (needle.isEmpty) return true;
      return [item.name, item.id, item.lang, languageName(item.lang)].any((text) => fold(text).contains(needle));
    }

    final installed = status == RepositoryStatus.notInstalled ? <CatalogEntry>[] : lists.installed.where(keep).toList();
    final updates = lists.updates.where(keep).toList();
    return RepoLists(
      installed: status == RepositoryStatus.updates ? updates : installed,
      notInstalled: status == RepositoryStatus.installed || status == RepositoryStatus.updates
          ? const []
          : lists.notInstalled.where(keep).toList(),
      updates: updates,
    );
  }

  /// The languages the base lists are cut to: yours for `yours`, every language otherwise ([everyLanguage]).
  Set<String> languagesForLists(Set<String> yours, Set<String> everyLanguage) => language.isYours ? yours : everyLanguage;
}
