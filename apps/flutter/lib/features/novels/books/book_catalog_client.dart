/// Reads one catalog (iOS `BookCatalogClient`): fetches pages, searches, downloads. The sign-in goes only to the
/// catalog's own origin (a redirect to another origin drops it), and nothing here logs a header or a password.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../domain/novels/gutenberg.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/opds.dart';
import '../../../l10n/l10n.dart';

enum BookCatalogErrorKind { unauthorized, offline, http, notACatalog, tooLarge, message }

class BookCatalogError implements Exception {
  const BookCatalogError(this.kind, [this.text = '', this.code]);

  /// 401 or 403: the server refused the details (or none were given).
  const BookCatalogError.unauthorized() : this(BookCatalogErrorKind.unauthorized);
  const BookCatalogError.offline() : this(BookCatalogErrorKind.offline);
  const BookCatalogError.notACatalog() : this(BookCatalogErrorKind.notACatalog);
  const BookCatalogError.tooLarge() : this(BookCatalogErrorKind.tooLarge);
  const BookCatalogError.message(String text) : this(BookCatalogErrorKind.message, text);
  const BookCatalogError.http(int code) : this(BookCatalogErrorKind.http, '', code);

  final BookCatalogErrorKind kind;
  final String text;
  final int? code;

  String get message => switch (kind) {
        BookCatalogErrorKind.unauthorized => currentL10n().novelsBooksErrorUnauthorized,
        BookCatalogErrorKind.offline => currentL10n().novelsBooksErrorOffline,
        BookCatalogErrorKind.http => currentL10n().novelsBooksErrorHttp(code ?? 0),
        BookCatalogErrorKind.notACatalog => currentL10n().novelsBooksErrorNotCatalog,
        BookCatalogErrorKind.tooLarge => currentL10n().novelsBooksErrorTooLarge,
        BookCatalogErrorKind.message => text,
      };

  @override
  String toString() => message;

  @override
  bool operator ==(Object other) => other is BookCatalogError && other.kind == kind && other.text == text && other.code == code;

  @override
  int get hashCode => Object.hash(kind, text, code);

  static BookCatalogError from(Object error) {
    if (error is BookCatalogError) return error;
    if (error is OpdsException) {
      return error.kind == OpdsFailureKind.notAFeed ? const BookCatalogError.notACatalog() : BookCatalogError.message(error.message);
    }
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return BookCatalogError.message(currentL10n().novelsBooksErrorTimeout);
        case DioExceptionType.connectionError:
          final inner = error.error;
          if (inner is SocketException) {
            final text = inner.message.toLowerCase();
            if (text.contains('failed host lookup') || text.contains('connection refused') || text.contains('no address')) {
              return BookCatalogError.message(currentL10n().novelsBooksErrorUnreachable);
            }
          }
          return const BookCatalogError.offline();
        default:
          if (error.error is SocketException) return const BookCatalogError.offline();
          return BookCatalogError.message(error.message ?? currentL10n().novelsBooksErrorRequestFailed);
      }
    }
    if (error is SocketException) return const BookCatalogError.offline();
    if (error is TimeoutException) return BookCatalogError.message(currentL10n().novelsBooksErrorTimeout);
    return BookCatalogError.message('$error');
  }
}

class BookCatalogClient {
  BookCatalogClient({required this.startUrl, this.user = '', this.password = '', this.pacer, Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 30),
              followRedirects: false,
              validateStatus: (_) => true,
              headers: const {'User-Agent': 'Yorin'},
            ));

  final String startUrl;
  final String user;
  final String password;

  /// Project Gutenberg's robot policy: one request at a time, two seconds apart.
  final GentleRequestPacer? pacer;
  final Dio _dio;

  static const maxBookBytes = 400 * 1024 * 1024;
  static const _maxRedirects = 8;

  /// The headers for a request to [url]: the sign-in only when [url] is on the server's origin.
  Map<String, String> headersFor(String url, {String? accept}) {
    final out = <String, String>{'User-Agent': 'Yorin'};
    if (accept != null) out['Accept'] = accept;
    if (Opds.sameOrigin(url, startUrl)) {
      final auth = Opds.basicAuthHeader(user, password);
      if (auth != null) out['Authorization'] = auth;
    }
    return out;
  }

  Uri _target(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw BookCatalogError.message(currentL10n().novelsBooksErrorNotWebAddress(url));
    }
    return uri;
  }

  void _check(int? status) {
    final code = status ?? 0;
    if (code >= 200 && code < 300) return;
    if (code == 401 || code == 403) throw const BookCatalogError.unauthorized();
    throw BookCatalogError.http(code);
  }

  Future<T> _perform<T>(Future<T> Function() run) async {
    try {
      final gate = pacer;
      return gate != null ? await gate.run(run) : await run();
    } catch (e) {
      throw BookCatalogError.from(e);
    }
  }

  /// One GET that follows redirects by hand, so a hop to another origin drops the sign-in.
  Future<Response<T>> _get<T>(String url, {String? accept, ResponseType type = ResponseType.bytes}) async {
    var current = _target(url).toString();
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final response = await _dio.get<T>(
        current,
        options: Options(
          responseType: type,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: headersFor(current, accept: accept),
        ),
      );
      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value('location');
        if (location != null) {
          if (type == ResponseType.stream) {
            try {
              await (response.data as ResponseBody).stream.drain<void>();
            } catch (_) {}
          }
          final next = Opds.resolve(current, location);
          if (next == null) throw BookCatalogError.http(status);
          current = _target(next).toString();
          continue;
        }
      }
      response.extra['finalUrl'] = current;
      return response;
    }
    throw BookCatalogError.message(currentL10n().novelsBooksErrorRedirects);
  }

  /// The bytes of a small resource (a catalog page, a cover) and the address it came from after redirects.
  Future<(Uint8List, String)> data(String url, {String? accept, bool paced = true}) async {
    Future<(Uint8List, String)> work() async {
      final response = await _get<List<int>>(url, accept: accept);
      _check(response.statusCode);
      return (Uint8List.fromList(response.data ?? const []), response.extra['finalUrl'] as String? ?? url);
    }

    if (paced) return _perform(work);
    try {
      return await work();
    } catch (e) {
      throw BookCatalogError.from(e);
    }
  }

  /// One catalog page.
  Future<OpdsFeed> feed(String url) async {
    final (bytes, finalUrl) = await data(url, accept: 'application/atom+xml, application/opds+json, application/json;q=0.9, */*;q=0.5');
    try {
      return Opds.parseFeed(bytes, finalUrl);
    } catch (e) {
      throw BookCatalogError.from(e);
    }
  }

  /// The address of a search for [terms]: the feed's template, or its OpenSearch description's.
  Future<String?> searchUrl(OpdsSearch? search, String terms, {int page = 1}) async {
    final template = search?.template;
    if (template != null) return Opds.expandTemplate(template, terms, page: page);
    final description = search?.description;
    if (description == null) return null;
    final (bytes, finalUrl) = await data(description, accept: 'application/opensearchdescription+xml, */*');
    try {
      return Opds.expandTemplate(Opds.parseOpenSearch(bytes, finalUrl), terms, page: page);
    } catch (e) {
      throw BookCatalogError.from(e);
    }
  }

  /// A book file, streamed to a temporary file in [directory] (never held twice in memory).
  Future<File> download(String url, Directory directory, {void Function(int received, int? total)? progress}) async {
    return _perform(() async {
      final response = await _get<ResponseBody>(url, type: ResponseType.stream);
      _check(response.statusCode);
      final body = response.data!;
      final length = int.tryParse(response.headers.value('content-length') ?? '');
      if (length != null && length > maxBookBytes) {
        await body.stream.drain<void>();
        throw const BookCatalogError.tooLarge();
      }
      await directory.create(recursive: true);
      final file = File(p.join(directory.path, 'download-${DateTime.now().microsecondsSinceEpoch}.part'));
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in body.stream) {
          received += chunk.length;
          if (received > maxBookBytes) throw const BookCatalogError.tooLarge();
          sink.add(chunk);
          progress?.call(received, length);
        }
        await sink.flush();
        await sink.close();
      } catch (_) {
        try {
          await sink.close();
        } catch (_) {}
        try {
          await file.delete();
        } catch (_) {}
        rethrow;
      }
      return file;
    });
  }
}

/// Where a catalog's pages and downloads come from: a saved OPDS server, or Project Gutenberg.
class BookCatalogContext {
  const BookCatalogContext({required this.sourceId, required this.name, required this.client, this.isGutenberg = false});

  final int sourceId;
  final String name;
  final BookCatalogClient client;
  final bool isGutenberg;

  static BookCatalogContext gutenberg() => BookCatalogContext(
        sourceId: NovelIds.gutenbergSourceId,
        name: 'Project Gutenberg',
        client: BookCatalogClient(startUrl: Gutenberg.catalog, pacer: GentleRequestPacer()),
        isGutenberg: true,
      );

  String get startUrl => isGutenberg ? Gutenberg.popularUrl : client.startUrl;
}

/// One book in a catalog list. A Gutenberg list entry has no download links yet ([publication] is null until its own
/// page is read).
class BookEntry {
  BookEntry({
    required this.id,
    required this.title,
    this.authors = const [],
    this.summary,
    this.cover,
    this.thumbnail,
    this.publication,
    this.gutenbergNumber,
  });

  factory BookEntry.publication(OpdsPublication publication) => BookEntry(
        id: publication.libraryUrl ?? publication.title,
        title: publication.title,
        authors: publication.authors,
        summary: publication.summary,
        cover: publication.cover,
        thumbnail: publication.thumbnail,
        publication: publication,
      );

  factory BookEntry.gutenberg(GutenbergEntry entry) => BookEntry(
        id: '${entry.number}',
        title: entry.title,
        authors: [?entry.author],
        cover: Gutenberg.coverUrl(entry.number),
        thumbnail: Gutenberg.thumbnailUrl(entry.number),
        gutenbergNumber: entry.number,
      );

  /// The library url: the OPDS id, or the Gutenberg ebook number.
  final String id;
  String title;
  List<String> authors;
  String? summary;
  String? cover;
  String? thumbnail;
  OpdsPublication? publication;
  final int? gutenbergNumber;

  String get authorLine => authors.join(', ');

  ({OpdsAcquisition acquisition, OpdsBookFormat format})? get choice =>
      publication == null ? null : Opds.pickAcquisition(publication!.acquisitions);
}
