/// Migration without a screen (iOS `MigrationConfirm.swift`, `AppDatabase+Migration`, `BatchMigration.swift`): the
/// title match, the options, the database move and the batch queue.
library;

import '../../domain/sources/source_language_groups.dart';
import 'dart:math' as math;

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart' show MigrationOptions;
import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/db/chapter_recognition.dart';
import '../../l10n/l10n.dart';
import '../details/details_hooks.dart' show downloadsGatewayProvider;
import '../details/details_model.dart' show sourceDisplayName;

/// How a search result's title is compared with the series being migrated, after Mihon's `BaseSmartSearchEngine`:
/// normalised Levenshtein similarity on cleaned titles, with 0.4 as the lowest acceptable score.
abstract final class MigrationTitleMatch {
  static const threshold = 0.4;

  /// Lowercased, text in brackets dropped, punctuation turned into spaces, spaces collapsed.
  static String clean(String title) {
    final lowered = title.toLowerCase();
    var depth = 0;
    final kept = StringBuffer();
    for (final rune in lowered.runes) {
      final c = String.fromCharCode(rune);
      if ('([{<'.contains(c)) {
        depth++;
      } else if (')]}>'.contains(c)) {
        depth = math.max(0, depth - 1);
      } else if (depth == 0) {
        kept.write(c);
      }
    }
    // A title that is mostly brackets ("[Oneshot] (x)") keeps its text instead.
    final base = kept.toString().trim().runes.length <= 2 ? lowered : kept.toString();
    final spaced = String.fromCharCodes([
      for (final rune in base.runes) _isLetterOrDigit(rune) ? rune : 0x20,
    ]);
    return spaced.split(' ').where((s) => s.isNotEmpty).join(' ');
  }

  static bool _isLetterOrDigit(int rune) {
    final s = String.fromCharCode(rune);
    return s.toLowerCase() != s.toUpperCase() || RegExp(r'\d').hasMatch(s) || rune > 0x2FF && !RegExp(r'[\s\p{P}\p{S}]', unicode: true).hasMatch(s);
  }

  /// 1 for equal strings, 0 for nothing in common.
  static double similarity(String lhs, String rhs) {
    final left = lhs.runes.toList();
    final right = rhs.runes.toList();
    final longest = math.max(left.length, right.length);
    if (longest == 0) return 1;
    return 1 - _levenshtein(left, right) / longest;
  }

  /// The better of the raw and cleaned comparisons.
  static double score(String title, String candidate) {
    final raw = similarity(title.toLowerCase(), candidate.toLowerCase());
    final cleaned = similarity(clean(title), clean(candidate));
    return math.max(raw, cleaned);
  }

  /// The best-scoring candidate at or above the threshold; ties keep the source's order.
  static T? best<T>(String title, Iterable<T> candidates, String Function(T) candidateTitle) {
    T? best;
    var bestScore = -1.0;
    for (final candidate in candidates) {
      final value = score(title, candidateTitle(candidate));
      if (value >= threshold && value > bestScore) {
        best = candidate;
        bestScore = value;
      }
    }
    return best;
  }

  static int _levenshtein(List<int> a, List<int> b) {
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var previous = List<int>.generate(b.length + 1, (i) => i);
    var current = List<int>.filled(b.length + 1, 0);
    for (var row = 0; row < a.length; row++) {
      current[0] = row + 1;
      for (var column = 0; column < b.length; column++) {
        current[column + 1] = math.min(
          math.min(previous[column + 1] + 1, current[column] + 1),
          previous[column] + (a[row] == b[column] ? 0 : 1),
        );
      }
      final swap = previous;
      previous = current;
      current = swap;
    }
    return previous[b.length];
  }
}

/// Android's "Advanced search mode" (Mihon `BaseSmartSearchEngine.deepSearch`): the title is cleaned and searched
/// again by its words, and every result is scored against the cleaned title.
abstract final class MigrationDeepSearch {
  static final _plain = RegExp(r'[^a-zA-Z0-9\- ]');
  static final _letters = RegExp(r'[^\p{L}0-9\- ]', unicode: true);
  static final _spaces = RegExp(r' +');
  static final _chapterRef = RegExp(r'((- часть|- глава) \d*)');

  static String _withoutBrackets(String text, bool forward) {
    final open = forward ? '([<{' : ')]}>';
    final close = forward ? ')]}>' : '([<{';
    var depth = 0;
    final out = <String>[];
    for (final c in (forward ? text.split('') : text.split('').reversed)) {
      if (open.contains(c)) {
        depth++;
      } else if (close.contains(c)) {
        if (depth > 0) depth--;
      } else if (depth == 0) {
        out.add(c);
      }
    }
    return (forward ? out : out.reversed).join();
  }

  static String clean(String title) {
    final pre = title.toLowerCase();
    var cleaned = _withoutBrackets(pre, true);
    if (cleaned.length <= 5) cleaned = _withoutBrackets(pre, false);
    cleaned = cleaned.replaceAll(_chapterRef, ' ').trim();
    final english = cleaned.replaceAll(_plain, ' ');
    cleaned = english.length <= 5 ? cleaned.replaceAll(_letters, ' ') : english;
    return cleaned.trim().replaceAll(' - ', ' ').replaceAll(_spaces, ' ').trim();
  }

  /// The cleaned title, its two longest words, its longest word, its first two words, its first word.
  static List<String> queries(String cleanedTitle) {
    final words = cleanedTitle.split(' ');
    if (words.isEmpty) return const [];
    final byLength = [...words]..sort((a, b) => b.length.compareTo(a.length));
    final all = [
      [cleanedTitle],
      byLength.take(2).toList(),
      byLength.take(1).toList(),
      words.take(2).toList(),
      words.take(1).toList(),
    ];
    return [for (final q in all.map((l) => l.join(' ').trim()).toSet()) q];
  }

  /// Searches every query with [search] (the extra keywords appended) and returns the closest result at or above
  /// the threshold. [titleOf] reads a result's title.
  static Future<T?> best<T>(
    String title,
    String? extra,
    Future<List<T>> Function(String query) search,
    String Function(T) titleOf,
  ) async {
    final cleaned = clean(title);
    final queries = MigrationDeepSearch.queries(cleaned);
    T? best;
    var bestScore = -1.0;
    final results = await Future.wait([
      for (final q in queries) search(extra == null || extra.isEmpty ? q : '$q $extra'),
    ]);
    for (final candidates in results) {
      for (final candidate in candidates) {
        final score = queries.length > 1 || candidates.length > 1
            ? MigrationTitleMatch.similarity(cleaned, clean(titleOf(candidate)))
            : 1.0;
        if (score >= MigrationTitleMatch.threshold && score > bestScore) {
          best = candidate;
          bestScore = score;
        }
      }
    }
    return best;
  }
}

/// Which sources migration searches, and in what order (iOS `MigrationSourceOrder`, J2K's `PreMigrationController`):
/// the saved list ("id/id/id") gives the enabled sources in order; with nothing saved, every source that is not
/// hidden is enabled.
abstract final class MigrationSourceOrder {
  static List<int> parse(String saved) => [for (final part in saved.split('/')) ?int.tryParse(part)];

  /// The saved form of the enabled entries, in order.
  static String encode(List<MigrationSourceEntry> entries) => [for (final e in entries) if (e.enabled) '${e.source.id}'].join('/');

  /// Enabled sources first in the saved order, then the rest by language and name. Sources in disabled languages are
  /// left out, and [excluding] (the series' own source).
  static List<MigrationSourceEntry> entries({
    required List<MangaSource> sources,
    required String saved,
    required Set<String> hidden,
    required Set<String> languages,
    int? excluding,
  }) {
    final order = parse(saved);
    final candidates = [
      for (final s in sources)
        if (s.id != excluding && s.kind != SourceKind.demo && SourceLanguageGroups.isVisible(s.lang, languages)) s,
    ]..sort((a, b) {
        final lang = a.lang.compareTo(b.lang);
        return lang != 0 ? lang : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    bool isEnabled(MangaSource s) => order.isEmpty ? !hidden.contains('${s.id}') : order.contains(s.id);
    final position = {for (var i = 0; i < candidates.length; i++) candidates[i].id: i};
    int rank(MangaSource s) => order.contains(s.id) ? order.indexOf(s.id) : 1 << 30;
    final enabled = [for (final s in candidates) if (isEnabled(s)) s]
      ..sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : position[a.id]!.compareTo(position[b.id]!));
    return [
      for (final s in enabled) MigrationSourceEntry(s, true),
      for (final s in candidates) if (!isEnabled(s)) MigrationSourceEntry(s, false),
    ];
  }
}

class MigrationSourceEntry {
  MigrationSourceEntry(this.source, this.enabled);
  final MangaSource source;
  bool enabled;
}

/// What a migration carries over (J2K's `MigrationFlags`): bit 0 chapters, 1 categories, 2 tracking.
class MigrationFlags {
  const MigrationFlags(this.flags);

  static const chapters = 1;
  static const categories = 2;
  static const tracking = 4;
  static const all = MigrationFlags(7);

  final int flags;

  bool has(int option) => flags & option != 0;
  MigrationFlags toggled(int option, bool on) => MigrationFlags(on ? flags | option : flags & ~option);

  /// The repository's options.
  MigrationOptions toOptions() => MigrationOptions(chapters: has(chapters), categories: has(categories), tracking: has(tracking));
}

/// A manga on another source that a series could move to.
class MigrationTarget {
  const MigrationTarget({required this.source, required this.manga, this.chapters});
  final MangaSource source;
  final SourceManga manga;

  /// How many chapters it has, once counted.
  final int? chapters;

  MigrationTarget withChapters(int count) => MigrationTarget(source: source, manga: manga, chapters: count);
}

/// How many chapters a title has and its newest chapter number, to compare a migration target with the current entry
/// (iOS `ChapterSummary`).
class ChapterSummary {
  const ChapterSummary({required this.count, this.latest});

  /// From chapter numbers as the sources and the database keep them (negative = unknown).
  factory ChapterSummary.ofNumbers(Iterable<double> numbers) {
    final list = numbers.toList();
    final known = list.where((n) => n >= 0);
    return ChapterSummary(count: list.length, latest: known.isEmpty ? null : known.reduce(math.max));
  }

  /// From a source's chapters, reading the number from the name when the source gave none.
  factory ChapterSummary.ofSource(List<SourceChapter> chapters, String mangaTitle) => ChapterSummary.ofNumbers([
        for (final c in chapters)
          c.chapterNumber >= 0 ? c.chapterNumber : ChapterRecognition.parseChapterNumber(c.name, mangaTitle),
      ]);

  final int count;

  /// The highest recognised chapter number, null when none is known.
  final double? latest;

  /// "12 chapters · latest 11".
  String text([L10n? l10n]) {
    final s = l10n ?? currentL10n();
    final newest = latest;
    return newest == null ? s.browseChapterSummary(count) : s.browseChapterSummaryLatest(count, format(newest));
  }

  /// Whether this has a newer chapter, or more chapters, than [other].
  bool isAheadOf(ChapterSummary other) {
    final mine = latest, theirs = other.latest;
    if (mine != null && theirs != null && mine != theirs) return mine > theirs;
    return count > other.count;
  }

  static String format(double number) => number == number.roundToDouble() ? '${number.toInt()}' : '$number';
}

/// Moves or copies one library entry onto another manga (J2K's `MigrationProcessAdapter`).
class MigrationRunner {
  MigrationRunner(this.ref);
  final Ref ref;

  /// Fetches the target's details and chapters, stores them, then carries over what [options] say. Returns the
  /// target's id.
  Future<int> migrate({
    required MangaRecord from,
    required MigrationTarget to,
    required MigrationFlags options,
    required bool replace,
  }) async {
    final oldId = from.id;
    if (oldId == null) throw StateError(currentL10n().browseSeriesNotInLibrary);
    final repo = ref.read(mangaRepositoryProvider);
    final chapterRepo = ref.read(chapterRepositoryProvider);
    var target = repo.networkToLocal(to.manga, to.source.id);
    final targetId = target.id!;
    // The new entry needs its details and chapters before read state can carry over.
    final details = await to.source.details(to.manga);
    final fetched = await to.source.chapters(details);
    target = repo.save(MangaRecord(
      id: targetId,
      source: target.source,
      url: target.url,
      title: details.title.isEmpty ? target.title : details.title,
      artist: details.artist ?? target.artist,
      author: details.author ?? target.author,
      description: details.description ?? target.description,
      genre: details.genres.isEmpty ? target.genre : details.genres.join(', '),
      status: details.status.code,
      thumbnailUrl: details.thumbnailUrl ?? target.thumbnailUrl,
      favorite: target.favorite,
      lastUpdate: target.lastUpdate,
      initialized: true,
      viewerFlags: target.viewerFlags,
      hideTitle: target.hideTitle,
      chapterFlags: target.chapterFlags,
      dateAdded: target.dateAdded,
      filteredScanlators: target.filteredScanlators,
      updateStrategy: target.updateStrategy,
      memo: target.memo,
    ));
    final known = {for (final c in chapterRepo.chaptersOf(targetId)) c.url};
    final now = nowMillis();
    final fresh = [
      for (var i = 0; i < fetched.length; i++)
        if (!known.contains(fetched[i].url))
          ChapterRecord(
            mangaId: targetId,
            url: fetched[i].url,
            name: fetched[i].name,
            scanlator: fetched[i].scanlator,
            chapterNumber: fetched[i].chapterNumber,
            sourceOrder: i,
            dateFetch: now,
            dateUpload: fetched[i].dateUpload,
          ),
    ];
    if (fresh.isNotEmpty) chapterRepo.insertAll(fresh);
    repo.migrate(oldId, targetId, options: options.toOptions(), replace: replace);
    return targetId;
  }

  /// iOS batch migration's "Delete downloads of the old entries": the downloaded chapters of [old] are removed once it
  /// was migrated (the old entry itself has left the library).
  void deleteDownloadsOf(MangaRecord old) {
    final id = old.id;
    if (id == null) return;
    final chapters = ref.read(chapterRepositoryProvider).chaptersOf(id);
    if (chapters.isEmpty) return;
    final source = ref.read(sourceByIdProvider(old.source));
    final name = (source == null ? null : sourceDisplayName(source)) ??
        ref.read(mangaRepositoryProvider).sourceName(old.source) ??
        currentL10n().detailsSourceFallbackName(old.source);
    ref.read(downloadsGatewayProvider).delete(chapters, old, sourceName: name);
  }
}

final migrationRunnerProvider = Provider<MigrationRunner>(MigrationRunner.new);
