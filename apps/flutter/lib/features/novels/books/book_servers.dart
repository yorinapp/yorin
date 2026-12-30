/// The saved book servers (iOS `BookServer`, `BookServerStore`): OPDS catalogs as JSON in the preferences (the iOS
/// `novel.bookServers` key), their password (or Kavita's API key) in the platform's secure storage. A backup never
/// holds either.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/novels/novel_ids.dart';
import '../../servers/server_store.dart';
import 'book_catalog_client.dart';
import '../../../l10n/l10n.dart';

enum BookServerPreset {
  calibreWeb('Calibre-Web'),
  kavita('Kavita'),
  komga('Komga'),
  standardEbooks('Standard Ebooks'),
  other(null);

  const BookServerPreset(this._name);
  final String? _name;

  /// The product name; "Other" in the device's language for [other].
  String get title => _name ?? currentL10n().novelsBooksPresetOther;

  /// What the address field asks for.
  String get addressPrompt => switch (this) {
        calibreWeb => 'https://books.example:8083',
        kavita => 'https://kavita.example',
        komga => 'https://komga.example',
        standardEbooks => 'https://standardebooks.org/feeds/opds',
        other => 'https://books.example/opds',
      };

  bool get needsAddress => this != standardEbooks;

  String get userLabel => this == standardEbooks ? currentL10n().novelsBooksPatronsEmail : currentL10n().novelsBooksUsername;

  bool get hasUser => this != kavita;

  /// The secret field: a password, Kavita's API key, or none (Standard Ebooks signs in with the e-mail alone).
  String? get secretLabel => switch (this) {
        kavita => currentL10n().novelsBooksApiKey,
        standardEbooks => null,
        _ => currentL10n().novelsBooksPassword,
      };

  String get help => switch (this) {
        calibreWeb => currentL10n().novelsBooksHelpCalibre,
        kavita => currentL10n().novelsBooksHelpKavita,
        komga => currentL10n().novelsBooksHelpKomga,
        standardEbooks => currentL10n().novelsBooksHelpStandardEbooks,
        other => currentL10n().novelsBooksHelpOther,
      };

  static BookServerPreset fromName(String? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => other);
}

class BookServer {
  const BookServer({
    required this.sourceId,
    required this.preset,
    required this.name,
    required this.address,
    required this.userName,
    required this.addedAt,
  });

  static const standardEbooksStart = 'https://standardebooks.org/feeds/opds';

  final int sourceId;
  final BookServerPreset preset;
  final String name;

  /// The address as saved: trimmed, no trailing slash. A Kavita server's has no key.
  final String address;
  final String userName;
  final int addedAt;

  /// The catalog's start page. Kavita's holds its API key, which the secure storage keeps.
  String startUrl(String secret) => startUrlFor(preset, address, secret);

  static String startUrlFor(BookServerPreset preset, String address, String secret) => switch (preset) {
        BookServerPreset.calibreWeb => '$address/opds',
        BookServerPreset.kavita => '$address/api/opds/$secret',
        BookServerPreset.komga => '$address/opds/v1.2/catalog',
        BookServerPreset.standardEbooks => standardEbooksStart,
        BookServerPreset.other => address,
      };

  /// `md5("opds/" + start page + "/" + user)`.
  static int makeSourceId(BookServerPreset preset, String address, String user, String secret) =>
      NovelIds.opdsSourceId(startUrlFor(preset, address, secret), user: user);

  /// The address a person typed as one we can use: https assumed, no query or trailing slash. Null when it is not a
  /// web address.
  static String? normalizedAddress(String text) {
    var trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.contains('://')) trimmed = 'https://$trimmed';
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') || uri.host.isEmpty) return null;
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return Uri(scheme: scheme, userInfo: uri.userInfo, host: uri.host, port: uri.hasPort ? uri.port : null, path: path).toString();
  }

  static String defaultName(BookServerPreset preset, String address) {
    if (preset == BookServerPreset.standardEbooks) return preset.title;
    final host = Uri.tryParse(address)?.host ?? address;
    return preset == BookServerPreset.other ? host : '${preset.title} · $host';
  }

  Map<String, Object?> toJson() => {
        'sourceID': sourceId,
        'preset': preset.name,
        'name': name,
        'address': address,
        'userName': userName,
        'addedAt': addedAt,
      };

  static BookServer? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['sourceID'];
    final address = json['address'];
    if (id is! num || address is! String) return null;
    return BookServer(
      sourceId: id.toInt(),
      preset: BookServerPreset.fromName(json['preset'] as String?),
      name: (json['name'] as String?) ?? address,
      address: address,
      userName: (json['userName'] as String?) ?? '',
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

const bookServersKey = 'novel.bookServers';
String bookServerSecretKey(int sourceId) => 'novel.book.secret.$sourceId';

class BookServerState {
  const BookServerState({this.servers = const [], this.revision = 0});
  final List<BookServer> servers;

  /// Changes when a secret loaded, so clients built from it refresh.
  final int revision;
}

/// The saved servers and their secrets.
class BookServerStore extends Notifier<BookServerState> {
  final _secrets = <int, String>{};

  @override
  BookServerState build() {
    final prefs = ref.watch(serverPrefsProvider);
    final servers = loadRecords<BookServer>(prefs, bookServersKey, BookServer.fromJson);
    _preload(servers);
    return BookServerState(servers: servers);
  }

  Future<void> _preload(List<BookServer> servers) async {
    final store = ref.read(serverSecretStoreProvider);
    for (final s in servers) {
      final value = await store.read(bookServerSecretKey(s.sourceId));
      if (value != null) _secrets[s.sourceId] = value;
    }
    if (servers.isNotEmpty && ref.mounted) state = BookServerState(servers: state.servers, revision: state.revision + 1);
  }

  BookServer? server(int sourceId) => state.servers.where((s) => s.sourceId == sourceId).firstOrNull;

  /// The hosts of the saved servers (never loaded through a browser).
  Set<String> get hosts => {for (final s in state.servers) ?Uri.tryParse(s.address)?.host.toLowerCase()};

  String secretOf(BookServer server) => _secrets[server.sourceId] ?? '';

  /// A client for the server; credentials go only to its own origin.
  BookCatalogClient clientFor(BookServer server) {
    final secret = secretOf(server);
    return BookCatalogClient(
      startUrl: server.startUrl(secret),
      user: server.userName,
      password: server.preset == BookServerPreset.kavita ? '' : secret,
    );
  }

  /// Adds a server, or replaces [replacing] (the edit sheet) when its address or user changed.
  Future<BookServer> save({
    required BookServerPreset preset,
    required String name,
    required String address,
    required String user,
    required String secret,
    BookServer? replacing,
  }) async {
    final sourceId = BookServer.makeSourceId(preset, address, user, secret);
    final trimmed = name.trim();
    final record = BookServer(
      sourceId: sourceId,
      preset: preset,
      name: trimmed.isEmpty ? BookServer.defaultName(preset, address) : trimmed,
      address: address,
      userName: user,
      addedAt: replacing?.addedAt ?? DateTime.now().millisecondsSinceEpoch,
    );
    final store = ref.read(serverSecretStoreProvider);
    final list = [...state.servers];
    if (replacing != null && replacing.sourceId != sourceId) {
      _secrets.remove(replacing.sourceId);
      await store.write(bookServerSecretKey(replacing.sourceId), null);
      list.removeWhere((s) => s.sourceId == replacing.sourceId);
    }
    if (secret.isEmpty) {
      _secrets.remove(sourceId);
      await store.write(bookServerSecretKey(sourceId), null);
    } else {
      _secrets[sourceId] = secret;
      await store.write(bookServerSecretKey(sourceId), secret);
    }
    final index = list.indexWhere((s) => s.sourceId == sourceId);
    if (index >= 0) {
      list[index] = record;
    } else {
      list.add(record);
    }
    await _persist(list);
    return record;
  }

  /// Forgets the server and its secret. Books already in the library stay.
  Future<void> remove(BookServer server) async {
    _secrets.remove(server.sourceId);
    await ref.read(serverSecretStoreProvider).write(bookServerSecretKey(server.sourceId), null);
    await _persist([...state.servers]..removeWhere((s) => s.sourceId == server.sourceId));
  }

  Future<void> _persist(List<BookServer> list) async {
    state = BookServerState(servers: list, revision: state.revision + 1);
    await ref.read(serverPrefsProvider).write(bookServersKey, jsonEncode([for (final s in list) s.toJson()]));
  }
}

final bookServerStoreProvider = NotifierProvider<BookServerStore, BookServerState>(BookServerStore.new);
