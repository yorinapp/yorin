/// Makes the calls of `BookCatalogs` (iOS `BookMetadataClient`): Open Library, Google Books and AniList's light novels
/// (no login). Requests carry a generic User-Agent and nothing about the user. A catalogue that fails is listed in
/// [BookSearchResults.failed], never fatal while another answered (Google Books often answers 429 without a key).
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/novels/book_catalogs.dart';
import '../../../l10n/l10n.dart';

/// The answer of a book search: the merged books, and the catalogues that did not answer.
class BookSearchResults {
  const BookSearchResults({required this.books, required this.failed});
  final List<CatalogBook> books;
  final List<String> failed;
}

enum BookDiscoverRow { aniList, openLibrary }

class BookMetadataException implements Exception {
  const BookMetadataException(this.message);
  final String message;

  @override
  String toString() => message;
}

class BookMetadataClient {
  BookMetadataClient({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 20),
              validateStatus: (_) => true,
              headers: const {'User-Agent': BookCatalogs.userAgent},
            ));

  final Dio _dio;

  static const _limit = 20;
  static const _maxResults = 40;
  static const _discover = 24;
  static const _aniList = 'https://graphql.anilist.co';

  Object _decode(Response<String> response, String host) {
    final code = response.statusCode ?? 0;
    if (code < 200 || code >= 300) throw BookMetadataException('$host answered HTTP $code.');
    try {
      return jsonDecode(response.data ?? '') as Object;
    } catch (_) {
      throw BookMetadataException('$host sent something unexpected.');
    }
  }

  Future<Object> _get(String url) async {
    final response = await _dio.get<String>(
      url,
      options: Options(responseType: ResponseType.plain, headers: const {'Accept': 'application/json', 'User-Agent': BookCatalogs.userAgent}),
    );
    return _decode(response, Uri.parse(url).host);
  }

  Future<List<CatalogBook>> _anilist(String query, Map<String, Object?> variables) async {
    final response = await _dio.post<String>(
      _aniList,
      data: jsonEncode({'query': query, 'variables': variables}),
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'Content-Type': 'application/json', 'Accept': 'application/json', 'User-Agent': BookCatalogs.userAgent},
      ),
    );
    final answer = _decode(response, 'AniList');
    final data = answer is Map ? answer['data'] : null;
    if (data == null) throw BookMetadataException(currentL10n().novelsBooksAniListUnexpected);
    return AniListLightNovels.parse(data);
  }

  Future<List<CatalogBook>?> _attempt(Future<List<CatalogBook>> Function() work) async {
    try {
      return await work();
    } catch (_) {
      return null;
    }
  }

  Future<BookSearchResults> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const BookSearchResults(books: [], failed: []);
    final answers = await Future.wait([
      _attempt(() async => BookCatalogs.parseOpenLibrary(await _get(BookCatalogs.openLibrarySearchUrl(text, limit: _limit)))),
      _attempt(() async => BookCatalogs.parseGoogleBooks(await _get(BookCatalogs.googleBooksUrl(text, limit: _limit)))),
      _attempt(() => _anilist(AniListLightNovels.search, {'search': text, 'perPage': _limit})),
    ]);
    const names = ['Open Library', 'Google Books', 'AniList'];
    final failed = [for (var i = 0; i < answers.length; i++) if (answers[i] == null) names[i]];
    final lists = [for (final a in answers) ?a];
    if (lists.isEmpty) throw BookMetadataException(currentL10n().novelsBooksNoCatalogue);
    return BookSearchResults(books: BookCatalogs.merge(lists, limit: _maxResults), failed: failed);
  }

  Future<List<CatalogBook>> discover(BookDiscoverRow row) async => switch (row) {
        BookDiscoverRow.aniList => _anilist(AniListLightNovels.trending, {'sort': ['TRENDING_DESC'], 'perPage': _discover}),
        BookDiscoverRow.openLibrary => BookCatalogs.parseOpenLibrary(await _get(BookCatalogs.openLibraryTrendingUrl(limit: _discover))),
      };
}

final bookMetadataClientProvider = Provider<BookMetadataClient>((ref) => BookMetadataClient());
