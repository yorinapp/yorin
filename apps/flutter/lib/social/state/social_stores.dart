/// Reactions, comments and bets (iOS `ArenaSocialStore.swift`) and suggestions (iOS `SuggestionsStore.swift`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../domain/manga.dart';
import '../../features/library/library_logic.dart' show localSourceId;
import '../../sources/manga_source.dart';
import '../../l10n/l10n.dart';
import '../core/arena_rules.dart';
import '../core/arena_snapshot.dart';
import '../core/friends_client.dart';
import '../core/friends_models.dart';
import '../core/profile_data.dart';
import '../core/friends_json.dart' show inParallel;
import '../core/suggestions.dart';
import 'friends_store.dart';
import 'social_providers.dart';

@immutable
class ArenaSocialState {
  const ArenaSocialState({this.reactions = const {}, this.comments = const {}, this.placingBet = false, this.errorMessage});
  final Map<ReadRef, List<FeedReaction>> reactions;
  final Map<ReadRef, List<FeedComment>> comments;
  final bool placingBet;
  final String? errorMessage;

  ArenaSocialState copyWith({
    Map<ReadRef, List<FeedReaction>>? reactions,
    Map<ReadRef, List<FeedComment>>? comments,
    bool? placingBet,
    String? errorMessage,
    bool clearError = false,
  }) =>
      ArenaSocialState(
        reactions: reactions ?? this.reactions,
        comments: comments ?? this.comments,
        placingBet: placingBet ?? this.placingBet,
        errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      );
}

final arenaSocialProvider = NotifierProvider<ArenaSocialStore, ArenaSocialState>(ArenaSocialStore.new);

class ArenaSocialStore extends Notifier<ArenaSocialState> {
  @override
  ArenaSocialState build() => const ArenaSocialState();

  FriendsService? get _service => ref.read(friendsServiceProvider);
  String? get _me => ref.read(friendsStoreProvider).profile?.id;

  /// Loads the reactions and comments of the feed's reads.
  Future<void> load(List<FeedRow> rows) async {
    final refs = {for (final r in rows) ?r.ref};
    final service = _service;
    if (service == null || refs.isEmpty) return;
    final ids = [for (final r in refs) r.clientId];
    try {
      final reactions = inParallel(service.reactions(ids));
      final comments = inParallel(service.comments(ids));
      final allReactions = await reactions;
      final allComments = await comments;
      final nextReactions = {...state.reactions};
      final nextComments = {...state.comments};
      for (final r in refs) {
        nextReactions[r] = [for (final x in allReactions) if (x.ref == r) x];
        nextComments[r] = [for (final x in allComments) if (x.ref == r) x]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      }
      state = state.copyWith(reactions: nextReactions, comments: nextComments);
    } on Object catch (error) {
      debugPrint('Feed social load failed: $error');
    }
  }

  /// Tap on an emoji: yours already → removed, else set (replacing your other one).
  Future<void> toggle(String emoji, ReadRef read) async {
    final service = _service;
    final me = _me;
    if (service == null || me == null || read.owner == me) return;
    final before = state.reactions[read] ?? const [];
    final (after, removing) = toggled(before, emoji, me, read, DateTime.now());
    state = state.copyWith(reactions: {...state.reactions, read: after});
    try {
      if (removing) {
        await service.removeReaction(read);
      } else {
        await service.react(read, emoji);
      }
    } on Object catch (error) {
      state = state.copyWith(reactions: {...state.reactions, read: before}, errorMessage: _message(error));
    }
  }

  /// The reactions after tapping [emoji], and whether that removed yours.
  static (List<FeedReaction>, bool) toggled(List<FeedReaction> reactions, String emoji, String me, ReadRef read, DateTime now) {
    final mine = reactions.where((r) => r.reactorId == me).firstOrNull;
    final others = [for (final r in reactions) if (r.reactorId != me) r];
    if (mine?.emoji == emoji) return (others, true);
    return ([
      ...others,
      FeedReaction(ownerId: read.owner, clientId: read.clientId, reactorId: me, emoji: emoji, createdAt: now),
    ], false);
  }

  /// Each emoji with its count, in the fixed order; zero counts included.
  static List<(String, int)> counts(List<FeedReaction> reactions) =>
      [for (final e in feedEmoji) (e, reactions.where((r) => r.emoji == e).length)];

  Future<bool> addComment(String text, ReadRef read) async {
    final service = _service;
    if (service == null || FeedComment.validBody(text) == null) return false;
    try {
      final saved = await service.comment(read, text);
      if (saved != null) {
        state = state.copyWith(comments: {...state.comments, read: [...?state.comments[read], saved]});
      }
      return true;
    } on Object catch (error) {
      state = state.copyWith(errorMessage: _message(error));
      return false;
    }
  }

  Future<void> delete(FeedComment comment) async {
    final service = _service;
    if (service == null || comment.authorId != _me) return;
    final before = state.comments[comment.ref] ?? const [];
    state = state.copyWith(comments: {...state.comments, comment.ref: [for (final c in before) if (c.id != comment.id) c]});
    try {
      await service.deleteComment(comment.id);
    } on Object catch (error) {
      state = state.copyWith(comments: {...state.comments, comment.ref: before}, errorMessage: _message(error));
    }
  }

  Future<bool> placeBet(Challenge challenge, int stake) async {
    final service = _service;
    if (service == null || state.placingBet || !ArenaBets.stakes.contains(stake) || !ArenaBets.isOpen(challenge, DateTime.now())) {
      return false;
    }
    state = state.copyWith(placingBet: true);
    try {
      await service.placeBet(challenge.id, stake);
      state = state.copyWith(placingBet: false);
      await ref.read(friendsStoreProvider.notifier).loadArena(force: true);
      return true;
    } on Object catch (error) {
      state = state.copyWith(placingBet: false, errorMessage: _message(error));
      return false;
    }
  }

  void clearError() => state = state.copyWith(clearError: true);
}

String _message(Object error) => error is FriendsError ? error.message : '$error';

// MARK: Suggestions

@immutable
class SuggestionsState {
  const SuggestionsState({this.all = const [], this.loaded = false, this.loading = false, this.toast, this.errorMessage});
  final List<Suggestion> all;
  final bool loaded;
  final bool loading;

  /// A one-line message the manga page and the Arena show briefly.
  final String? toast;
  final String? errorMessage;

  SuggestionsState copyWith({
    List<Suggestion>? all,
    bool? loaded,
    bool? loading,
    String? toast,
    bool clearToast = false,
    String? errorMessage,
    bool clearError = false,
  }) =>
      SuggestionsState(
        all: all ?? this.all,
        loaded: loaded ?? this.loaded,
        loading: loading ?? this.loading,
        toast: clearToast ? null : toast ?? this.toast,
        errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      );
}

/// Where opening a suggestion goes: the manga's details, or a global search for its title.
sealed class SuggestionDestination {
  const SuggestionDestination();
}

class SuggestionDetails extends SuggestionDestination {
  const SuggestionDetails(this.sourceId, this.manga);
  final int sourceId;
  final SourceManga manga;
}

class SuggestionSearch extends SuggestionDestination {
  const SuggestionSearch(this.query);
  final String query;
}

final suggestionsProvider = NotifierProvider<SuggestionsStore, SuggestionsState>(SuggestionsStore.new);

class SuggestionsStore extends Notifier<SuggestionsState> {
  String? _loadedFor;
  DateTime _lastLoad = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  SuggestionsState build() => const SuggestionsState();

  FriendsService? get _service => ref.read(friendsServiceProvider);
  String? get me => ref.read(friendsStoreProvider).profile?.id;
  ArenaSnapshot? get _arena => ref.read(friendsStoreProvider).arena;

  bool get isAvailable => _service != null && ref.read(friendsStoreProvider).isPlaying;

  int get badge => me == null ? 0 : SuggestionRules.badge(state.all, me!);

  int accepted(String player) => SuggestionRules.accepted(state.all, player);

  /// The other Arena players, for the friend picker.
  List<ArenaPlayer> get friendsToSuggest {
    final arena = _arena;
    if (arena == null) return const [];
    return arena.players.values.where((p) => p.id != arena.me).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  String name(L10n l10n, String id) => id == me ? l10n.socialYou : _arena?.player(id)?.name ?? l10n.socialUnknownPlayer;

  /// Loads both lists (at most once a minute unless forced) and marks pending suggestions to me as added when the
  /// manga is already in the library.
  Future<void> load({bool force = false}) async {
    final service = _service;
    final me = this.me;
    if (service == null || !isAvailable || me == null || state.loading) return;
    if (_loadedFor != me) state = const SuggestionsState();
    final now = DateTime.now();
    if (!force && state.loaded && now.difference(_lastLoad) <= const Duration(minutes: 1)) return;
    state = state.copyWith(loading: true);
    try {
      var fetched = await service.suggestions();
      final mangas = ref.read(mangaRepositoryProvider);
      final titles = {for (final m in mangas.library()) SuggestionRules.titleKey(m.manga.title)};
      final added = SuggestionRules.alreadyAdded(fetched, me,
          libraryTitles: titles, inLibrary: (source, url) => mangas.byUrl(url, source)?.favorite ?? false);
      if (added.isNotEmpty) {
        await service.markSuggestionsAdded(added);
        fetched = SuggestionRules.answering(fetched, added.toSet(), SuggestionStatus.added, now);
      }
      _loadedFor = me;
      _lastLoad = now;
      state = SuggestionsState(all: fetched, loaded: true, toast: state.toast);
    } on Object catch (error) {
      state = state.copyWith(loading: false, errorMessage: _message(error));
    }
  }

  /// Sends the manga to the chosen friends; shows a toast either way.
  Future<bool> send(SuggestionDraft draft, List<String> friendIds, String note) async {
    final service = _service;
    final me = this.me;
    if (service == null || me == null) return false;
    final local = draft.localCoverUrl;
    if (local != null) {
      final published = await ref
          .read(coverPublisherProvider)
          .publish([CoverCandidate(key: draft.seriesKey, localUrl: local, headers: draft.coverHeaders)], service);
      draft.coverUrl = published[draft.seriesKey] ?? draft.coverUrl;
    }
    final rows = draft.rows(from: me, to: friendIds, note: note);
    if (rows.isEmpty) return false;
    try {
      final saved = await service.sendSuggestions(rows);
      final ids = {for (final s in saved) s.id};
      state = state.copyWith(
        all: [...saved, ...state.all.where((s) => !ids.contains(s.id))],
        toast: SuggestionRules.sentMessage(currentL10n(), [for (final r in rows) name(currentL10n(), r['to_user']! as String)]),
      );
      return true;
    } on Object catch (error) {
      state = state.copyWith(toast: currentL10n().socialSuggestFailed(_message(error)));
      return false;
    }
  }

  Future<void> answer(Suggestion suggestion, SuggestionStatus status) async {
    final service = _service;
    if (service == null) return;
    try {
      await service.answerSuggestion(suggestion.id, status);
      state = state.copyWith(all: SuggestionRules.answering(state.all, {suggestion.id}, status, DateTime.now()));
    } on Object catch (error) {
      state = state.copyWith(toast: _message(error));
    }
  }

  Future<void> withdraw(Suggestion suggestion) async {
    final service = _service;
    if (service == null) return;
    try {
      await service.withdrawSuggestion(suggestion.id);
      state = state.copyWith(all: [for (final s in state.all) if (s.id != suggestion.id) s], toast: currentL10n().socialSuggestionWithdrawn);
    } on Object catch (error) {
      state = state.copyWith(toast: _message(error));
    }
  }

  /// The manga's details when its source is installed here (source ids are the same as on Mihon), else a search.
  SuggestionDestination destination(Suggestion suggestion) {
    final source = suggestion.source;
    if (source == null || source == localSourceId || ref.read(sourceByIdProvider(source)) == null) {
      return SuggestionSearch(suggestion.title);
    }
    return SuggestionDetails(source, _sourceManga(suggestion));
  }

  SourceManga _sourceManga(Suggestion s) =>
      SourceManga(url: s.mangaUrl, title: s.title, thumbnailUrl: s.coverUrl, genres: s.genres);

  /// Adds the manga to the library (default category, as browsing does) and answers "added"; without the source,
  /// returns the search to open instead.
  Future<SuggestionDestination?> addToLibrary(Suggestion suggestion) async {
    final destination = this.destination(suggestion);
    if (destination is! SuggestionDetails) return destination;
    final mangas = ref.read(mangaRepositoryProvider);
    try {
      final record = mangas.networkToLocal(destination.manga, destination.sourceId);
      final id = record.id;
      if (id == null) return destination;
      if (!record.favorite) mangas.setFavorite(id, true);
    } on Object catch (error) {
      state = state.copyWith(toast: _message(error));
      return null;
    }
    await answer(suggestion, SuggestionStatus.added);
    state = state.copyWith(toast: currentL10n().socialSuggestionAddedToLibrary(suggestion.title));
    return null;
  }

  void showToast(String text) => state = state.copyWith(toast: text);
  void clearToast() => state = state.copyWith(clearToast: true);
}
