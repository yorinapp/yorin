/// What a link pasted into Sources is (iOS `SourceLinks.detectLink`, `RepositoryLinkCheck`). Pure: no network, so the
/// shared fixtures (`contracts/fixtures/sources/detect-cases.json`) run against it.
library;

import 'dart:convert';
import '../../l10n/l10n.dart';

/// The names the shared fixtures use.
enum SourceLinkKind {
  mangaRepo,
  aidokuList,
  mediaRepo,
  novelRepo,
  nuvioRepo,
  skystreamRepo,
  stremioAddon,
  jellyfinServer,
  opdsServer,
  suwayomiServer,

  /// A repository of APK extensions (Mihon or Aniyomi). Android runs the Mihon ones.
  unsupported,
  unknown;

  bool get isRepository =>
      this == mangaRepo || this == aidokuList || this == mediaRepo || this == novelRepo || this == nuvioRepo || this == skystreamRepo;

  bool get isServer => this == jellyfinServer || this == opdsServer || this == suwayomiServer;
}

/// Whose APK extensions an `unsupported` link carries.
enum ApkFamily { mihon, aniyomi }

/// Which "Add a repository" field a link was pasted into (iOS `RepositoryLinkCheck.Field`).
enum RepositoryField { manga, media, plugins }

/// The address of an APK extension repository (Mihon or Aniyomi) as the device host reads it. Native wants
/// `index.min.json`, `repo.json` or `index.pb`; a repository link is often its folder (`…/repo`, `…/anime-repo/`),
/// which names `index.min.json` there.
abstract final class DeviceRepositoryLink {
  static const _files = ['.json', '.pb', '.gz'];

  /// [link] trimmed, an add-repo link unwrapped, a folder given as its `index.min.json`. Anything that is not an
  /// http(s) address comes back trimmed.
  static String normalise(String link) {
    final text = SourceLinks.repositoryUrlFrom(link) ?? link.trim();
    final uri = Uri.tryParse(text);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) return text;
    if (isFolder(uri)) {
      final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
      return uri.replace(path: '${path}index.min.json', query: null, fragment: null).toString();
    }
    return text;
  }

  /// Whether [uri] names a folder: its last segment is not an index file.
  static bool isFolder(Uri uri) {
    final last = uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull?.toLowerCase();
    if (last == null) return true;
    return !_files.any(last.endsWith);
  }
}

/// `RepositoryLinkCheck`: what the address alone shows, then what the answer shows.
abstract final class RepositoryLinkCheck {
  /// The family the address names (an Aniyomi code-hosting repository, or Mihon's `index.pb`); null when it has to
  /// be fetched to tell.
  static ApkFamily? familyOfUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final path = uri.path.toLowerCase();
    final parts = path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length >= 2 && parts[1].contains('aniyomi')) return ApkFamily.aniyomi;
    if (path.endsWith('/index.pb') || path == 'index.pb') return ApkFamily.mihon;
    return null;
  }

  /// Why a link couldn't be added, from its address and what it served ([body] null when nothing could be fetched)
  /// (iOS `RepositoryLinkCheck.kind(url:body:)`). Null is `.unusable`. Aniyomi only by its own signs (its name, an
  /// anime extension package); other APK repositories are Mihon's.
  static ApkFamily? familyOf(String url, List<int>? body) {
    final byAddress = familyOfUrl(url);
    if (byAddress == ApkFamily.aniyomi) return ApkFamily.aniyomi;
    if (body == null) return byAddress;
    // A gzip stream is a compressed protobuf store index (index_v2).
    if (body.length >= 2 && body[0] == 0x1F && body[1] == 0x8B) return ApkFamily.mihon;
    final text = utf8.decode(body.length > (1 << 20) ? body.sublist(0, 1 << 20) : body, allowMalformed: true).toLowerCase();
    final anime = const ['animeextension', 'aniyomi', 'animiru'].any(text.contains);
    Object? root;
    try {
      root = jsonDecode(utf8.decode(body, allowMalformed: true));
    } on FormatException {
      root = null;
    }
    if (root is Map) {
      if (!isMihonRepository(root.cast<String, Object?>())) return byAddress;
      return anime ? ApkFamily.aniyomi : ApkFamily.mihon;
    }
    if (root is List && root.any((e) => e is Map && e['pkg'] is String && e['apk'] != null)) {
      return anime ? ApkFamily.aniyomi : ApkFamily.mihon;
    }
    return byAddress;
  }

  /// The message for a repository link the field can't use (iOS `RepositoryLinkCheck.message`). [family] null is
  /// `.unusable`.
  static String message(ApkFamily? family, {RepositoryField field = RepositoryField.manga}) => switch (family) {
        ApkFamily.aniyomi => currentL10n().browseRepoAniyomiUnusable,
        ApkFamily.mihon => currentL10n().browseRepoMihonUnusable,
        null => '${currentL10n().browseRepoUnusable} ${hint(field)}',
      };

  /// What does work in that field (iOS `RepositoryLinkCheck.hint`).
  static String hint(RepositoryField field) => switch (field) {
        RepositoryField.manga => currentL10n().browseHintManga,
        RepositoryField.media => currentL10n().browseHintMedia,
        RepositoryField.plugins => currentL10n().browseHintPlugins,
      };

  /// A Mihon `repo.json` (`index_v2`, or `meta` with a signing key) or a store index in JSON.
  static bool isMihonRepository(Map<String, Object?> object) {
    if (object['index_v2'] != null) return true;
    final meta = object['meta'];
    if (meta is Map && meta['signingKeyFingerprint'] != null) return true;
    return object['signingKey'] != null && (object['extensionList'] != null || object['extensionListUrl'] != null);
  }
}

abstract final class SourceLinks {
  /// Tells what [url] is, from the address alone or, with [fetched] (the answer's body as text), from what it
  /// answered. The body wins over the address.
  static SourceLinkKind detectLink(String url, {String? fetched}) {
    final text = url.trim();
    final lower = text.toLowerCase();
    if (lower.startsWith('stremio://')) return SourceLinkKind.stremioAddon;
    if (lower.startsWith('cloudstreamrepo:')) return SourceLinkKind.skystreamRepo;
    final uri = Uri.tryParse(text);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return SourceLinkKind.unknown;
    final host = uri.host;
    if (!(host.contains('.') || host == 'localhost')) return SourceLinkKind.unknown;
    if (RepositoryLinkCheck.familyOfUrl(text) != null) return SourceLinkKind.unsupported;
    final body = fetched?.trim();
    if (body != null && body.isNotEmpty) {
      final kind = _detectBody(body);
      if (kind != null) return kind;
    }
    return _detectAddress(uri, host.toLowerCase());
  }

  static SourceLinkKind? _detectBody(String body) {
    if (body.startsWith('<')) {
      final head = body.substring(0, body.length < 4000 ? body.length : 4000).toLowerCase();
      return head.contains('<feed') && (head.contains('opds') || head.contains('atom')) ? SourceLinkKind.opdsServer : null;
    }
    final Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (root is List) {
      return _detectArray([for (final e in root) if (e is Map) e.cast<String, Object?>()]);
    }
    if (root is Map) return _detectObject(root.cast<String, Object?>());
    return null;
  }

  static SourceLinkKind? _detectArray(List<Map<String, Object?>> array) {
    bool any(bool Function(Map<String, Object?>) test) => array.any(test);
    if (any((e) => e['pkg'] != null && e['apk'] != null)) return SourceLinkKind.unsupported;
    if (any((e) => e['kind'] == 'media')) return SourceLinkKind.mediaRepo;
    if (any((e) => e['pkg'] != null && e['file'] != null)) return SourceLinkKind.mangaRepo;
    if (any((e) => e['internalName'] != null || e['packageName'] != null || e['apiVersion'] != null)) {
      return SourceLinkKind.skystreamRepo;
    }
    if (any((e) => e['id'] != null && e['url'] != null && e['site'] != null)) return SourceLinkKind.novelRepo;
    return null;
  }

  static SourceLinkKind? _detectObject(Map<String, Object?> object) {
    if (object['scrapers'] is List) return SourceLinkKind.nuvioRepo;
    if (RepositoryLinkCheck.isMihonRepository(object)) return SourceLinkKind.unsupported;
    if (object['pluginLists'] is List) return SourceLinkKind.skystreamRepo;
    final sources = object['sources'];
    if (sources is List) {
      final entries = [for (final e in sources) if (e is Map) e.cast<String, Object?>()];
      if (entries.any((e) => e['downloadURL'] != null || e['downloadUrl'] != null)) return SourceLinkKind.aidokuList;
      final scripted = entries.any(
        (e) => const ['script', 'scriptUrl', 'scriptURL', 'file', 'url'].any((k) => e[k] != null),
      );
      return scripted ? SourceLinkKind.mediaRepo : SourceLinkKind.aidokuList;
    }
    if (object['id'] is String &&
        object['version'] != null &&
        object['name'] is String &&
        (object['resources'] is List || object['catalogs'] is List)) {
      return SourceLinkKind.stremioAddon;
    }
    final product = object['ProductName'];
    if (product is String) {
      final name = product.toLowerCase();
      if (name.contains('jellyfin') || name.contains('emby')) return SourceLinkKind.jellyfinServer;
    }
    if (object['ServerName'] != null && object['Id'] != null && object['Version'] != null) {
      return SourceLinkKind.jellyfinServer;
    }
    if (object['publications'] != null || object['navigation'] != null || (object['metadata'] != null && object['links'] != null)) {
      return SourceLinkKind.opdsServer;
    }
    final name = object['name'];
    if (name is String && name.toLowerCase().contains('suwayomi')) return SourceLinkKind.suwayomiServer;
    return null;
  }

  static SourceLinkKind _detectAddress(Uri uri, String host) {
    final path = uri.path.toLowerCase();
    final name = path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '';
    switch (name) {
      case 'manifest.json':
        return SourceLinkKind.stremioAddon;
      case 'index.min.json':
        return SourceLinkKind.aidokuList;
      case 'media.json':
        return SourceLinkKind.mediaRepo;
      case 'repo.json':
        return SourceLinkKind.skystreamRepo;
      case 'plugins.json' || 'plugins.min.json':
        return SourceLinkKind.novelRepo;
      case 'index.json':
        return SourceLinkKind.mangaRepo;
    }
    if (path.endsWith('.cs3') || path.endsWith('.sky')) return SourceLinkKind.skystreamRepo;
    if (path.contains('/opds') || host.startsWith('opds.')) return SourceLinkKind.opdsServer;
    if ((uri.hasPort && uri.port == 4567) || path.endsWith('/api/graphql') || host.contains('suwayomi')) {
      return SourceLinkKind.suwayomiServer;
    }
    if ((uri.hasPort && (uri.port == 8096 || uri.port == 8920)) || host.contains('jellyfin') || host.contains('emby')) {
      return SourceLinkKind.jellyfinServer;
    }
    return SourceLinkKind.unknown;
  }

  /// The repository address inside an add-repo link: `tachiyomi://add-repo?url=...`, `aniyomi://add-repo?url=...`,
  /// `yorin://add-repo?url=...` or `shiori://add-repo?url=...`; a plain http(s) link is returned as it is. Null for
  /// anything else.
  static String? repositoryUrlFrom(String link) {
    final text = link.trim();
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    if (uri.scheme == 'http' || uri.scheme == 'https') return text;
    if (const {'tachiyomi', 'aniyomi', 'mihon', 'yorin', 'shiori'}.contains(uri.scheme) &&
        (uri.host == 'add-repo' || uri.path.contains('add-repo'))) {
      final target = uri.queryParameters['url'];
      if (target != null && target.trim().isNotEmpty) return target.trim();
    }
    return null;
  }

  /// "Add a repository" language: the shown name of a link kind.
  static String label(SourceLinkKind kind) {
    final l10n = currentL10n();
    return switch (kind) {
        SourceLinkKind.mangaRepo => l10n.browseLinkMangaRepo,
        SourceLinkKind.aidokuList => l10n.browseLinkAidokuList,
        SourceLinkKind.mediaRepo => l10n.browseLinkMediaRepo,
        SourceLinkKind.novelRepo => l10n.browseLinkNovelRepo,
        SourceLinkKind.nuvioRepo => l10n.browseLinkNuvioRepo,
        SourceLinkKind.skystreamRepo => l10n.browseLinkSkystreamRepo,
        SourceLinkKind.stremioAddon => l10n.browseLinkStremioAddon,
        SourceLinkKind.jellyfinServer => l10n.browseLinkJellyfinServer,
        SourceLinkKind.opdsServer => l10n.browseLinkOpdsServer,
        SourceLinkKind.suwayomiServer => l10n.browseLinkSuwayomiServer,
        SourceLinkKind.unsupported => l10n.browseLinkUnsupported,
        SourceLinkKind.unknown => l10n.browseLinkUnknown,
    };
  }

  /// The plural of [label], to start a sentence: "Stremio add-ons are added from their own page…".
  static String pluralLabel(SourceLinkKind kind) {
    final l10n = currentL10n();
    return switch (kind) {
        SourceLinkKind.mangaRepo => l10n.browseLinkMangaRepoPlural,
        SourceLinkKind.aidokuList => l10n.browseLinkAidokuListPlural,
        SourceLinkKind.mediaRepo => l10n.browseLinkMediaRepoPlural,
        SourceLinkKind.novelRepo => l10n.browseLinkNovelRepoPlural,
        SourceLinkKind.nuvioRepo => l10n.browseLinkNuvioRepoPlural,
        SourceLinkKind.skystreamRepo => l10n.browseLinkSkystreamRepoPlural,
        SourceLinkKind.stremioAddon => l10n.browseLinkStremioAddonPlural,
        SourceLinkKind.jellyfinServer => l10n.browseLinkJellyfinServerPlural,
        SourceLinkKind.opdsServer => l10n.browseLinkOpdsServerPlural,
        SourceLinkKind.suwayomiServer => l10n.browseLinkSuwayomiServerPlural,
        SourceLinkKind.unsupported => l10n.browseLinkUnsupportedPlural,
        SourceLinkKind.unknown => l10n.browseLinkUnknownPlural,
    };
  }
}
