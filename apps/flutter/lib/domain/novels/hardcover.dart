/// Hardcover's GraphQL API (`https://api.hardcover.app/v1/graphql`) for books (tracker 7702), as desktop's
/// `yorin-track` crate and the iOS `Hardcover` do. The login is a personal API token the user pastes in
/// Settings > Tracking; the api writes what differs from Hardcover's own row (read before write): the status (it
/// starts or finishes a read there, so it is never sent twice), the rating, and the pages of the read in progress.
///
/// Units: `remoteId` is the book id and `libraryId` the user's `user_books` id. The stored status is the shared one
/// (1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read); [Hardcover.statusForStored] and
/// [Hardcover.storedStatusFor] map it onto Hardcover's `status_id`. The score is 0-10 here and 0-5 (halves) there.
/// Progress is chapters read; Hardcover keeps pages (`user_book_reads.progress_pages`), so with the chapter total and
/// the edition's page count the two convert through a fraction. A book with no page count or no chapter total keeps
/// status and rating only.
///
/// Rate limits (free plan: 60 a minute, burst 10, 5000 a day) count top-level fields, so every request has one.
library;

import 'dart:convert';
import 'dart:typed_data';
import '../../l10n/l10n.dart';

abstract final class Hardcover {
  static const api = 'https://api.hardcover.app/v1/graphql';

  /// Where the user makes a token, with the scopes the app needs ticked.
  static const tokenUrl = 'https://hardcover.app/account/api/keys/new?scope=read:me+read:library+write:library+read:catalog';
  static const name = 'Hardcover';
  static const userAgent = 'Yorin (https://yorin.app)';
  static const perPage = 100;
  static const listCap = 1000;

  /// Hardcover `status_id`s.
  static const wantToRead = 1;
  static const currentlyReading = 2;
  static const read = 3;
  static const paused = 4;
  static const didNotFinish = 5;
  static const ignored = 6;

  /// The stored status (reading 1, completed 2, on hold 3, dropped 4, plan to read 5) onto Hardcover's.
  static int statusForStored(int stored) => switch (stored) {
        5 => wantToRead,
        2 => read,
        3 => paused,
        4 => didNotFinish,
        _ => currentlyReading,
      };

  /// Hardcover's status onto the stored one (Ignored counts as dropped).
  static int storedStatusFor(int status) => switch (status) {
        wantToRead => 5,
        read => 2,
        paused => 3,
        didNotFinish || ignored => 4,
        _ => 1,
      };

  /// The token as pasted: Hardcover shows it with a `Bearer ` prefix; quotes and spaces get trimmed too.
  static String cleanToken(String raw) {
    var text = raw.trim();
    var start = 0;
    var end = text.length;
    while (start < end && (text[start] == '"' || text[start] == "'")) {
      start++;
    }
    while (end > start && (text[end - 1] == '"' || text[end - 1] == "'")) {
      end--;
    }
    text = text.substring(start, end).trim();
    for (final prefix in const ['Bearer ', 'bearer ']) {
      if (text.startsWith(prefix)) text = text.substring(prefix.length);
    }
    return text.trim();
  }

  static String bookUrl({String? slug, required int id}) =>
      slug == null || slug.isEmpty ? 'https://hardcover.app/id/book/$id' : 'https://hardcover.app/books/$slug';

  /// Chapters for a page: the fraction of the book, over [total] chapters.
  static int chaptersForPagesRead(int pagesRead, {required int pages, required int total}) {
    if (pages <= 0 || total <= 0) return 0;
    final clamped = pagesRead < 0 ? 0 : (pagesRead > pages ? pages : pagesRead);
    return (clamped / pages * total).round();
  }

  /// Pages for a chapter count: the same fraction the other way, never past the last page.
  static int pagesForChapters(double chapters, {required int total, required int pages}) {
    if (pages <= 0 || total <= 0) return 0;
    final clamped = chapters < 0 ? 0.0 : (chapters > total ? total.toDouble() : chapters);
    return (clamped / total * pages).round();
  }

  /// The rating a 0-10 score makes: 0-5 in half steps, null to clear it.
  static double? ratingForScore(double score) {
    final clamped = score < 0 ? 0.0 : (score > 10 ? 10.0 : score);
    final value = (clamped * 10).round() / 20;
    return value > 0 ? value : null;
  }

  // MARK: Documents

  static const _userBook = 'id status_id rating updated_at book { id slug title pages image { url } } '
      'edition { pages } user_book_reads(where: {finished_at: {_is_null: true}}, order_by: {id: desc}, limit: 1) '
      '{ id started_at progress_pages }';

  static const me = 'query { me { id username } }';
  static const search = 'query (\$q: String!) { search(query: \$q, query_type: "Book", per_page: 20, page: 1) '
      '{ results } }';
  static const find = 'query (\$book: Int!, \$user: Int!) { user_books(where: {book_id: {_eq: \$book}, '
      'user_id: {_eq: \$user}}, limit: 1) { $_userBook } }';
  static const fetch = 'query (\$id: Int!) { user_books_by_pk(id: \$id) { $_userBook } }';
  static const insert = 'mutation (\$object: UserBookCreateInput!) { insert_user_book(object: \$object) '
      '{ error id user_book { $_userBook } } }';
  static const update = 'mutation (\$id: Int!, \$object: UserBookUpdateInput!) { update_user_book(id: \$id, '
      'object: \$object) { error user_book { $_userBook } } }';
  static const updateRead = 'mutation (\$id: Int!, \$object: DatesReadInput!) { update_user_book_read(id: \$id, '
      'object: \$object) { error user_book_read { id progress_pages } } }';
  static const delete = 'mutation (\$id: Int!) { delete_user_book(id: \$id) { id } }';

  /// The user's shelves except Ignored, [perPage] a page.
  static const list = 'query (\$user: Int!, \$limit: Int!, \$offset: Int!) { user_books(where: '
      '{user_id: {_eq: \$user}, status_id: {_in: [1, 2, 3, 4, 5]}}, order_by: {id: asc}, limit: \$limit, '
      'offset: \$offset) { $_userBook } }';

  // MARK: Answers

  /// What a response tells: 401 and an `invalid-jwt` error are a bad or expired token; otherwise the `data` object,
  /// as JSON bytes. Nothing about the token or the body is kept in a message.
  static Uint8List judge(int status, Uint8List body) {
    if (status == 401) throw const HardcoverError.unauthorized();
    if (status == 403) {
      throw const HardcoverError.api(
        '$name refused this token. Make a new token with library access at hardcover.app/account/api.',
      );
    }
    if (status == 429) throw const HardcoverError.rateLimited();
    if (status >= 500 && status <= 599) throw HardcoverError.network('$name: HTTP $status');
    if (!(status >= 200 && status <= 299)) throw HardcoverError.api(currentL10n().coreTrackerRefusedRequest(name, status));
    Object? root;
    try {
      root = jsonDecode(utf8.decode(body));
    } catch (_) {
      root = null;
    }
    if (root is! Map<String, dynamic>) throw HardcoverError.api(currentL10n().coreTrackerUnexpectedAnswer(name));
    final errors = root['errors'];
    if (errors is List && errors.isNotEmpty && errors.first is Map<String, dynamic>) {
      final first = errors.first as Map<String, dynamic>;
      final ext = first['extensions'];
      final code = ext is Map<String, dynamic> ? ext['code'] : null;
      final message = first['message'] is String ? first['message'] as String : currentL10n().coreTrackerReturnedError('Hardcover');
      if (code == 'invalid-jwt' || message.contains('JWT')) throw const HardcoverError.unauthorized();
      throw HardcoverError.api('$name: $message');
    }
    final data = root['data'] is Map<String, dynamic> ? root['data'] : <String, dynamic>{};
    return Uint8List.fromList(utf8.encode(jsonEncode(data)));
  }
}

enum HardcoverErrorKind { unauthorized, rateLimited, network, api }

class HardcoverError implements Exception {
  const HardcoverError.unauthorized() : this._(HardcoverErrorKind.unauthorized, '');
  const HardcoverError.rateLimited() : this._(HardcoverErrorKind.rateLimited, '');
  const HardcoverError.network(String message) : this._(HardcoverErrorKind.network, message);
  const HardcoverError.api(String message) : this._(HardcoverErrorKind.api, message);
  const HardcoverError._(this.kind, this._message);

  final HardcoverErrorKind kind;
  final String _message;

  String get message => switch (kind) {
        HardcoverErrorKind.unauthorized => currentL10n().coreHardcoverUnauthorized,
        HardcoverErrorKind.rateLimited => currentL10n().coreTrackerRateLimited('Hardcover'),
        _ => _message,
      };

  @override
  bool operator ==(Object other) => other is HardcoverError && other.kind == kind && other._message == _message;

  @override
  int get hashCode => Object.hash(kind, _message);

  @override
  String toString() => message;
}

/// What the api needs of the login.
abstract interface class HardcoverSession {
  String? get token;
  int? get userId;
  void save({required String token, required int userId, required String username});
}

/// Sends one GraphQL document with the token (variables as JSON text) and answers its `data` as JSON bytes.
typedef HardcoverTransport = Future<Uint8List> Function(String token, String query, String variables);

/// The user's `user_books` row for a book as an entry.
class HardcoverEntry {
  const HardcoverEntry({
    required this.remoteId,
    required this.libraryId,
    required this.title,
    required this.status,
    required this.progress,
    required this.total,
    required this.score,
    required this.startDate,
    required this.updatedAt,
    required this.url,
    this.cover,
  });

  final int remoteId;
  final int libraryId;
  final String title;

  /// The stored status (1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read).
  final int status;
  final int progress;
  final int total;

  /// 0-10.
  final double score;
  final int startDate;
  final int updatedAt;
  final String url;
  final String? cover;

  @override
  bool operator ==(Object other) =>
      other is HardcoverEntry &&
      other.remoteId == remoteId &&
      other.libraryId == libraryId &&
      other.title == title &&
      other.status == status &&
      other.progress == progress &&
      other.total == total &&
      other.score == score &&
      other.startDate == startDate &&
      other.updatedAt == updatedAt &&
      other.url == url &&
      other.cover == cover;

  @override
  int get hashCode => Object.hash(remoteId, libraryId, title, status, progress, total, score, startDate, updatedAt, url, cover);
}

/// A book of Hardcover's search.
class HardcoverHit {
  const HardcoverHit({required this.remoteId, required this.title, this.cover, this.summary, this.year, required this.url});
  final int remoteId;
  final String title;
  final String? cover;
  final String? summary;
  final int? year;
  final String url;

  @override
  bool operator ==(Object other) =>
      other is HardcoverHit &&
      other.remoteId == remoteId &&
      other.title == title &&
      other.cover == cover &&
      other.summary == summary &&
      other.year == year &&
      other.url == url;

  @override
  int get hashCode => Object.hash(remoteId, title, cover, summary, year, url);
}

/// A novel track as the api sees it.
class HardcoverTrack {
  const HardcoverTrack({
    required this.remoteId,
    this.libraryId,
    required this.status,
    required this.progress,
    required this.total,
    required this.score,
  });
  final int remoteId;
  final int? libraryId;
  final int status;
  final double progress;
  final int total;
  final double score;
}

/// A decoded JSON object.
typedef HardcoverJson = Map<String, dynamic>;

class HardcoverApi {
  HardcoverApi({required this.session, required this.transport});

  final HardcoverSession session;
  final HardcoverTransport transport;

  bool get isLoggedIn => session.token != null;

  static Object? _sorted(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _sorted(value[k])};
    }
    if (value is List) return [for (final v in value) _sorted(v)];
    return value;
  }

  static String _encode(HardcoverJson variables) => jsonEncode(_sorted(variables));

  static HardcoverJson _object(Uint8List data) {
    try {
      final v = jsonDecode(utf8.decode(data));
      return v is HardcoverJson ? v : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<HardcoverJson> _run(String query, [HardcoverJson variables = const {}]) async {
    final token = session.token;
    if (token == null) throw const HardcoverError.unauthorized();
    return _object(await transport(token, query, _encode(variables)));
  }

  int _userId() {
    final id = session.userId;
    if (id == null) throw const HardcoverError.unauthorized();
    return id;
  }

  /// Checks a pasted token with `me` and keeps the user's id and name.
  Future<void> login(String raw) async {
    final token = Hardcover.cleanToken(raw);
    if (token.isEmpty) throw HardcoverError.api(currentL10n().coreTrackerHardcoverPasteToken);
    final HardcoverJson data;
    try {
      data = _object(await transport(token, Hardcover.me, '{}'));
    } on HardcoverError catch (e) {
      if (e.kind == HardcoverErrorKind.unauthorized) {
        throw HardcoverError.api(currentL10n().coreTrackerHardcoverTokenRefused);
      }
      rethrow;
    }
    // `me` is a list on the schema; older docs show one object.
    final raw0 = data['me'];
    final HardcoverJson? me = raw0 is List && raw0.isNotEmpty && raw0.first is HardcoverJson ? raw0.first as HardcoverJson : (raw0 is HardcoverJson ? raw0 : null);
    final id = me == null ? null : HardcoverRows.integer(me['id']);
    if (id == null || id <= 0) {
      throw HardcoverError.api(currentL10n().coreTrackerHardcoverNoUser);
    }
    session.save(token: token, userId: id, username: me!['username'] is String ? me['username'] as String : '');
  }

  // MARK: Search

  Future<List<HardcoverHit>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final data = await _run(Hardcover.search, {'q': text});
    return parseSearch(data);
  }

  static List<HardcoverHit> parseSearch(HardcoverJson data) {
    final search = data['search'];
    final s = search is HardcoverJson ? search : null;
    final error = s?['error'];
    if (error is String && error.isNotEmpty) throw HardcoverError.api('${Hardcover.name}: $error');
    Object? results = s?['results'];
    if (results is String) {
      try {
        results = jsonDecode(results);
      } catch (_) {
        results = null;
      }
    }
    final hits = results is HardcoverJson && results['hits'] is List ? results['hits'] as List : const [];
    final out = <HardcoverHit>[];
    for (final h in hits) {
      final doc = h is HardcoverJson ? h['document'] : null;
      if (doc is HardcoverJson) {
        final hit = hitFromDocument(doc);
        if (hit != null) out.add(hit);
      }
    }
    return out;
  }

  /// A Typesense search document (`results.hits[].document`) as a card.
  static HardcoverHit? hitFromDocument(HardcoverJson doc) {
    final id = HardcoverRows.integer(doc['id']);
    final title = doc['title'];
    if (id == null || id <= 0 || title is! String || title.isEmpty) return null;
    final description = doc['description'];
    final year = HardcoverRows.integer(doc['release_year']);
    return HardcoverHit(
      remoteId: id,
      title: title,
      cover: HardcoverRows.cover(doc['image']),
      summary: description is String && description.isNotEmpty ? description : null,
      year: year,
      url: Hardcover.bookUrl(slug: doc['slug'] as String?, id: id),
    );
  }

  // MARK: Rows

  Future<HardcoverJson?> _find(int book) async {
    final data = await _run(Hardcover.find, {'book': book, 'user': _userId()});
    final list = data['user_books'];
    return list is List && list.isNotEmpty && list.first is HardcoverJson ? list.first as HardcoverJson : null;
  }

  Future<HardcoverJson?> _fetch(int libraryId) async {
    final row = (await _run(Hardcover.fetch, {'id': libraryId}))['user_books_by_pk'];
    return row is HardcoverJson ? row : null;
  }

  Future<HardcoverJson?> _rowOf(HardcoverTrack track) async {
    final id = track.libraryId;
    if (id != null && id > 0) {
      final row = await _fetch(id);
      if (row != null) return row;
    }
    return _find(track.remoteId);
  }

  /// The user's entry for a book, null when it is not on their shelves. [total] is the novel's chapter count.
  Future<HardcoverEntry?> entry(int remoteId, {required int total}) async {
    final row = await _find(remoteId);
    return row == null ? null : HardcoverRows.entry(row, total: total);
  }

  /// Adds the book as Want to read and answers the new row's id.
  Future<int> _add(int book) async {
    final data = await _run(Hardcover.insert, {
      'object': {'book_id': book, 'status_id': Hardcover.wantToRead},
    });
    final result = data['insert_user_book'];
    _checkMutation(result);
    final id = result is HardcoverJson ? HardcoverRows.integer(result['id']) : null;
    if (id == null) throw HardcoverError.api(currentL10n().coreTrackerHardcoverNotAdded);
    return id;
  }

  static void _checkMutation(Object? result) {
    final error = result is HardcoverJson ? result['error'] : null;
    if (error is String && error.isNotEmpty) throw HardcoverError.api('${Hardcover.name}: $error');
  }

  /// Writes what differs from Hardcover's own row; answers the row's id and when it was written.
  Future<({int libraryId, int updatedAt})> save(HardcoverTrack track) async {
    var row = await _rowOf(track);
    if (row == null) {
      // Not on the user's shelves (or removed on the site): add it, then send the rest.
      final id = await _add(track.remoteId);
      row = await _fetch(id);
      if (row == null) throw HardcoverError.api(currentL10n().coreTrackerHardcoverNotAdded);
    }
    final id = HardcoverRows.integer(row['id']);
    if (id == null) throw HardcoverError.api(currentL10n().coreTrackerHardcoverUnexpected);
    final wantStatus = Hardcover.statusForStored(track.status);
    final changes = <String, Object?>{};
    if (HardcoverRows.integer(row['status_id']) != wantStatus) changes['status_id'] = wantStatus;
    final wantRating = Hardcover.ratingForScore(track.score);
    final haveRating = row['rating'] is num ? (row['rating'] as num).toDouble() : 0.0;
    if (((wantRating ?? 0) - haveRating).abs() > 0.01) changes['rating'] = wantRating;
    var read = HardcoverRows.currentRead(row);
    if (changes.isNotEmpty) {
      final data = await _run(Hardcover.update, {'id': id, 'object': changes});
      final result = data['update_user_book'];
      _checkMutation(result);
      // The server may have started a read by now.
      final book = result is HardcoverJson ? result['user_book'] : null;
      read = (book is HardcoverJson ? HardcoverRows.currentRead(book) : null) ?? read;
    }
    if (wantStatus == Hardcover.currentlyReading && track.total > 0 && track.progress > 0) {
      final target = Hardcover.pagesForChapters(track.progress, total: track.total, pages: HardcoverRows.pages(row));
      final have = read == null ? null : HardcoverRows.integer(read['progress_pages']);
      final readId = read == null ? null : HardcoverRows.integer(read['id']);
      if (readId != null && target > 0 && have != target) {
        final data = await _run(Hardcover.updateRead, {
          'id': readId,
          'object': {'progress_pages': target},
        });
        _checkMutation(data['update_user_book_read']);
      }
    }
    return (libraryId: id, updatedAt: DateTime.now().millisecondsSinceEpoch);
  }

  /// Takes the book off the user's shelves; a book already gone is fine.
  Future<void> delete(HardcoverTrack track) async {
    final id = track.libraryId;
    if (id == null || id <= 0) return;
    await _run(Hardcover.delete, {'id': id});
  }

  /// The user's shelves except Ignored, [Hardcover.perPage] a page, up to [Hardcover.listCap]. Chapter totals are
  /// unknown here: progress reads 0 until the book is linked to a novel.
  Future<List<HardcoverEntry>> list() async {
    final user = _userId();
    final out = <HardcoverEntry>[];
    for (var page = 0; page < Hardcover.listCap ~/ Hardcover.perPage; page++) {
      final data = await _run(Hardcover.list, {'user': user, 'limit': Hardcover.perPage, 'offset': page * Hardcover.perPage});
      final raw = data['user_books'];
      final rows = raw is List ? [for (final r in raw) if (r is HardcoverJson) r] : <HardcoverJson>[];
      for (final r in rows) {
        final e = HardcoverRows.entry(r, total: 0);
        if (e != null) out.add(e);
      }
      if (rows.length < Hardcover.perPage) break;
    }
    return out;
  }
}

/// Reading the answers.
abstract final class HardcoverRows {
  static int? integer(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String? cover(Object? image) {
    final url = image is HardcoverJson && image['url'] is String ? image['url'] as String : (image is String ? image : null);
    return url != null && url.startsWith('http') ? url : null;
  }

  static HardcoverJson? currentRead(HardcoverJson row) {
    final reads = row['user_book_reads'];
    return reads is List && reads.isNotEmpty && reads.first is HardcoverJson ? reads.first as HardcoverJson : null;
  }

  /// The pages of the edition the user reads, else the book's.
  static int pages(HardcoverJson row) {
    final edition = row['edition'];
    final a = edition is HardcoverJson ? integer(edition['pages']) : null;
    if (a != null && a > 0) return a;
    final book = row['book'];
    final b = book is HardcoverJson ? integer(book['pages']) : null;
    if (b != null && b > 0) return b;
    return 0;
  }

  static int _dateMillis(String? date) {
    if (date == null) return 0;
    final day = date.length > 10 ? date.substring(0, 10) : date;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(day);
    if (m == null) return 0;
    // Local midnight, as the iOS formatter reads it.
    return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)).millisecondsSinceEpoch;
  }

  static int _instantMillis(String? value) {
    if (value == null) return 0;
    // "2026-11-02T10:20:30.000000+00:00": the fraction goes.
    final cleaned = value.replaceAll(RegExp(r'\.\d+'), '');
    return DateTime.tryParse(cleaned)?.millisecondsSinceEpoch ?? 0;
  }

  /// A `user_books` row as the user's entry; [total] is the novel's chapter count (0 when unknown).
  static HardcoverEntry? entry(HardcoverJson row, {required int total}) {
    final libraryId = integer(row['id']);
    final hc = integer(row['status_id']);
    final book = row['book'];
    if (libraryId == null || hc == null || book is! HardcoverJson) return null;
    final remoteId = integer(book['id']);
    if (remoteId == null) return null;
    final read = currentRead(row);
    final int progress;
    if (hc == Hardcover.read && total > 0) {
      progress = total;
    } else if (hc == Hardcover.wantToRead) {
      progress = 0;
    } else {
      final pagesRead = read == null ? null : integer(read['progress_pages']);
      progress = pagesRead == null ? 0 : Hardcover.chaptersForPagesRead(pagesRead, pages: pages(row), total: total);
    }
    return HardcoverEntry(
      remoteId: remoteId,
      libraryId: libraryId,
      title: book['title'] is String ? book['title'] as String : '',
      status: Hardcover.storedStatusFor(hc),
      progress: progress,
      total: total,
      score: (row['rating'] is num ? (row['rating'] as num).toDouble() : 0.0) * 2,
      startDate: _dateMillis(read?['started_at'] as String?),
      updatedAt: _instantMillis(row['updated_at'] as String?),
      url: Hardcover.bookUrl(slug: book['slug'] as String?, id: remoteId),
      cover: cover(book['image']),
    );
  }
}
