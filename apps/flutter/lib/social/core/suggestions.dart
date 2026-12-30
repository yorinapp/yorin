/// Suggestions: "you should read this" from one Arena player to another (iOS `SuggestionModels.swift`). Text comes
/// from [L10n], passed in.
library;

import '../../l10n/app_localizations.dart';
import 'friends_json.dart';
import 'read_upload.dart';

enum SuggestionStatus {
  pending,
  added,
  dismissed,

  /// The recipient read it; the sender sees it.
  read;

  String label(L10n l10n) => switch (this) {
        pending => l10n.socialSuggestionPending,
        added => l10n.socialSuggestionAdded,
        dismissed => l10n.socialSuggestionDismissed,
        read => l10n.socialSuggestionRead,
      };

  /// The friend took it up: added it or read it.
  bool get accepted => this == added || this == read;

  static SuggestionStatus parse(String? raw) => values.where((s) => s.name == raw).firstOrNull ?? pending;
}

/// A row of `suggestions`.
class Suggestion {
  const Suggestion({
    required this.id,
    required this.fromUser,
    required this.toUser,
    required this.sourceId,
    this.sourceName,
    required this.mangaUrl,
    required this.title,
    this.coverUrl,
    this.genres = const [],
    this.note,
    this.status = SuggestionStatus.pending,
    required this.createdAt,
    this.respondedAt,
  });

  final String id;
  final String fromUser;
  final String toUser;

  /// The 64-bit source id in decimal (JSON numbers lose precision).
  final String sourceId;
  final String? sourceName;
  final String mangaUrl;
  final String title;
  final String? coverUrl;
  final List<String> genres;
  final String? note;
  final SuggestionStatus status;
  final DateTime createdAt;
  final DateTime? respondedAt;

  static Suggestion? fromJson(Json json) {
    final id = J.string(json['id']) ?? J.integer(json['id'])?.toString();
    final from = J.string(json['from_user']);
    final to = J.string(json['to_user']);
    final rawSource = json['source_id'];
    final source = rawSource is String ? rawSource : (rawSource is num ? rawSource.toInt().toString() : null);
    final url = J.string(json['manga_url']);
    final created = J.date(json['created_at']);
    if (id == null || from == null || to == null || source == null || url == null || created == null) return null;
    return Suggestion(
      id: id,
      fromUser: from,
      toUser: to,
      sourceId: source,
      sourceName: J.string(json['source_name']),
      mangaUrl: url,
      title: J.string(json['title']) ?? '',
      coverUrl: J.string(json['cover_url']),
      genres: J.strings(json['genres']),
      note: J.string(json['note']),
      status: SuggestionStatus.parse(J.string(json['status'])),
      createdAt: created,
      respondedAt: J.date(json['responded_at']),
    );
  }

  Suggestion answered(SuggestionStatus next, DateTime at) => Suggestion(
        id: id,
        fromUser: fromUser,
        toUser: toUser,
        sourceId: sourceId,
        sourceName: sourceName,
        mangaUrl: mangaUrl,
        title: title,
        coverUrl: coverUrl,
        genres: genres,
        note: note,
        status: next,
        createdAt: createdAt,
        respondedAt: next == SuggestionStatus.pending ? null : at,
      );

  /// The source id as the app keys sources, or null if it isn't a number.
  int? get source => int.tryParse(sourceId);

  String? get seriesKey => source == null ? null : FriendsHash.seriesKey(sourceId: source!, mangaUrl: mangaUrl);

  bool matches(int source, String url) => this.source == source && mangaUrl == url;
}

/// A manga to suggest, taken from its details page.
class SuggestionDraft {
  SuggestionDraft({
    required this.sourceId,
    String? sourceName,
    required this.mangaUrl,
    required this.title,
    String? coverUrl,
    String? genre,
    this.localCoverUrl,
    this.coverHeaders = const {},
  })  : sourceName = (sourceName?.trim().isEmpty ?? true) ? null : sourceName!.trim(),
        coverUrl = ReadUploadBuilder.cover(coverUrl),
        genres = ReadUploadBuilder.genres(genre);

  static const maxNote = 200;

  final int sourceId;
  final String? sourceName;
  final String mangaUrl;
  final String title;
  String? coverUrl;
  final List<String> genres;

  /// The cover this app shows and its request headers, for the shared thumbnail; never sent.
  final String? localCoverUrl;
  final Map<String, String> coverHeaders;

  String get id => '$sourceId|$mangaUrl';

  String get seriesKey => FriendsHash.seriesKey(sourceId: sourceId, mangaUrl: mangaUrl);

  /// Trimmed, at most 200 characters, null when empty.
  static String? normalizedNote(String note) {
    final trimmed = note.trim();
    if (trimmed.isEmpty) return null;
    final runes = trimmed.runes.toList();
    return runes.length <= maxNote ? trimmed : String.fromCharCodes(runes.take(maxNote));
  }

  /// One upload row per friend; every key present (PostgREST bulk upserts need the same keys in each row).
  List<Json> rows({required String from, required List<String> to, required String note}) {
    final normalized = normalizedNote(note);
    return [
      for (final friend in to)
        if (friend != from)
          {
            'from_user': from,
            'to_user': friend,
            'source_id': '$sourceId',
            'source_name': sourceName,
            'manga_url': mangaUrl,
            'title': title,
            'cover_url': coverUrl,
            'genres': genres,
            'note': normalized,
          },
    ];
  }
}

class SuggestionEvent {
  const SuggestionEvent({required this.id, required this.emoji, required this.text, required this.date});
  final String id;
  final String emoji;
  final String text;
  final DateTime date;
}

/// The rules every app shares: lists, badge, automatic "added", stats and activity lines.
abstract final class SuggestionRules {
  static int _newest(Suggestion a, Suggestion b) => b.createdAt.compareTo(a.createdAt);

  /// Suggestions to me: pending first, then newest first.
  static List<Suggestion> forMe(List<Suggestion> all, String me) => all.where((s) => s.toUser == me).toList()
    ..sort((a, b) {
      final left = a.status == SuggestionStatus.pending;
      final right = b.status == SuggestionStatus.pending;
      return left != right ? (left ? -1 : 1) : _newest(a, b);
    });

  static List<Suggestion> sent(List<Suggestion> all, String me) => all.where((s) => s.fromUser == me).toList()..sort(_newest);

  static int badge(List<Suggestion> all, String me) =>
      all.where((s) => s.toUser == me && s.status == SuggestionStatus.pending).length;

  /// Pending suggestions to me already in the library: same source and URL, or a favourite with the same title.
  static List<String> alreadyAdded(List<Suggestion> all, String me,
      {Set<String> libraryTitles = const {}, required bool Function(int source, String url) inLibrary}) {
    return [
      for (final s in all)
        if (s.toUser == me && s.status == SuggestionStatus.pending)
          if ((s.source != null && inLibrary(s.source!, s.mangaUrl)) ||
              (titleKey(s.title).isNotEmpty && libraryTitles.contains(titleKey(s.title))))
            s.id,
    ];
  }

  /// Lowercased letters and digits only.
  static String titleKey(String title) =>
      title.toLowerCase().runes.where((r) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(String.fromCharCode(r))).map(String.fromCharCode).join();

  static int accepted(List<Suggestion> all, String player) => all.where((s) => s.fromUser == player && s.status.accepted).length;

  /// The Arena's "From `name`" rows: incoming suggestions still open, pending first, then newest first.
  static List<Suggestion> open(List<Suggestion> all, String me, {int limit = 3}) => forMe(all, me)
      .where((s) => s.status == SuggestionStatus.pending || s.status == SuggestionStatus.added)
      .take(limit)
      .toList();

  static List<Suggestion> answering(List<Suggestion> all, Set<String> ids, SuggestionStatus status, DateTime now) =>
      [for (final s in all) ids.contains(s.id) ? s.answered(status, now) : s];

  /// The latest events: suggestions made (either way) and answers to mine.
  static List<SuggestionEvent> events(L10n l10n, List<Suggestion> all, String me, String Function(String id) name, {int limit = 3}) {
    final events = <SuggestionEvent>[];
    for (final s in all) {
      if (s.fromUser == me) {
        events.add(SuggestionEvent(id: '${s.id}-sent', emoji: '📬', text: l10n.socialSuggestionEventSent(s.title, name(s.toUser)), date: s.createdAt));
        final responded = s.respondedAt;
        if (s.status.accepted && responded != null) {
          final read = s.status == SuggestionStatus.read;
          events.add(SuggestionEvent(
            id: '${s.id}${read ? '-read' : '-added'}',
            emoji: read ? '📖' : '✅',
            text: read ? l10n.socialSuggestionEventRead(name(s.toUser), s.title) : l10n.socialSuggestionEventAdded(name(s.toUser), s.title),
            date: responded,
          ));
        }
      } else if (s.toUser == me) {
        events.add(SuggestionEvent(id: '${s.id}-received', emoji: '📬', text: l10n.socialSuggestionEventReceived(name(s.fromUser), s.title), date: s.createdAt));
      }
    }
    events.sort((a, b) => b.date.compareTo(a.date));
    return events.take(limit).toList();
  }

  static String sentMessage(L10n l10n, List<String> names) =>
      names.length == 1 ? l10n.socialSuggestionSentToOne(names[0]) : l10n.socialSuggestionSentToMany(names.length);
}
