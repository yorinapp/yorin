/// SkyStream-format plugins (port of `MediaCore/Nuvio/SkyStream.swift`, `docs/CLOUDSTREAM_SKYSTREAM.md`):
/// repositories (`repo.json` with plugin lists of `.sky` files) read into the Yorin form, a Nuvio manifest whose
/// providers are `.sky` files, so storage, switches and runs are the Nuvio path. CloudStream repositories, which
/// share the `repo.json` shape, are recognised and refused.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'nuvio_manifest.dart';

/// Downloads a URL's body (the app's guarded client, at most [NuvioManifest.maxManifestBytes]); a thrown error's
/// text is the message shown.
typedef SkyFetch = Future<Uint8List> Function(String url);

/// A repository read from a link: its URL, the manifest text to store (the Yorin form for SkyStream) and the parsed
/// manifest.
class NuvioRepository {
  const NuvioRepository({required this.url, required this.text, required this.manifest});

  final String url;
  final String text;
  final NuvioManifest manifest;
}

/// One repository of a pasted link: the link and what reading it gave.
class RepositoryAttempt {
  const RepositoryAttempt({required this.link, this.repository, this.error});

  final String link;
  final NuvioRepository? repository;
  final Object? error;
}

abstract final class SkyStream {
  /// The Yorin form's `format`.
  static const format = 'skystream';

  /// Largest `.sky` file the app downloads, and largest `plugin.js` in it.
  static const maxSkyBytes = 4 * 1024 * 1024;

  /// Plugin lists read from one repository.
  static const maxLists = 10;

  /// Files tried, in order, in a GitHub repository given by its page.
  static const repositoryFiles = ['repo.json', 'manifest.json', 'mega_repo.json'];

  /// Repositories read from one bundle.
  static const maxBundled = 30;

  /// A `cloudstreamrepo://` link.
  static bool isCloudStreamLink(String link) => link.trim().toLowerCase().startsWith('cloudstreamrepo:');

  static bool isHttp(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && (uri.scheme.toLowerCase() == 'http' || uri.scheme.toLowerCase() == 'https') && uri.host.isNotEmpty;
  }

  static String? _resolve(String? base, String link) {
    final trimmed = link.trim();
    final baseUri = base == null ? null : Uri.tryParse(base);
    if (baseUri == null) return trimmed;
    try {
      return baseUri.resolve(trimmed).toString();
    } on FormatException {
      return null;
    }
  }

  // MARK: Reading

  static _Read _read(String url, Uint8List body) {
    final Object? root;
    try {
      root = jsonDecode(utf8.decode(body, allowMalformed: true));
    } on FormatException {
      return const _Nuvio();
    }
    if (root is Map<String, Object?>) {
      final lists = root['pluginLists'];
      if (lists is! List) return const _Nuvio();
      final resolved = <String>[
        for (final link in lists)
          if (link is String) ?_resolve(url, link),
      ].where(isHttp).take(maxLists).toList();
      return _Repository(jsonText(root, 'name'), jsonText(root, 'description'), resolved);
    }
    if (root is List && root.any(_looksLikePluginEntry)) return _PluginList(root.cast<Object?>());
    return const _Nuvio();
  }

  static bool _pathEnds(String url, String suffix) {
    final cut = url.indexOf(RegExp('[?#]'));
    final path = cut < 0 ? url : url.substring(0, cut);
    return path.toLowerCase().endsWith(suffix);
  }

  static bool _isCloudStreamEntry(Object? value) {
    if (value is! Map<String, Object?>) return false;
    final url = jsonText(value, 'url');
    return value['internalName'] != null || value['apiVersion'] != null || (url != null && _pathEnds(url, '.cs3'));
  }

  static bool _looksLikePluginEntry(Object? value) {
    if (value is! Map<String, Object?>) return false;
    final url = jsonText(value, 'url');
    return value['packageName'] != null || _isCloudStreamEntry(value) || (url != null && _pathEnds(url, '.sky'));
  }

  /// `movie` / `tv` from SkyStream categories (case and `-`, `_`, spaces ignored); null when the categories name
  /// neither (anime, live TV…). No categories means both.
  static List<NuvioMediaType>? types(List<String> categories) {
    if (categories.isEmpty) return const [NuvioMediaType.movie, NuvioMediaType.tv];
    var movie = false;
    var tv = false;
    for (final category in categories) {
      final key = category.replaceAll(RegExp('[ _-]'), '').toLowerCase();
      switch (key) {
        case 'movie' || 'movies' || 'film':
          movie = true;
        case 'tvseries' ||
            'tv' ||
            'series' ||
            'tvshow' ||
            'tvshows' ||
            'show' ||
            'asiandrama' ||
            'drama' ||
            'kdrama' ||
            'cartoon' ||
            'documentary':
          tv = true;
      }
    }
    final out = [if (movie) NuvioMediaType.movie, if (tv) NuvioMediaType.tv];
    return out.isEmpty ? null : out;
  }

  /// Only `[A-Za-z0-9._-]`, at most 100 characters.
  static String safeId(String raw) {
    final kept = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
    return kept.length > 100 ? kept.substring(0, 100) : kept;
  }

  // MARK: The Yorin form

  /// The Yorin form of a SkyStream repository (`docs/CLOUDSTREAM_SKYSTREAM.md`, "Adding a repository"): the
  /// manifest text Yorin stores. [entries] are the plugin lists' entries in order.
  static String yorinForm({required String repoUrl, String? name, String? description, required List<Object?> entries}) {
    final scrapers = <Map<String, Object?>>[];
    final ids = <String>{};
    var cloudStream = 0;
    var otherMedia = 0;
    for (final item in entries) {
      if (item is! Map<String, Object?>) continue;
      final e = item;
      if (_isCloudStreamEntry(e)) {
        cloudStream++;
        continue;
      }
      final package = jsonText(e, 'packageName');
      final url = jsonText(e, 'url');
      if (package == null || url == null || !isHttp(url)) continue;
      final kinds = types(jsonStrings(e, 'categories'));
      if (kinds == null) {
        otherMedia++;
        continue;
      }
      final base = Map<String, Object?>.of(e)..remove('url');
      final pluginName = jsonText(e, 'name') ?? package;
      void add(String id, String name, Map<String, Object?> injected) {
        if (id.isEmpty || ids.contains(id)) return;
        ids.add(id);
        final authors = jsonStrings(e, 'authors');
        final icon = jsonText(e, 'iconUrl');
        scrapers.add({
          'id': id,
          'name': name,
          'supportedTypes': [for (final k in kinds) k.rawValue],
          'filename': url,
          'contentLanguage': jsonStrings(e, 'languages'),
          'skystream': injected,
          'description': ?jsonText(e, 'description'),
          'version': ?jsonText(e, 'version'),
          if (authors.isNotEmpty) 'author': authors.join(', '),
          if (icon != null && isHttp(icon)) 'logo': icon,
        });
      }

      final providers = e['providers'];
      final subs = [
        if (providers is List)
          for (final p in providers)
            if (p is Map<String, Object?> && jsonText(p, 'id') != null) p,
      ];
      if (subs.isEmpty) {
        add(safeId(package), pluginName, base);
        continue;
      }
      for (final sub in subs) {
        final subId = jsonText(sub, 'id') ?? '';
        final injected = Map<String, Object?>.of(base);
        final subUrl = jsonText(sub, 'baseUrl');
        if (subUrl != null) {
          injected['baseUrl'] = subUrl;
        } else {
          injected['providerId'] = subId;
        }
        add(safeId('$package.${safeId(subId)}'), jsonText(sub, 'name') ?? subId, injected);
      }
    }
    if (scrapers.isEmpty) {
      if (cloudStream > 0) throw const NuvioCloudStreamError();
      if (otherMedia > 0) throw const NuvioNoMediaPlugins();
      throw const NuvioInvalidManifest('the repository lists no plugins');
    }
    final form = <String, Object?>{
      'name': name ?? Uri.tryParse(repoUrl)?.host ?? 'SkyStream repository',
      'format': format,
      'scrapers': scrapers,
      'description': ?description,
    };
    return compactJson(form);
  }

  // MARK: Loading

  /// Reads the repository behind [link], Nuvio or SkyStream, with [fetch]. A CloudStream repository is
  /// [NuvioCloudStreamError].
  static Future<NuvioRepository> loadRepository(String link, SkyFetch fetch) async {
    if (isCloudStreamLink(link)) throw const NuvioCloudStreamError();
    final url = NuvioManifest.manifestUrl(link);
    final Uint8List body;
    try {
      body = await fetch(url);
    } on NuvioManifestError {
      rethrow;
    } catch (e) {
      throw NuvioFetchError(errorText(e));
    }
    return readRepository(url, body, fetch);
  }

  /// The raw file URLs to try for a GitHub repository page (`github.com/<owner>/<repo>`, optionally
  /// `/tree/<ref>`): [repositoryFiles] on its default branch (`HEAD`) or that ref. Null for any other link.
  static List<String>? gitHubCandidates(String link) {
    final trimmed = link.trim();
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (host != 'github.com' && host != 'www.github.com') return null;
    final parts = uri.path.split('/').where((p) => p.isNotEmpty).toList();
    final String ref;
    if (parts.length == 2) {
      ref = 'HEAD';
    } else if (parts.length >= 4 && parts[2] == 'tree') {
      ref = parts.sublist(3).join('/');
    } else {
      return null;
    }
    final repo = parts[1].endsWith('.git') ? parts[1].substring(0, parts[1].length - 4) : parts[1];
    return [for (final file in repositoryFiles) 'https://raw.githubusercontent.com/${parts[0]}/$repo/$ref/$file'];
  }

  /// A bundle of repositories: `{"repos": ["<repo.json or manifest.json URL>", …]}` (like SkyStream's
  /// `mega_repo.json`), resolved against [url]; null for anything else.
  static List<String>? bundledRepositories(String url, Uint8List body) {
    final Object? root;
    try {
      root = jsonDecode(utf8.decode(body, allowMalformed: true));
    } on FormatException {
      return null;
    }
    if (root is! Map<String, Object?> || root['scrapers'] != null || root['pluginLists'] != null) return null;
    final repos = root['repos'];
    if (repos is! List) return null;
    final seen = <String>{};
    return [
      for (final link in repos)
        if (link is String) ?_resolve(url, link),
    ].where((l) => isHttp(l) && seen.add(l)).take(maxBundled).toList();
  }

  /// Every repository behind what the user pasted: one repository, each repository of a bundle (one that can't be
  /// read is a failure in its place), or the repository file found in a GitHub repository page. Throws when nothing
  /// can be read at all.
  static Future<List<RepositoryAttempt>> loadRepositories(String link, SkyFetch fetch) async {
    if (isCloudStreamLink(link)) throw const NuvioCloudStreamError();
    final String url;
    final Uint8List body;
    final candidates = gitHubCandidates(link);
    if (candidates != null) {
      (String, Uint8List)? found;
      for (final candidate in candidates) {
        try {
          final data = await fetch(candidate);
          jsonDecode(utf8.decode(data, allowMalformed: true));
          found = (candidate, data);
          break;
        } catch (_) {
          continue;
        }
      }
      if (found == null) {
        throw NuvioFetchError(
          'This GitHub repository has no ${repositoryFiles.join(', ')} on its main branch. '
          'Paste the link to the repository file instead',
        );
      }
      (url, body) = found;
    } else {
      url = NuvioManifest.manifestUrl(link);
      try {
        body = await fetch(url);
      } on NuvioManifestError {
        rethrow;
      } catch (e) {
        throw NuvioFetchError(errorText(e));
      }
    }
    final bundled = bundledRepositories(url, body);
    if (bundled == null) {
      return [RepositoryAttempt(link: url, repository: await readRepository(url, body, fetch))];
    }
    if (bundled.isEmpty) throw const NuvioInvalidManifest('the bundle lists no repositories');
    final results = <RepositoryAttempt>[];
    for (final repo in bundled) {
      try {
        results.add(RepositoryAttempt(link: repo, repository: await loadRepository(repo, fetch)));
      } catch (e) {
        results.add(RepositoryAttempt(link: repo, error: e));
      }
    }
    if (results.every((r) => r.repository == null)) throw results.first.error!;
    return results;
  }

  /// [loadRepository] for a URL already fetched (Update).
  static Future<NuvioRepository> readRepository(String url, Uint8List body, SkyFetch fetch) async {
    final String? name;
    final String? description;
    var entries = <Object?>[];
    switch (_read(url, body)) {
      case _Nuvio():
        final text = utf8.decode(body, allowMalformed: true);
        return NuvioRepository(url: url, text: text, manifest: NuvioManifest.parse(text));
      case _PluginList(entries: final list):
        name = null;
        description = null;
        entries = list;
      case _Repository(name: final repoName, description: final repoDescription, lists: final lists):
        name = repoName;
        description = repoDescription;
        String? firstError;
        var any = false;
        for (final list in lists) {
          try {
            final data = await fetch(list);
            Object? parsed;
            try {
              parsed = jsonDecode(utf8.decode(data, allowMalformed: true));
            } on FormatException {
              parsed = null;
            }
            if (parsed is List) {
              any = true;
              entries.addAll(parsed.cast<Object?>());
            } else {
              firstError ??= '$list is not a plugin list';
            }
          } catch (e) {
            firstError ??= errorText(e);
          }
        }
        if (!any) {
          if (firstError != null) throw NuvioFetchError(firstError);
          throw const NuvioInvalidManifest('the repository lists no plugins');
        }
    }
    final text = yorinForm(repoUrl: url, name: name, description: description, entries: entries);
    return NuvioRepository(url: url, text: text, manifest: NuvioManifest.parse(text));
  }

  /// What the repository URL answered, for the add sheet's wording: `nuvio`, a repository or a plugin list.
  static String classify(String url, Uint8List body) => switch (_read(url, body)) {
    _Nuvio() => 'nuvio',
    _Repository() => 'repository',
    _PluginList() => 'list',
  };

  static String errorText(Object e) {
    final text = e.toString();
    for (final prefix in ['Exception: ', 'Bad state: ']) {
      if (text.startsWith(prefix)) return text.substring(prefix.length);
    }
    return text;
  }

  // MARK: JSON

  /// Compact JSON text with sorted keys (slashes unescaped).
  static String compactJson(Object? value) => jsonEncode(_sorted(value));

  /// A JSON object as compact text with sorted keys, for the `skystream` field of a manifest entry.
  static String objectJson(Map<String, Object?> object) => compactJson(object);

  static Object? _sorted(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: _sorted(value[k])};
    }
    if (value is List) return [for (final v in value) _sorted(v)];
    return value;
  }
}

sealed class _Read {
  const _Read();
}

class _Nuvio extends _Read {
  const _Nuvio();
}

class _Repository extends _Read {
  const _Repository(this.name, this.description, this.lists);
  final String? name;
  final String? description;
  final List<String> lists;
}

class _PluginList extends _Read {
  const _PluginList(this.entries);
  final List<Object?> entries;
}

/// The title a SkyStream provider searches for: the run global `YORIN_TITLE`. Only [title] is required.
class SkyStreamTitle {
  const SkyStreamTitle({required this.title, this.originalTitle, this.year, this.tmdbId, this.imdbId});

  final String title;
  final String? originalTitle;
  final int? year;
  final String? tmdbId;
  final String? imdbId;

  /// Whether it has a name to search for.
  bool get isUsable => title.trim().isNotEmpty;

  Map<String, Object?> toJson() => {
    'title': title,
    'originalTitle': ?originalTitle,
    'year': ?year,
    'tmdbId': ?tmdbId,
    'imdbId': ?imdbId,
  };
}
