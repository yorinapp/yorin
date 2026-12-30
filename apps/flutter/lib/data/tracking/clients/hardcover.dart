/// Hardcover's GraphQL API (`https://api.hardcover.app/v1/graphql`) for books (tracker 7702), ported from iOS
/// `NovelCore/Hardcover.swift`. The login is a personal API token the user pastes in Settings, Tracking; the client
/// writes what differs from Hardcover's own row (read before write): the status (it starts or finishes a read there,
/// so it is never sent twice), the rating, and the pages of the read in progress.
///
/// Units: `remote_id` is the book id and `library_id` the user's `user_books` id. The stored status is the shared one
/// (1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read). The score is 0 to 10 here and 0 to 5 (halves) there.
/// Progress is chapters read; Hardcover keeps pages, so with the chapter total and the edition's page count the two
/// convert through a fraction. A book with no page count or no chapter total keeps status and rating only.
library;

import 'dart:convert';

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

abstract final class Hardcover {
  static const api = 'https://api.hardcover.app/v1/graphql';
  static const tokenUrl = 'https://hardcover.app/account/api/keys/new?scope=read:me+read:library+write:library+read:catalog';
  static const userAgent = 'Yorin (https://yorin.app)';
  static const perPage = 100;
  static const listCap = 1000;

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
  static int storedStatus(int status) => switch (status) {
        wantToRead => 5,
        read => 2,
        paused => 3,
        didNotFinish || ignored => 4,
        _ => 1,
      };

  /// The token as pasted: Hardcover shows it with a `Bearer ` prefix; quotes and spaces get trimmed too.
  static String cleanToken(String raw) {
    var text = raw.trim();
    text = text.replaceAll(RegExp('^["\']+|["\']+\$'), '').trim();
    for (final prefix in const ['Bearer ', 'bearer ']) {
      if (text.startsWith(prefix)) text = text.substring(prefix.length);
    }
    return text.trim();
  }

  static String bookUrl(String? slug, int id) =>
      slug == null || slug.isEmpty ? 'https://hardcover.app/id/book/$id' : 'https://hardcover.app/books/$slug';

  /// Chapters for a page: the fraction of the book, over [total] chapters.
  static int chaptersForPages(int pagesRead, int pages, int total) {
    if (pages <= 0 || total <= 0) return 0;
    return (pagesRead.clamp(0, pages) / pages * total).round();
  }

  /// Pages for a chapter count: the same fraction the other way, never past the last page.
  static int pagesForChapters(double chapters, int total, int pages) {
    if (pages <= 0 || total <= 0) return 0;
    return (chapters.clamp(0, total.toDouble()) / total * pages).round();
  }

  /// The rating a 0 to 10 score makes: 0 to 5 in half steps, null to clear it.
  static double? ratingForScore(double score) {
    final value = (score.clamp(0, 10) * 10).round() / 20;
    return value > 0 ? value : null;
  }

  static const _userBook = 'id status_id rating updated_at book { id slug title pages image { url } } '
      'edition { pages } user_book_reads(where: {finished_at: {_is_null: true}}, order_by: {id: desc}, limit: 1) '
      '{ id started_at progress_pages }';

  static const me = 'query { me { id username } }';
  static const search = 'query (\$q: String!) { search(query: \$q, query_type: "Book", per_page: 20, page: 1) { results } }';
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
  static const list = 'query (\$user: Int!, \$limit: Int!, \$offset: Int!) { user_books(where: '
      '{user_id: {_eq: \$user}, status_id: {_in: [1, 2, 3, 4, 5]}}, order_by: {id: asc}, limit: \$limit, '
      'offset: \$offset) { $_userBook } }';
}

/// Reading the answers.
abstract final class HardcoverRows {
  static int? integer(Object? value) => toInt(value);

  static String? cover(Object? image) {
    final url = image is Map ? image['url'] : image;
    return url is String && url.startsWith('http') ? url : null;
  }

  static Map? currentRead(Map row) {
    final reads = row['user_book_reads'];
    return reads is List && reads.isNotEmpty && reads.first is Map ? reads.first as Map : null;
  }

  /// The pages of the edition the user reads, else the book's.
  static int pages(Map row) {
    final edition = integer((row['edition'] as Map?)?['pages']);
    if (edition != null && edition > 0) return edition;
    final book = integer((row['book'] as Map?)?['pages']);
    return book != null && book > 0 ? book : 0;
  }

  static Millis _dateMillis(String? date) => millisFromIsoDay(date);

  /// A `user_books` row as a record; [total] is the novel's chapter count (0 when unknown).
  static TrackRecord? entry(Map row, int ownerId, {int total = 0}) {
    final libraryId = integer(row['id']);
    final hc = integer(row['status_id']);
    final book = row['book'];
    if (libraryId == null || hc == null || book is! Map) return null;
    final remoteId = integer(book['id']);
    if (remoteId == null) return null;
    final read = currentRead(row);
    final int progress;
    if (hc == Hardcover.read && total > 0) {
      progress = total;
    } else if (hc == Hardcover.wantToRead) {
      progress = 0;
    } else {
      final pagesRead = integer(read?['progress_pages']);
      progress = pagesRead == null ? 0 : Hardcover.chaptersForPages(pagesRead, pages(row), total);
    }
    return TrackRecord(
      mangaId: ownerId,
      syncId: TrackerId.hardcover.id,
      mediaId: remoteId,
      libraryId: libraryId,
      title: '${book['title'] ?? ''}',
      lastChapterRead: progress.toDouble(),
      totalChapters: total,
      status: Hardcover.storedStatus(hc),
      score: (toDouble(row['rating']) ?? 0) * 2,
      trackingUrl: Hardcover.bookUrl(book['slug'] as String?, remoteId),
      startDate: _dateMillis(read?['started_at'] as String?),
    );
  }
}

class HardcoverClient extends TrackerClient {
  HardcoverClient(super.deps);

  @override
  TrackerId get id => TrackerId.hardcover;

  String? _token;
  int? _userId;
  String? _userName;

  @override
  Future<void> load() async {
    final token = await readValue('token');
    _token = token == null || token.isEmpty ? null : token;
    _userId = int.tryParse(await readValue('user_id') ?? '');
    _userName = await readValue('user_name');
  }

  @override
  bool get isLoggedIn => _token != null;

  @override
  String? get accountName => (_userName ?? '').isEmpty ? null : _userName;

  @override
  Future<void> logOut() async {
    _token = null;
    _userId = null;
    _userName = null;
    await writeValue('token', null);
    await writeValue('user_id', null);
    await writeValue('user_name', null);
  }

  @override
  List<LoginField> get loginFields => [LoginField('token', currentL10n().coreLoginApiToken, secret: true)];

  @override
  Future<void> logInWithFields(Map<String, String> values) async {
    final token = Hardcover.cleanToken(values['token'] ?? '');
    if (token.isEmpty) throw TrackerException.api(currentL10n().coreTrackerHardcoverPasteToken);
    Map<String, dynamic> data;
    try {
      data = await _run(Hardcover.me, {}, token: token);
    } on TrackerUnauthorized {
      throw TrackerException.api(currentL10n().coreTrackerHardcoverTokenRefused);
    }
    final raw = data['me'];
    // `me` is a list on the schema; older docs show one object.
    final me = raw is List && raw.isNotEmpty ? raw.first : raw;
    final userId = me is Map ? toInt(me['id']) : null;
    if (me is! Map || userId == null || userId <= 0) {
      throw TrackerException.api(currentL10n().coreTrackerHardcoverNoUser);
    }
    _token = token;
    _userId = userId;
    _userName = '${me['username'] ?? ''}';
    await writeValue('token', token);
    await writeValue('user_id', '$userId');
    await writeValue('user_name', _userName);
  }

  /// One GraphQL request with the token: a generic User-Agent, nothing logged.
  Future<Map<String, dynamic>> _run(String query, Map<String, Object?> variables, {String? token}) async {
    final t = token ?? _token;
    if (t == null) throw TrackerException.notLoggedIn(id);
    final response = await http.send('POST', Hardcover.api,
        step: currentL10n().coreTrackStepTalkingTo('Hardcover'),
        json: {'query': query, 'variables': variables},
        headers: {'Authorization': 'Bearer $t', 'Accept': 'application/json', 'User-Agent': Hardcover.userAgent});
    switch (response.status) {
      case 401:
        throw const TrackerUnauthorized();
      case 403:
        throw TrackerException.api(currentL10n().coreTrackerHardcoverTokenNoAccess);
      case 429:
        throw TrackerException.rateLimited(id, retryAfter: response.retryAfter);
    }
    if (response.status >= 500) throw TrackerException.api('Hardcover: HTTP ${response.status}', tracker: id);
    if (!response.ok) {
      throw TrackerException.api(currentL10n().coreTrackerRefusedRequest('Hardcover', response.status), tracker: id);
    }
    final root = response.map;
    final errors = root['errors'];
    if (errors is List && errors.isNotEmpty && errors.first is Map) {
      final first = errors.first as Map;
      final code = (first['extensions'] as Map?)?['code'];
      final message = '${first['message'] ?? currentL10n().coreTrackerReturnedError('Hardcover')}';
      if (code == 'invalid-jwt' || message.contains('JWT')) throw const TrackerUnauthorized();
      throw TrackerException.api('Hardcover: $message', tracker: id);
    }
    final data = root['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> _call(String query, Map<String, Object?> variables) async {
    try {
      return await _run(query, variables);
    } on TrackerUnauthorized {
      expire();
    }
  }

  int _user() {
    final user = _userId;
    if (user == null) throw TrackerException.notLoggedIn(id);
    return user;
  }

  // MARK: Entries

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final data = await _call(Hardcover.search, {'q': text});
    return parseSearch(data);
  }

  static List<TrackerMedia> parseSearch(Map<String, dynamic> data) {
    final search = data['search'];
    if (search is Map && search['error'] is String && (search['error'] as String).isNotEmpty) {
      throw TrackerException.api('Hardcover: ${search['error']}');
    }
    Object? results = search is Map ? search['results'] : null;
    if (results is String) {
      try {
        results = _decode(results);
      } on FormatException {
        results = null;
      }
    }
    final hits = results is Map ? results['hits'] : null;
    final out = <TrackerMedia>[];
    for (final hit in (hits is List ? hits : const [])) {
      final doc = hit is Map ? hit['document'] : null;
      if (doc is! Map) continue;
      final bookId = toInt(doc['id']);
      final title = doc['title'];
      if (bookId == null || bookId <= 0 || title is! String || title.isEmpty) continue;
      final description = doc['description'];
      out.add(TrackerMedia(
        tracker: TrackerId.hardcover,
        id: bookId,
        title: title,
        cover: HardcoverRows.cover(doc['image']),
        format: 'Book',
        summary: description is String && description.isNotEmpty ? description : null,
        url: Hardcover.bookUrl(doc['slug'] as String?, bookId),
        year: toInt(doc['release_year']),
      ));
    }
    return out;
  }

  static Object? _decode(String text) => jsonDecode(text);

  Future<Map?> _findRow(int book) async {
    final data = await _call(Hardcover.find, {'book': book, 'user': _user()});
    final rows = data['user_books'];
    return rows is List && rows.isNotEmpty && rows.first is Map ? rows.first as Map : null;
  }

  Future<Map?> _fetchRow(int libraryId) async {
    final data = await _call(Hardcover.fetch, {'id': libraryId});
    final row = data['user_books_by_pk'];
    return row is Map ? row : null;
  }

  Future<Map?> _rowOf(TrackRecord track) async {
    final libraryId = track.libraryId;
    if (libraryId != null && libraryId > 0) {
      final row = await _fetchRow(libraryId);
      if (row != null) return row;
    }
    return _findRow(track.mediaId);
  }

  static void _checkMutation(Object? result) {
    if (result is Map && result['error'] is String && (result['error'] as String).isNotEmpty) {
      throw TrackerException.api('Hardcover: ${result['error']}');
    }
  }

  Future<int> _add(int book) async {
    final data = await _call(Hardcover.insert, {'object': {'book_id': book, 'status_id': Hardcover.wantToRead}});
    final result = data['insert_user_book'];
    _checkMutation(result);
    final newId = result is Map ? toInt(result['id']) : null;
    if (newId == null) throw TrackerException.api(currentL10n().coreTrackerHardcoverNotAdded);
    return newId;
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final row = await _findRow(media.id);
    final found = row == null ? null : HardcoverRows.entry(row, ownerId);
    if (found != null) return found;
    return TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      status: 5,
      trackingUrl: media.url,
    );
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) async {
    final row = await _findRow(track.mediaId);
    return row == null ? null : HardcoverRows.entry(row, track.mangaId, total: track.totalChapters);
  }

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    var row = await _rowOf(track);
    if (row == null) {
      // Not on the user's shelves (or removed on the site): add it, then send the rest.
      final newId = await _add(track.mediaId);
      row = await _fetchRow(newId);
      if (row == null) throw TrackerException.api(currentL10n().coreTrackerHardcoverNotAdded);
    }
    final rowId = toInt(row['id']);
    if (rowId == null) throw TrackerException.api(currentL10n().coreTrackerHardcoverUnexpected);
    final want = Hardcover.statusForStored(track.status);
    final changes = <String, Object?>{};
    if (toInt(row['status_id']) != want) changes['status_id'] = want;
    final wantRating = Hardcover.ratingForScore(track.score);
    final haveRating = toDouble(row['rating']) ?? 0;
    if (((wantRating ?? 0) - haveRating).abs() > 0.01) changes['rating'] = wantRating;
    var read = HardcoverRows.currentRead(row);
    if (changes.isNotEmpty) {
      final data = await _call(Hardcover.update, {'id': rowId, 'object': changes});
      final result = data['update_user_book'];
      _checkMutation(result);
      // The server may have started a read by now.
      final book = result is Map ? result['user_book'] : null;
      if (book is Map) read = HardcoverRows.currentRead(book) ?? read;
    }
    if (want == Hardcover.currentlyReading && track.totalChapters > 0 && track.lastChapterRead > 0) {
      final target = Hardcover.pagesForChapters(track.lastChapterRead, track.totalChapters, HardcoverRows.pages(row));
      final have = toInt(read?['progress_pages']);
      final readId = toInt(read?['id']);
      if (read != null && readId != null && target > 0 && have != target) {
        final data = await _call(Hardcover.updateRead, {'id': readId, 'object': {'progress_pages': target}});
        _checkMutation(data['update_user_book_read']);
      }
    }
    return track.copyWith(libraryId: rowId);
  }

  @override
  Future<void> remove(TrackRecord track) async {
    final libraryId = track.libraryId;
    if (libraryId == null || libraryId <= 0) return;
    await _call(Hardcover.delete, {'id': libraryId});
  }

  /// The user's shelves except Ignored, [Hardcover.perPage] a page, up to [Hardcover.listCap]. Chapter totals are
  /// unknown here: progress reads 0 until the book is linked to a novel.
  Future<List<TrackRecord>> list() async {
    final user = _user();
    final out = <TrackRecord>[];
    for (var page = 0; page < Hardcover.listCap ~/ Hardcover.perPage; page++) {
      final data = await _call(Hardcover.list, {'user': user, 'limit': Hardcover.perPage, 'offset': page * Hardcover.perPage});
      final rows = [for (final r in (data['user_books'] as List? ?? const [])) if (r is Map) r];
      out.addAll([for (final r in rows) ?HardcoverRows.entry(r, 0)]);
      if (rows.length < Hardcover.perPage) break;
    }
    return out;
  }
}
