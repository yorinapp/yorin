/// Stremio's account API for the import (docs/stremio-import.md, "Logic"; port of `StremioAccountClient.swift`): link
/// code on `link.stremio.com`, the rest on `api.strem.io`. Read-only: the only writes are the link code and `logout`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/media/media_http.dart';
import 'stremio_import_rules.dart';
import '../../../l10n/l10n.dart';

sealed class StremioAccountError implements Exception {
  const StremioAccountError();
  String get message;

  @override
  String toString() => message;
}

/// The session was ended on Stremio's side (or the key is wrong): sign in again.
class StremioSessionEnded extends StremioAccountError {
  const StremioSessionEnded();
  @override
  String get message => currentL10n().browseStremioSessionEnded;
}

/// The link code ran out (10 minutes) or was refused.
class StremioCodeExpired extends StremioAccountError {
  const StremioCodeExpired();
  @override
  String get message => currentL10n().browseCodeExpired;
}

class StremioOffline extends StremioAccountError {
  const StremioOffline();
  @override
  String get message => currentL10n().browseOffline;
}

class StremioUnreachable extends StremioAccountError {
  const StremioUnreachable();
  @override
  String get message => currentL10n().browseStremioUnreachable;
}

/// Stremio answered with an error.
class StremioApiError extends StremioAccountError {
  const StremioApiError(this.message);
  @override
  final String message;
}

/// One library item as read, with the name and time it had even when it is skipped.
class StremioFetchedItem {
  const StremioFetchedItem({required this.item, this.name, this.mtime});
  final ImportItem item;
  final String? name;
  final int? mtime;
}

/// A code to show: the user enters it on stremio.com.
class StremioLinkCode {
  const StremioLinkCode({required this.code, required this.link});
  final String code;
  final String link;
}

/// What the import needs from Stremio's account API; the real one is [StremioAccountClient], tests use stubs.
abstract interface class StremioAccountApi {
  Future<StremioLinkCode> createLink();

  /// The session key once the code is confirmed; null while the user has not confirmed yet.
  Future<String?> readLink(String code);
  Future<String> email(String authKey);

  /// Every library item the first time ([since] null), else only items changed after [since].
  Future<List<StremioFetchedItem>> libraryItems(String authKey, {int? since});
  Future<Map<String, Object?>> addonCollection(String authKey);
  Future<void> logout(String authKey);
}

class StremioAccountClient implements StremioAccountApi {
  StremioAccountClient(this.http);

  static const linkBase = 'https://link.stremio.com/api/v2';
  static const apiBase = 'https://api.strem.io/api';

  /// `datastoreGet` takes this many ids at a time.
  static const chunk = 200;

  final MediaHttp http;

  @override
  Future<StremioLinkCode> createLink() async {
    final root = await _get('$linkBase/create?type=Create');
    final result = root['result'];
    final code = result is Map ? result['code'] : null;
    if (code is! String || code.isEmpty) throw StremioApiError(currentL10n().browseStremioNoCode);
    final link = (result as Map)['link'];
    return StremioLinkCode(code: code, link: link is String ? link : 'https://link.stremio.com/');
  }

  @override
  Future<String?> readLink(String code) async {
    final root = await _get('$linkBase/read?type=Read&code=${Uri.encodeQueryComponent(code)}');
    final error = root['error'];
    if (error is Map) {
      // 101: not confirmed yet. Anything else ends the attempt.
      if (error['code'] == 101) return null;
      throw const StremioCodeExpired();
    }
    final result = root['result'];
    final key = result is Map ? (result['authKey'] ?? result['auth_key']) : null;
    return key is String && key.isNotEmpty ? key : null;
  }

  @override
  Future<String> email(String authKey) async {
    final result = await _call('getUser', {'type': 'GetUser', 'authKey': authKey});
    final email = result is Map ? result['email'] : null;
    return email is String ? email : '';
  }

  @override
  Future<List<StremioFetchedItem>> libraryItems(String authKey, {int? since}) async {
    var raw = <Object?>[];
    if (since != null) {
      final meta = await _call('datastoreMeta', {'type': 'DatastoreMeta', 'authKey': authKey, 'collection': 'libraryItem'});
      final changed = <String>[];
      for (final pair in meta is List ? meta : const []) {
        if (pair is! List || pair.length < 2 || pair[0] is! String) continue;
        final time = pair[1] is num ? (pair[1] as num).toInt() : Lenient.time(pair[1]);
        if (time == null || time > since) changed.add(pair[0] as String);
      }
      for (var start = 0; start < changed.length; start += chunk) {
        final ids = changed.sublist(start, start + chunk > changed.length ? changed.length : start + chunk);
        final part = await _call('datastoreGet', {
          'type': 'DatastoreGet',
          'authKey': authKey,
          'collection': 'libraryItem',
          'ids': ids,
          'all': false,
        });
        if (part is List) raw.addAll(part);
      }
    } else {
      final all = await _call('datastoreGet', {
        'type': 'DatastoreGet',
        'authKey': authKey,
        'collection': 'libraryItem',
        'ids': <String>[],
        'all': true,
      });
      raw = all is List ? [...all] : [];
    }
    return [
      for (final element in raw)
        StremioFetchedItem(
          item: StremioImportRules.classify(element),
          name: element is Map ? (Lenient.nonEmpty(element['name']) ?? Lenient.string(element['_id'])) : null,
          mtime: element is Map ? Lenient.time(element['_mtime']) : null,
        ),
    ];
  }

  @override
  Future<Map<String, Object?>> addonCollection(String authKey) async {
    final result = await _call('addonCollectionGet', {'type': 'AddonCollectionGet', 'authKey': authKey, 'update': true});
    return result is Map ? result.cast<String, Object?>() : <String, Object?>{};
  }

  @override
  Future<void> logout(String authKey) async {
    try {
      await _call('logout', {'type': 'Logout', 'authKey': authKey});
    } catch (_) {}
  }

  Future<Map<String, Object?>> _get(String url) async {
    MediaHttpResponse response;
    try {
      response = await http.get(url);
    } catch (error) {
      throw _map(error);
    }
    return _object(response);
  }

  /// One `api.strem.io` call; the answer's `result`.
  Future<Object?> _call(String method, Map<String, Object?> body) async {
    MediaHttpResponse response;
    try {
      response = await http.send(
        MediaHttpMethod.post,
        '$apiBase/$method',
        headers: const {'Content-Type': 'application/json'},
        body: Uint8List.fromList(utf8.encode(jsonEncode(body))),
      );
    } catch (error) {
      throw _map(error);
    }
    final root = _object(response);
    final error = root['error'];
    if (error != null) {
      final text = (error is Map ? error['message'] as String? : null) ?? (error is String ? error : null) ?? currentL10n().browseStremioRefused;
      final code = error is Map ? error['code'] : null;
      if (code == 1 || text.toLowerCase().contains('session')) throw const StremioSessionEnded();
      throw StremioApiError(text);
    }
    return root['result'];
  }

  static Map<String, Object?> _object(MediaHttpResponse response) {
    if (response.status == 401 || response.status == 403) throw const StremioSessionEnded();
    try {
      final root = jsonDecode(response.text);
      if (root is Map) return root.cast<String, Object?>();
    } catch (_) {}
    throw const StremioUnreachable();
  }

  static StremioAccountError _map(Object error) {
    final text = '$error'.toLowerCase();
    if (text.contains('socketexception') || text.contains('connection') && text.contains('failed') || text.contains('offline')) {
      return const StremioOffline();
    }
    return const StremioUnreachable();
  }
}

/// The link flow's polling: asks every [interval] until a key comes, the attempt ends or [timeout] passes.
abstract final class StremioLinking {
  static const interval = Duration(seconds: 2);
  static const timeout = Duration(seconds: 600);

  /// The session key; throws [StremioCodeExpired] when [timeout] passes first. Transient failures keep polling.
  static Future<String> waitForKey(
    StremioAccountApi api,
    String code, {
    Duration interval = interval,
    Duration timeout = timeout,
    Future<void> Function(Duration)? sleep,
    bool Function()? cancelled,
  }) async {
    final wait = sleep ?? (d) => Future<void>.delayed(d);
    var waited = Duration.zero;
    while (waited < timeout) {
      if (cancelled?.call() ?? false) throw const _Cancelled();
      try {
        final key = await api.readLink(code);
        if (key != null) return key;
      } on StremioCodeExpired {
        rethrow;
      } catch (_) {
        // A dropped connection or a hiccup on Stremio's side: the next poll tries again.
      }
      await wait(interval);
      waited += interval;
    }
    throw const StremioCodeExpired();
  }
}

/// Thrown by the link polling when the caller cancelled.
class _Cancelled implements Exception {
  const _Cancelled();
}

/// Whether [error] is the link polling's cancellation.
bool isLinkCancelled(Object error) => error is _Cancelled;
